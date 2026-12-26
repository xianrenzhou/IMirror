// White-box integration: verify the real AudioQueue level without starting it.
#include "../Engine/Media/AudioPlayer.m"
#include "../Engine/Media/MediaSession.h"
#include "../Engine/Session/MirrorSession.m"
#include <assert.h>
// Keep the input queue stopped and capture the records it would have sent locally.
int MirrorSendReport(const void *p,const uint8_t *d,uint32_t s){abort();}
int MirrorBarrier(const void *p){abort();}
int MirrorTapButton(const void *p,NSInteger a,NSInteger b){abort();}
int32_t MirrorSetDeviceMediaMute(const void *p,int32_t v,double t,int32_t (*allowed)(double)){abort();}

// Exercise the real panel and AppKit window locally without moving the
// user's pointer, activating a test window or contacting the device.
@interface DragTestWindow : NSWindow
@property NSUInteger moves;
@end
@implementation DragTestWindow
- (void)makeKeyAndOrderFront:(id)sender {}
- (void)performWindowDragWithEvent:(NSEvent *)event { abort(); }
- (void)setFrameOrigin:(NSPoint)point { self.moves++; [super setFrameOrigin:point]; }
@end

static NSEvent *mouseEvent(NSWindow *window,NSEventType type,NSPoint local){
    return [NSEvent mouseEventWithType:type location:local modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:type==NSEventTypeLeftMouseUp?0:1];
}
static void checkDrag(MirrorView *view,MirrorBar *bar,DragTestWindow *window){
    NSRect original=window.frame;
    NSRect visible=NSScreen.mainScreen.visibleFrame,work=mirrorWorkArea(visible);
    NSWindow *panel=bar.window;
    // Exercise NSWindow's own title-bar event routing, not just mouseDown:.
    // The parent and panel stay invisible and never take keyboard focus.
    window.alphaValue=0;
    panel.alphaValue=0;
    [window orderBack:nil];
    [window addChildWindow:panel ordered:NSWindowAbove];
    assert(!window.movable && !view.mouseDownCanMoveWindow && !bar.mouseDownCanMoveWindow);
    unsigned inputs=mirror.input.events.count;
    // Grab the floating bar, FPS, Mbps, or the adjacent transparent title bar.
    for(int surface=0;surface<4;surface++) for(int full=0;full<2;full++){
        CGFloat height=NSHeight(work)-(full?0:140);
        NSRect start=NSMakeRect(round(NSMidX(work)-164),NSMinY(work)+(full?0:70),327,height);
        [window setFrame:start display:NO];
        [bar reposition];
        [view setValue:@(surface!=3 || full) forKey:@"meterEnabled"];
        [view updateMeter];
        [view layoutSubtreeIfNeeded];
        NSWindow *source=surface?window:panel;
        NSPoint points[]={NSMakePoint(138,20),NSMakePoint(105,height-9),
                          NSMakePoint(191,height-29),NSMakePoint(55,height-18)};
        NSPoint local=points[surface],anchor=[source convertPointToScreen:local];
        if(surface==1 || surface==2){
            MirrorMeterView *meter=[view valueForKey:@"meter"];
            assert(meter && !meter.hidden && NSPointInRect([view convertPoint:local fromView:nil],meter.frame));
        }
        assert(![view startsWindowDrag:mouseEvent(window,NSEventTypeLeftMouseDown,NSMakePoint(190,height-5))]);
        assert(![view startsWindowDrag:mouseEvent(window,NSEventTypeLeftMouseDown,NSMakePoint(190,height-55))]);
        NSEvent *down=mouseEvent(source,NSEventTypeLeftMouseDown,local);
        if(surface) [window sendEvent:down]; else [bar mouseDown:down];
        assert(bar.dragging && !mirror.input.pointer.pressed);
        [bar deferHide:.01];
        assert(![bar valueForKey:@"hideTimer"]);
        window.moves=0;
        for(int side=0;side<2;side++){
            for(int n=0;n<300;n++){
                CGFloat y=side ? NSMinY(visible)+n%7 : NSMaxY(visible)-n%7;
                [bar dragToScreenPoint:NSMakePoint(anchor.x,y)];
                assert(NSMinY(window.frame)==(side ? NSMinY(work):NSMaxY(work)-height));
                assert(NSEqualSizes(window.frame.size,start.size));
            }
        }
        assert(window.moves==(full ? 0 : 2));
        window.moves=0;
        for(int side=0;side<2;side++){
            for(int n=0;n<300;n++){
                CGFloat x=side ? NSMaxX(visible)-1-n%7 : NSMinX(visible)+n%7;
                [bar dragToScreenPoint:NSMakePoint(x,anchor.y)];
                [bar reposition];
                assert(NSMinX(window.frame)==(side ? NSMaxX(work)-327:NSMinX(work)));
                assert(NSContainsRect(work,window.frame) && NSContainsRect(visible,panel.frame));
                assert(NSMinX(panel.frame)==NSMinX(window.frame));
            }
        }
        assert(window.moves==2);
        [bar dragToScreenPoint:NSMakePoint(anchor.x+42,anchor.y)];
        assert(NSEqualRects(window.frame,NSOffsetRect(start,42,0)));
        NSEvent *up=mouseEvent(source,NSEventTypeLeftMouseUp,local);
        if(surface) [window sendEvent:up]; else [bar mouseUp:up];
        assert(!bar.dragging && NSMinY(panel.frame)==NSMaxY(window.frame)+barGap);
        [bar dragToScreenPoint:anchor];
        assert(NSEqualRects(window.frame,NSOffsetRect(start,42,0)));
    }
    assert(mirror.input.events.count==inputs && !mirror.input.pointer.pressed);
    [bar hide];
    [window orderOut:nil];
    [window setFrame:original display:NO];
    puts("AppKit 悬浮栏、帧率、码率和透明标题栏四边拖动 9600 次，满高、贴边、松手和输入隔离通过");
}
static void checkFullScreenControls(MirrorView *view,MirrorBar *bar,NSMenu *controls){
    NSWindow *window=view.window,*panel=bar.window;
    MirrorDelegate *delegate=makeMirrorDelegate(window,view);
    NSNotification *transition=[NSNotification notificationWithName:NSWindowWillEnterFullScreenNotification object:window];
    MirrorTransport route=mirror.route.transport;
    unsigned before=mirror.input.events.count;
    // Drive delegate callbacks on invisible windows. In particular the style
    // mask still describes a regular window when the transition begins.
    window.alphaValue=panel.alphaValue=0;
    [window orderBack:nil];
    [window addChildWindow:panel ordered:NSWindowAbove];
    [view updateTrackingAreas];
    assert([view valueForKey:@"topEdge"] && [bar availableForWindow:window]);
    assert(!(panel.collectionBehavior&NSWindowCollectionBehaviorFullScreenAuxiliary));
    [bar deferHide:2];
    [delegate windowWillEnterFullScreen:transition];
    void (^checkNative)(void)=^{
        [view updateTrackingAreas];
        [view previewBar];
        [view repositionBar];
        assert(![view valueForKey:@"topEdge"] && ![bar availableForWindow:window]);
        assert(!panel.parentWindow && !panel.visible && ![bar valueForKey:@"hideTimer"]);
        assert(window.titleVisibility==NSWindowTitleVisible && !window.titlebarAppearsTransparent);
        assert(![window standardWindowButton:NSWindowCloseButton].hidden);
        assert(![window standardWindowButton:NSWindowZoomButton].hidden);
        assert(![view startsWindowDrag:mouseEvent(window,NSEventTypeLeftMouseDown,NSMakePoint(90,NSHeight(window.frame)-17))]);
        assert([controls itemWithTitle:MirrorText(@"New Window…")].target==view);
        assert([controls itemWithTitle:MirrorText(@"Video Bitrate")].submenu.numberOfItems>0);
    };
    checkNative();
    [delegate windowDidFailToEnterFullScreen:window];
    assert([view valueForKey:@"topEdge"] && window.titleVisibility==NSWindowTitleHidden);
    [delegate windowWillEnterFullScreen:transition];
    [delegate windowDidEnterFullScreen:transition];
    for(NSNumber *transport in @[@(MirrorTransportWired),@(MirrorTransportNetwork)]){
        mirror.route.transport=transport.intValue;
        [view showTransportChange];
        assert([window.subtitle isEqual:mirrorTransportLabel(mirror.route.transport)]);
        checkNative();
    }
    [delegate windowWillExitFullScreen:transition];
    checkNative();
    [delegate windowDidFailToExitFullScreen:window];
    checkNative();
    [delegate windowWillExitFullScreen:transition];
    [window orderOut:nil];
    [delegate windowDidExitFullScreen:transition];
    NSTrackingArea *edge=[view valueForKey:@"topEdge"];
    assert(edge && NSHeight(edge.rect)==barRevealDepth && [bar availableForWindow:window]);
    assert(window.titleVisibility==NSWindowTitleHidden && window.titlebarAppearsTransparent);
    assert([window standardWindowButton:NSWindowCloseButton].hidden && [window standardWindowButton:NSWindowZoomButton].hidden);
    assert(mirror.input.events.count==before);
    mirror.route.transport=route;
    [view updateSession];
    puts("全屏原生标题栏、悬浮栏禁用、连接切换、退出和转场失败恢复通过");
}
static NSEvent *arrow(unsigned code,NSEventModifierFlags flags,BOOL repeat,BOOL up) {
    NSString *key=@[@"\uF702",@"\uF703",@"\uF701",@"\uF700"][code-123];
    return [NSEvent keyEventWithType:up?NSEventTypeKeyUp:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:flags|NSEventModifierFlagNumericPad|NSEventModifierFlagFunction timestamp:0 windowNumber:0 context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:repeat keyCode:code];
}
static void tap(MirrorView *v,unsigned code,NSEventModifierFlags flags){
    NSEvent *down=arrow(code,flags,NO,NO);
    if(![v performKeyEquivalent:down]) [v keyDown:down];
    [v keyUp:arrow(code,flags,NO,YES)];
}
// Exercise AppKit's actual key and pointer handlers, not only controlPaused().
// No event is posted to another app or sent to an attached device.
static void checkInputDuringTimeout(MirrorView *view){
    CGSize saved=mirror.display.videoSize;
    mirror.display.videoSize=view.bounds.size;
    NSPoint center=[view convertPoint:NSMakePoint(NSMidX(view.bounds),NSMidY(view.bounds)) toView:nil];
    InputQueue *queue=&mirror.input.events;
    unsigned before=queue->count;
    struct { bool live,paused; unsigned accepted; } cases[]={
        {false,false,0}, // No current frame.
        {true,true,0},   // Both media streams stalled during a handoff.
        {true,false,4},  // Only the status service is behind.
    };
    for(size_t i=0;i<sizeof cases/sizeof cases[0];i++){
        mirror.display.control=(MirrorControlHealth){.misses=2,.liveInput=cases[i].live};
        mirror.route.inputPaused=cases[i].paused;
        tap(view,124,0);
        [view mouseDown:mouseEvent(view.window,NSEventTypeLeftMouseDown,center)];
        [view mouseUp:mouseEvent(view.window,NSEventTypeLeftMouseUp,center)];
        assert(queue->count==before+cases[i].accepted);
    }
    assert(ipbKeyboardHas(queue->items[before].event.keyboardState,79));
    assert(ipbKeyboardEmpty(queue->items[before+1].event.keyboardState));
    assert(queue->items[before+2].event.kind==Down && queue->items[before+3].event.kind==Up);
    assert(!mirror.input.pointer.pressed && ipbKeyboardEmpty(mirror.input.held));
    mirror.display.control=(MirrorControlHealth){0};
    mirror.display.videoSize=saved;
}
static void checkBar(MirrorView *view,NSRect screen){
    NSRect desktop=NSMakeRect(0,45,1280,758);
    NSRect reported=NSMakeRect(428,96,320,693);
    NSRect corrected=mirrorWindowFrame(reported,desktop);
    assert(NSEqualRects(corrected,NSMakeRect(428,60,320,693)));
    assert(NSEqualRects(mirrorBarFrame(corrected,desktop),NSMakeRect(428,759,320,42)));
    NSRect displays[]={desktop,screen,NSMakeRect(180,880,1440,754),NSMakeRect(0,-840,1498,780)};
    for(int i=0;i<4;i++){
        NSRect visible=displays[i];
        for(int height=290;height<1240;height+=13){
            for(int orientation=0;orientation<2;orientation++){
                CGFloat width=round(height*(orientation?2532./1170:1170./2532));
                NSRect proposed=NSMakeRect(NSMinX(visible)+58,NSMinY(visible)+70,width,height);
                NSRect placed=mirrorWindowFrame(proposed,visible);
                NSRect bar=mirrorBarFrame(placed,visible);
                assert(NSContainsRect(visible,bar) && !NSIntersectsRect(bar,placed));
                assert(NSMinY(bar)==NSMaxY(placed)+barGap);
                assert(NSMinY(placed)>=NSMinY(visible) && NSMaxY(placed)<=NSMaxY(mirrorWorkArea(visible)));
                assert(fabs(placed.size.width*height-placed.size.height*width)<=MAX(width,height));
                assert(NSEqualRects(mirrorWindowFrame(placed,visible),placed));
            }
        }
    }
    puts("窗口放大、320×693 贴顶、横竖屏、上下及左右排列显示器的悬浮栏间距通过");
    MirrorBar *bar=[[MirrorBar alloc] initWithTarget:view name:(mirror.device.name ?: mirror.device.family) closing:^BOOL{ return mirror.closing; }];
    for(NSNumber *size in @[@264,@268,@280,@329,@330,@340,@375,@455,@456,@620]){
        CGFloat width=size.doubleValue;
        [bar setFrameSize:NSMakeSize(width,barHeight)];
        [bar layoutSubtreeIfNeeded];
        NSMutableArray<NSView *> *visible=[NSMutableArray array];
        BOOL more=NO,devices=NO,newWindow=NO,macros=NO;
        for(NSButton *button in bar.subviews){
            if(button.hidden) continue;
            assert(NSContainsRect(bar.bounds,button.frame));
            for(NSView *previous in visible) assert(!NSIntersectsRect(previous.frame,button.frame));
            [visible addObject:button];
            if(![button isKindOfClass:NSButton.class]) continue;
            assert(button.image && button.accessibilityLabel.length>0);
            if(button.action==@selector(showMore:)) more=YES;
            if(button.action==@selector(showMacros:)) macros=button.target==view;
            if(button.action!=@selector(performControl:)) continue;
            assert(button.target==view && button.tag>=0 && button.tag<MirrorCommandCount);
            assert([button.accessibilityLabel isEqual:MirrorText(bindings[button.tag].title)]);
            if(button.tag==ChooseDevice) devices=YES;
            if(button.tag==NewMirrorWindow) newWindow=YES;
        }
        assert(macros && more && devices && newWindow==(width>=330));
        assert(!bar.home.hidden && !bar.switcher.hidden && !bar.speaker.hidden);
        assert(bar.rotate.hidden==(width<456));
        assert(bar.route.frame.size.width>=30);
    }
    puts("悬浮栏宽度、窄屏布局、按钮说明及多屏边界通过");
}
static void checkNotices(void){
    mirrorSetFamily(&mirror.device,@"iPhone");
    mirror.window=makeMirrorWindow(NSMakeRect(0,0,280,606));
    MirrorView *v=makeMirrorView(mirror.window.contentView.bounds);
    mirror.window.contentView=v;
    [v layoutSubtreeIfNeeded];
    MirrorNoticeView *notice=v.notice;
    NSTextField *caption=[notice valueForKey:@"caption"];
    MirrorVolumeTrack *track=[notice valueForKey:@"track"];
    NSImageView *icon=[notice valueForKey:@"icon"];
    mirrorNotice(@"doc.on.doc",MirrorText(@"Copied to Mac"));
    assert(!notice.hidden && icon.image && track.hidden && NSHeight(notice.frame)==38);
    assert(NSContainsRect(v.bounds,notice.frame) && fabs(NSMidX(v.bounds)-NSMidX(notice.frame))<=.5);
    assert(![notice hitTest:NSMakePoint(NSMidX(notice.frame),NSMidY(notice.frame))]);
    mirrorNotice(@"lock.rotation",rotationHint());
    assert([caption.stringValue isEqual:rotationHint()] && NSContainsRect(v.bounds,notice.frame));
    assert([caption.cell cellSizeForBounds:NSMakeRect(0,0,NSWidth(caption.frame),CGFLOAT_MAX)].height<=NSHeight(caption.frame)+1);
    mirrorNotice(@"exclamationmark.triangle",[NSString stringWithFormat:MirrorText(@"Check the volume on your %@\nNo response. The button was not pressed again."),@"iPhone"]);
    assert(NSContainsRect(v.bounds,notice.frame) && NSHeight(notice.frame)>38);
    for(int level=5;level<=100;level+=5){
        mirrorVolumeNotice(level);
        assert(!track.hidden && track.percent==level && icon.image);
        assert(NSWidth(notice.frame)==200 && NSContainsRect(v.bounds,notice.frame));
        assert([caption.cell cellSize].width<=NSWidth(caption.frame));
    }
    assert([caption.stringValue isEqual:@"100%"]);
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.85]];
    mirrorVolumeNotice(100);
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.75]];
    assert(!notice.hidden && notice.alphaValue==1);
    [v setMarkedText:@"ni hao" selectedRange:NSMakeRange(6,0) replacementRange:NSMakeRange(NSNotFound,0)];
    mirrorNotice(@"doc.on.doc",MirrorText(@"Copied to Mac"));
    mirrorVolumeNotice(45);
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.9]];
    assert([v hasMarkedText] && !notice.hidden && [caption.stringValue isEqual:@"ni hao"]);
    assert(NSContainsRect(notice.frame,notice.candidateAnchor));
    [v unmarkText];
    assert(notice.hidden && !caption.stringValue.length && !mirror.input.events.count);
    mirror.window=nil;
    puts("窄屏提示、音量连按、100% 完整显示、鼠标穿透、输入法候选与旧定时器隔离通过");
}
static void checkVideoRates(MirrorView *view,NSMenu *menu,int32_t current){
    NSMenuItem *rates=[menu itemWithTitle:MirrorText(@"Video Bitrate")];
    assert(rates && !rates.hidden && rates.submenu.numberOfItems==8);
    int options=0;
    for(NSMenuItem *item in rates.submenu.itemArray){
        if(item.separatorItem) continue;
        assert(item.tag==mirrorQualities[options++].mbps && item.target==view);
        assert(!item.hidden && [view validateUserInterfaceItem:item]);
        assert((item.state==NSControlStateValueOn)==(item.tag==current));
        [NSApp sendAction:item.action to:item.target from:item];
        BOOL change=item.tag!=current;
        assert(mirror.route.pending==change && mirror.route.requestedMbps==(change?item.tag:0));
        if(change) assert(![view validateUserInterfaceItem:item]);
        mirror.route.pending=NO; mirror.route.requestedMbps=0;
    }
    assert(options==7);
    NSMenuItem *quality=[menu itemWithTitle:current>=20?MirrorText(@"Switch to Smooth"):MirrorText(@"Switch to HD")];
    assert(quality && !quality.hidden && quality.target==view && [view validateUserInterfaceItem:quality]);
    [NSApp sendAction:quality.action to:quality.target from:quality];
    assert(mirror.route.pending && mirror.route.requestedMbps==(current>=20?6:60));
    mirror.route.pending=NO; mirror.route.requestedMbps=0;
}
int main(void){@autoreleasepool{
    mirror.input.services=inputServices();
    mirror.source=(MirrorMediaSource){.desktop=YES,.negotiatedMbps=60,.socket=-1};
    [NSApplication sharedApplication];
    NSString *expected=NSProcessInfo.processInfo.environment[@"IMIRROR_TEST_LANGUAGE"];
    if(expected){
        NSDictionary *names=@{@"en":@"Video Bitrate",@"zh-Hans":@"视频码率",@"zh-Hant":@"影片位元速率"};
        assert([MirrorText(@"Video Bitrate") isEqual:names[expected]]);
        NSString *usage=[NSBundle.mainBundle objectForInfoDictionaryKey:@"NSLocalNetworkUsageDescription"];
        assert([usage containsString:([expected isEqual:@"en"]?@"local network":
                                     [expected isEqual:@"zh-Hant"]?@"區域網路":@"局域网")]);
        printf("AppKit language %s confirmed\n",expected.UTF8String);
    }
    checkNotices();
    mirrorSetFamily(&mirror.device,@"iPad");mirror.ready=mirror.input.events.running=YES;mirror.sound.linked=true; mirror.sound.muted=NO;
    AudioStreamBasicDescription pcm={.mFormatID=kAudioFormatLinearPCM,.mSampleRate=48000,
        .mChannelsPerFrame=2,.mFormatFlags=kLinearPCMFormatFlagIsSignedInteger|kAudioFormatFlagIsPacked,
        .mBitsPerChannel=16,.mBytesPerFrame=4,.mBytesPerPacket=4,.mFramesPerPacket=1};
    assert(AudioQueueNewOutput(&pcm,completedAudio,NULL,NULL,NULL,0,&audio.output)==noErr);
    MirrorView *v=makeMirrorView(NSMakeRect(0,0,600,400));
    __block unsigned decisions=0;
    mirror.chooseDevice=^(NSWindow *parent,BOOL separate){ decisions=decisions*10+(separate?2:1); };
    [v performAction:ChooseDevice];
    NSMenuItem *openItem=[[NSMenuItem alloc] initWithTitle:MirrorText(@"New Window") action:@selector(performControl:) keyEquivalent:@"n"];
    openItem.tag=NewMirrorWindow;
    mirror.device.passcodeRequired=YES;
    assert([v validateUserInterfaceItem:openItem]);
    [v performControl:openItem];
    mirror.device.passcodeRequired=NO;
    for(unsigned repeat=0; repeat<2; repeat++){
        NSEvent *key=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
            timestamp:0 windowNumber:0 context:nil characters:@"n" charactersIgnoringModifiers:@"n" isARepeat:repeat keyCode:45];
        assert([v performKeyEquivalent:key]);
    }
    assert(decisions==122 && !mirror.input.events.count && !mirror.closing);
    mirror.chooseDevice=nil;
    NSSize desired=NSMakeSize(920,600),chrome=NSMakeSize(0,40),minimum=NSMakeSize(280,184);
    NSRect screen=NSMakeRect(-1440,40,1440,840), parent=NSMakeRect(-1340,100,400,720);
    NSRect frame=adjacentFrame(screen,parent,desired,minimum,chrome);
    assert(NSContainsRect(screen,frame) && NSMinX(frame)>NSMaxX(parent));
    parent.origin.x=-510;
    frame=adjacentFrame(screen,parent,desired,minimum,chrome);
    assert(NSContainsRect(screen,frame) && NSMaxX(frame)<NSMinX(parent));
    assert(fabs(frame.size.width*600/920-(frame.size.height-40))<=1);
    checkBar(v,screen);
    puts("切换和另开窗口、锁屏选择、快捷键拦截及多屏窗口放置通过");
    // The queue is never started. Verify the actual AudioQueue gain without playing audio.
    float level=0;
    atomic_store(&audio.lastDecodedSignal,nowSec());
    tap(v,126,0);
    assert(!mirror.input.events.count && mirror.sound.percent==100);
    tap(v,125,0);
    assert(!mirror.input.events.count && mirror.sound.percent==95);
    assert(!AudioQueueGetParameter(audio.output,kAudioQueueParam_Volume,&level) && fabs(level-.95)<.001);
    [v keyDown:arrow(125,0,NO,NO)];
    atomic_store(&audio.lastDecodedSignal,0);
    [v keyDown:arrow(125,0,YES,NO)];
    [v keyUp:arrow(125,0,NO,YES)];
    assert(!mirror.input.events.count && mirror.sound.percent==85 && ipbKeyboardEmpty(mirror.input.held));
    tap(v,126,NSEventModifierFlagCommand);
    assert(!mirror.input.events.count && mirror.sound.percent==90);
    assert(setMacPlayback(false) && setMacPlayback(true));
    assert(!AudioQueueGetParameter(audio.output,kAudioQueueParam_Volume,&level) && fabs(level-.90)<.001);
    tap(v,126,0);
    assert(mirror.input.events.count==2 && ipbKeyboardHas(mirror.input.events.items[0].event.keyboardState,82) &&
        ipbKeyboardEmpty(mirror.input.events.items[1].event.keyboardState));
    atomic_store(&audio.lastPlayedSignal,nowSec());
    tap(v,125,NSEventModifierFlagShift);
    assert(mirror.input.events.count==4 && ipbKeyboardHas(mirror.input.events.items[2].event.keyboardState,81) &&
        ipbKeyboardHas(mirror.input.events.items[2].event.keyboardState,0xe1));
    tap(v,124,0);
    assert(mirror.input.events.count==6 && ipbKeyboardHas(mirror.input.events.items[4].event.keyboardState,79));
    tap(v,126,0);
    assert(mirror.input.events.count==6 && mirror.sound.percent==95);
    mirror.sound.busy=true;
    tap(v,125,0);
    mirror.sound.busy=false;
    assert(mirror.input.events.count==6 && mirror.sound.percent==95);
    assert(setMacPlayback(false));
    tap(v,126,0);
    assert(mirror.input.events.count==8 && ipbKeyboardHas(mirror.input.events.items[6].event.keyboardState,82));
    assert(setMacPlayback(true));
    mirror.sound.linked=false;
    tap(v,125,0);
    assert(mirror.input.events.count==10 && ipbKeyboardHas(mirror.input.events.items[8].event.keyboardState,81));
    tap(v,126,NSEventModifierFlagCommand);
    assert(mirror.input.events.items[mirror.input.events.count-1].event.kind==KeyVolumeUp && mirror.sound.percent==95);
    checkInputDuringTimeout(v);
    // Check the real menu and iPhone key path, including the Mac input context.
    mirrorSetFamily(&mirror.device,@"iPhone"); mirror.device.identifier=@"phone-key-test";
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setBool:NO forKey:@"MirrorMacMuted.PHONE-KEY-TEST"];
    [prefs removeObjectForKey:@"MirrorPlaybackPercent.PHONE-KEY-TEST"];
    [prefs removeObjectForKey:@"MirrorVolumePair.PHONE-KEY-TEST"];
    loadSoundPreferences();
    NSMenu *main=[[NSMenu alloc] initWithTitle:@"test"];
    [v addControlMenuTo:main];
    NSMenu *controls=[main itemWithTitle:MirrorText(@"Controls")].submenu;
    NSMenu *more=[v moreMenu];
    for(MirrorCommand action=0;action<MirrorCommandCount;action++){
        MirrorBinding binding=bindings[action];
        assert(mirrorCommandForKey(binding.key,binding.modifiers)==action);
        if(binding.title){
            NSMenuItem *item=[controls itemWithTitle:MirrorText(binding.title)];
            assert(item && item.tag==action && [item.keyEquivalent isEqual:binding.key]);
            assert(item.keyEquivalentModifierMask==binding.modifiers);
            NSMenuItem *copy=[more itemWithTitle:MirrorText(binding.title)];
            assert(copy && copy.target==v && copy.action==@selector(performControl:) && copy.tag==action);
        }
    }
    assert(mirrorCommandForKey(@"p",MirrorShiftCmd)==ToggleMeter);
    assert(mirrorCommandForKey(@"p",MirrorCmd)==MirrorCommandCount);
    assert([mirrorShortcut(SwitcherAction) isEqual:@"⌃⇧⌘H"]);
    assert([mirrorShortcut(RotateLeft) isEqual:@"⌘←"]);
    NSMenuItem *link=[controls itemWithTitle:[NSString stringWithFormat:MirrorText(@"Link Audio with This %@"),@"iPhone"]];
    NSString *tabletLink=[NSString stringWithFormat:MirrorText(@"Link Audio with This %@"),@"iPad"];
    assert(link && ![controls itemWithTitle:tabletLink]);
    [v toggleSoundLink:link];
    assert(link.state==NSControlStateValueOn && mirror.sound.linked);
    unsigned before=mirror.input.events.count;
    atomic_store(&audio.lastPlayedSignal,nowSec());
    tap(v,125,0);
    assert(mirror.input.events.count==before && mirror.sound.percent==95);
    assert(!AudioQueueGetParameter(audio.output,kAudioQueueParam_Volume,&level) && fabs(level-.95)<.001);
    tap(v,126,0);
    atomic_store(&audio.lastPlayedSignal,0);
    tap(v,125,NSEventModifierFlagCommand);
    assert(mirror.input.events.count==before && mirror.sound.percent==95);
    tap(v,126,0);
    assert(mirror.input.events.count==before+2 && ipbKeyboardHas(mirror.input.events.items[before].event.keyboardState,82));
    checkInputDuringTimeout(v);
    puts("iPad 和 iPhone 状态超时期间保留实时按键和点击，切换停流时拒绝新输入");
    // Switching the link under a live session must not replay inputs, reset
    // volume or schedule a restart. A different tunnel still needs a restart.
    before=mirror.input.events.count;
    int oldLevel=mirror.sound.percent;
    mirror.window=[[DragTestWindow alloc] initWithContentRect:NSMakeRect(0,0,327,708)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskFullSizeContentView|NSWindowStyleMaskResizable|
                  NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    mirror.window.contentView=v;
    [v installControls];
    MirrorBar *bar=[v valueForKey:@"bar"];
    checkDrag(v,bar,(DragTestWindow*)mirror.window);
    checkFullScreenControls(v,bar,controls);
    NSRect saved=mirror.window.frame;
    [v setValue:@NO forKey:@"meterEnabled"];
    mirror.frames.bufferKey=[@"IMirrorTest." stringByAppendingString:NSUUID.UUID.UUIDString];
    mirror.frames.buffering=YES;
    for(NSString *linkType in @[MirrorText(@"Wi-Fi"),@"USB",MirrorText(@"Wi-Fi")]){
        MirrorTransport live=[linkType isEqual:@"USB"]?MirrorTransportWired:MirrorTransportNetwork;
        MirrorUpdateTransport(mirror.device.identifier,live,YES);
        assert(!mirror.route.pending && mirror.route.transport==live && !mirror.closing);
        assert([bar.route.stringValue isEqual:linkType] && [mirror.window.subtitle isEqual:linkType]);
        assert(NSEqualRects(saved,mirror.window.frame) && mirror.input.events.count==before && oldLevel==mirror.sound.percent);
        BOOL wireless=live==MirrorTransportNetwork;
        assert(mirror.frames.pacer.adaptive==wireless);
        NSMenuItem *buffer=[controls itemWithTitle:MirrorText(@"Adaptive Wi-Fi Buffering")];
        assert(buffer && buffer.hidden==!wireless && [v validateUserInterfaceItem:buffer]==wireless);
        if(wireless){
            NSMenuItem *copy=[[v moreMenu] itemWithTitle:buffer.title];
            assert(copy.state==NSControlStateValueOn);
            [NSApp sendAction:copy.action to:copy.target from:copy];
            assert(!mirror.frames.pacer.adaptive && buffer.state==NSControlStateValueOff);
            assert([NSUserDefaults.standardUserDefaults boolForKey:mirror.frames.bufferKey]);
            [NSApp sendAction:buffer.action to:buffer.target from:buffer];
            assert(mirror.frames.pacer.adaptive && !mirror.route.pending);
            [NSUserDefaults.standardUserDefaults removeObjectForKey:mirror.frames.bufferKey];
        }
        checkVideoRates(v,controls,60);
        checkVideoRates(v,[v moreMenu],60);
        assert(![v valueForKey:@"smoothHint"]);
        if([linkType isEqual:@"USB"]){
            [v suggestSmooth];
            assert(![v valueForKey:@"smoothHint"] && ![v valueForKey:@"meter"]);
            [v setValue:@YES forKey:@"meterEnabled"];
            [v updateMeter];
            MirrorMeterView *usbMeter=[v valueForKey:@"meter"];
            assert(usbMeter && !usbMeter.hidden && !usbMeter.onStall);
            [v setValue:@NO forKey:@"meterEnabled"];
            [v updateMeter];
            continue;
        }
        MirrorMeterView *meter=[v valueForKey:@"meter"];
        assert(meter && meter.hidden && meter.onStall);
        meter.onStall();
        NSButton *hint=[v valueForKey:@"smoothHint"];
        assert(hint && hint.target==v && !mirror.route.pending && !mirror.closing);
        [v layoutSubtreeIfNeeded];
        assert(NSContainsRect(v.bounds,hint.frame));
        [v suggestSmooth];
        assert([v valueForKey:@"smoothHint"]==hint && !mirror.route.pending);
    }
    NSButton *hint=[v valueForKey:@"smoothHint"];
    [hint performClick:nil];
    assert(mirror.route.pending && mirror.route.requestedMbps==6 && mirror.input.events.count==before);
    mirror.route.pending=NO; mirror.route.requestedMbps=0;
    mirror.source.desktop=NO; mirror.source.negotiatedMbps=6;
    [v updateSession];
    assert(![v valueForKey:@"smoothHint"] && ![v valueForKey:@"meter"]);
    // A different negotiated rate is reflected when the new session builds its menus.
    main=[[NSMenu alloc] initWithTitle:@"restarted"];
    [v addControlMenuTo:main];
    controls=[main itemWithTitle:MirrorText(@"Controls")].submenu;
    for(NSString *linkType in @[@"USB",MirrorText(@"Wi-Fi")]){
        MirrorTransport live=[linkType isEqual:@"USB"]?MirrorTransportWired:MirrorTransportNetwork;
        MirrorUpdateTransport(mirror.device.identifier,live,YES);
        checkVideoRates(v,controls,6);
        checkVideoRates(v,[v moreMenu],6);
    }
    puts("USB 和无线共用视频码率菜单，七档切换、重复选择、当前勾选和高清流畅快捷操作通过");
    puts("隐藏帧率计时仍监测无线，提示不重连，按钮切流畅、菜单回高清、插线撤销提示通过");
    MirrorUpdateTransport(@"other-device",MirrorTransportWired,NO);
    assert(!mirror.route.pending && mirror.route.transport==MirrorTransportNetwork);
    MirrorUpdateTransport(mirror.device.identifier,MirrorTransportWired,NO);
    assert(mirror.route.pending && mirror.input.events.count==before);
    puts("原隧道插拔保留窗口和音量、同步悬浮栏与标题、隔离其他设备、隧道更换后重连通过");
    [prefs removeObjectForKey:@"MirrorMacMuted.PHONE-KEY-TEST"];
    [prefs removeObjectForKey:@"MirrorPlaybackPercent.PHONE-KEY-TEST"];
    [prefs removeObjectForKey:@"MirrorVolumePair.PHONE-KEY-TEST"];
    mirrorAudioStop();
    puts("镜像音量、长按跨静音、光标恢复、选字、联动和设备音量快捷键通过，未向设备发送输入");
}}
