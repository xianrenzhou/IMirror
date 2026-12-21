// Adapted from ipb 0.6.0. See LICENSE-ipb.
#include "WindowPlacement.h"
static void refreshTransportControls(void){
    [(MirrorView*)mirror.window.contentView showTransportChange];
}
static void refreshSoundControls(void){
    [(MirrorView*)mirror.window.contentView updateSession];
}
static void pauseSessionControls(void){
    MirrorView *view=(MirrorView *)mirror.window.contentView;
    [view cancelComposition];
    [view updateSession];
}
static void refreshSessionControls(NSDictionary *screen,NSDictionary *lock){
    BOOL before=deviceNeedsAttention();
    NSString *state=screen[@"backlightState"];
    if([state isKindOfClass:NSString.class])
        mirror.device.screenOff=[state.lowercaseString containsString:@"off"] || [state isEqual:@"inactive"];
    if([lock[@"passcodeRequired"] isKindOfClass:NSNumber.class])
        mirror.device.passcodeRequired=[lock[@"passcodeRequired"] boolValue];
    mirror.device.lastUnlocked=(!deviceNeedsAttention() && [lock[@"passcodeRequired"] isEqual:@NO] &&
                       [state isEqual:@"activeOn"])?nowSec():0;
    if(deviceNeedsAttention()) atomic_store(&mirror.sound.deadline,0);
    if(!before && deviceNeedsAttention()){
        releaseAllInput();
        [(MirrorView*)mirror.window.contentView cancelComposition];
    }
    [(MirrorView*)mirror.window.contentView updateSession];
}
@interface MirrorDelegate : NSObject <NSWindowDelegate,NSApplicationDelegate>
- (void)beginRemembering;
- (void)finishRemembering;
@end
@implementation MirrorDelegate {
    BOOL _placingWindow,_changingFullScreen;
    NSString *_placementKey;
    NSTimer *_saveTimer;
}
- (void)savePlacement {
    [_saveTimer invalidate]; _saveTimer=nil;
    if(!_placementKey || _changingFullScreen) return;
    NSDictionary *record=mirrorPlacement(mirror.window);
    if(record) [NSUserDefaults.standardUserDefaults setObject:record forKey:_placementKey];
}
- (void)scheduleSave {
    if(!_placementKey || _changingFullScreen || (mirror.window.styleMask&NSWindowStyleMaskFullScreen)) return;
    if(_saveTimer){
        _saveTimer.fireDate=[NSDate dateWithTimeIntervalSinceNow:.3];
        return;
    }
    __weak MirrorDelegate *weakSelf=self;
    _saveTimer=[NSTimer scheduledTimerWithTimeInterval:.3 repeats:NO block:^(NSTimer *timer){
        [weakSelf savePlacement];
    }];
}
- (void)beginRemembering {
    _placementKey=mirrorPlacementKey(mirror.device.identifier);
    [self scheduleSave];
}
- (void)finishRemembering {
    [self savePlacement];
    // Switching devices or reconnecting can immediately execv a new process.
    if(_placementKey) [NSUserDefaults.standardUserDefaults synchronize];
    _placementKey=nil;
}
- (void)releaseFocus {
    releaseAllInput();
    MirrorView *view=(MirrorView*)mirror.window.contentView;
    [view cancelComposition];
    [view setTextContextActive:NO];
}
- (BOOL)windowShouldClose:(NSWindow*)window { requestClose(); return NO; }
// AppKit can change the frame without going through fitWindow (dragging a
// corner, moving, zooming, or restoring). Reconcile both position and size.
- (void)placeWindow:(NSWindow *)window {
    if(_placingWindow || _changingFullScreen || mirror.closing) return;
    MirrorView *view=(MirrorView*)window.contentView;
    // Both drag surfaces constrain before each move. Reapplying bounds
    // from the system move notification can pull it back to the old screen.
    if(!view.isDraggingBar && window.screen && window.isVisible && !(window.styleMask&NSWindowStyleMaskFullScreen)){
        NSRect frame=mirrorWindowFrame(window.frame,window.screen.visibleFrame);
        if(!NSEqualRects(frame,window.frame)){
            _placingWindow=YES;
            [window setFrame:frame display:YES];
            _placingWindow=NO;
        }
    }
    [view repositionBar];
    [self scheduleSave];
}
- (NSSize)windowWillResize:(NSWindow *)window toSize:(NSSize)size {
    if(_changingFullScreen || !window.screen || (window.styleMask&NSWindowStyleMaskFullScreen)) return size;
    return mirrorLimitSize(size,window.screen.visibleFrame);
}
- (void)windowDidMove:(NSNotification*)n { [self placeWindow:n.object]; }
- (void)windowDidResize:(NSNotification*)n { [self placeWindow:n.object]; }
- (void)windowDidEndLiveResize:(NSNotification*)n { [self placeWindow:n.object]; }
- (void)windowWillMiniaturize:(NSNotification*)n {
    [self savePlacement];
    [(MirrorView*)mirror.window.contentView hideBar];
}
- (void)windowWillEnterFullScreen:(NSNotification*)n {
    [self savePlacement];
    _changingFullScreen=YES;
    [(MirrorView*)[n.object contentView] setFullScreenControls:YES];
}
- (void)windowWillExitFullScreen:(NSNotification*)n {
    _changingFullScreen=YES;
}
- (void)windowDidChangeScreen:(NSNotification*)n {
    if([(MirrorView*)mirror.window.contentView isDraggingBar]) return;
    if(!_changingFullScreen && mirror.display.videoSize.width>0 && mirror.display.videoSize.height>0) fitWindow(mirror.display.videoSize);
}
- (void)finishFullScreenChange:(NSWindow *)window fullScreen:(BOOL)fullScreen {
    // AppKit may replace the title bar and its buttons during the animation.
    [(MirrorView*)window.contentView setFullScreenControls:fullScreen];
    _changingFullScreen=NO;
    if(!fullScreen && !mirror.closing && mirror.display.videoSize.width>0 && mirror.display.videoSize.height>0)
        fitWindow(mirror.display.videoSize);
    [self placeWindow:window];
}
- (void)windowDidEnterFullScreen:(NSNotification*)n {
    [self finishFullScreenChange:n.object fullScreen:YES];
}
- (void)windowDidExitFullScreen:(NSNotification*)n {
    [self finishFullScreenChange:n.object fullScreen:NO];
    [(MirrorView*)[n.object contentView] previewBar];
}
- (void)windowDidFailToEnterFullScreen:(NSWindow *)window {
    [self finishFullScreenChange:window fullScreen:NO];
}
- (void)windowDidFailToExitFullScreen:(NSWindow *)window {
    [self finishFullScreenChange:window fullScreen:YES];
}
- (void)windowDidBecomeKey:(NSNotification*)n { [(MirrorView*)mirror.window.contentView setTextContextActive:YES]; }
- (void)windowDidResignKey:(NSNotification*)n { [(MirrorView*)mirror.window.contentView hideBar]; [self releaseFocus]; }
- (void)applicationDidBecomeActive:(NSNotification*)n {
    if(!mirror.closing && mirror.window.isMiniaturized) [mirror.window deminiaturize:nil];
    if(mirror.window.isKeyWindow) [(MirrorView*)mirror.window.contentView setTextContextActive:YES];
}
- (void)applicationDidResignActive:(NSNotification*)n { [self releaseFocus]; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication*)app {
    requestClose(); return NSTerminateCancel;
}
@end

// Prefer the wider side of the original window. Only resize the new mirror,
// respecting its content aspect ratio, minimum size and title bar.
static NSRect adjacentFrame(NSRect screen,NSRect parent,NSSize content,NSSize minimum,NSSize chrome){
    const CGFloat gap=12;
    CGFloat left=NSMinX(parent)-NSMinX(screen)-gap,right=NSMaxX(screen)-NSMaxX(parent)-gap;
    CGFloat scale=MIN(1,MIN((MAX(left,right)-chrome.width)/content.width,
                            (screen.size.height-chrome.height)/content.height));
    scale=MIN(1,MAX(scale,MAX(minimum.width/content.width,minimum.height/content.height)));
    NSSize size=NSMakeSize(round(content.width*scale)+chrome.width,round(content.height*scale)+chrome.height);
    CGFloat x=right>=left ? NSMaxX(parent)+gap : NSMinX(parent)-gap-size.width;
    x=MAX(NSMinX(screen),MIN(x,NSMaxX(screen)-size.width));
    CGFloat y=MAX(NSMinY(screen),MIN(NSMaxY(parent),NSMaxY(screen))-size.height);
    return NSMakeRect(x,y,size.width,size.height);
}
static void positionWindow(NSWindow *window,NSSize ratio){
    // A one-time frame from a live update wins over the older saved value.
    // Otherwise restore this device before falling back to a sibling or center.
    NSRect restored=NSZeroRect;
    const char *resume=getenv("IPADMIRROR_RESUME_FRAME");
    if(resume && [NSProcessInfo.processInfo.arguments containsObject:@"--resume"]){
        restored=mirrorRestorePlacement(@{@"frame":[NSString stringWithUTF8String:resume] ?: @""},ratio);
        unsetenv("IPADMIRROR_RESUME_FRAME");
    }
    NSString *key=mirrorPlacementKey(mirror.device.identifier);
    if(NSIsEmptyRect(restored) && key)
        restored=mirrorRestorePlacement([NSUserDefaults.standardUserDefaults dictionaryForKey:key],ratio);
    if(!NSIsEmptyRect(restored)){
        [window setFrame:restored display:NO];
        return;
    }
    NSString *hint=NSProcessInfo.processInfo.environment[@"IPADMIRROR_BESIDE"];
    NSRect parent=hint ? NSRectFromString(hint) : NSZeroRect;
    NSSize content=window.contentView.bounds.size, frame=window.frame.size;
    if(!NSIsEmptyRect(parent) && content.width>0 && content.height>0){
        for(NSScreen *screen in NSScreen.screens){
            if(!NSPointInRect(NSMakePoint(NSMidX(parent),NSMidY(parent)),screen.frame)) continue;
            NSSize chrome=NSMakeSize(frame.width-content.width,frame.height-content.height);
            NSRect next=adjacentFrame(mirrorWorkArea(screen.visibleFrame),parent,content,window.contentMinSize,chrome);
            [window setFrame:mirrorWindowFrame(next,screen.visibleFrame) display:NO];
            return;
        }
    }
    [window center];
    if(window.screen) [window setFrame:mirrorWindowFrame(window.frame,window.screen.visibleFrame) display:NO];
}
static NSWindow *makeMirrorWindow(NSRect rect){
    NSWindow *window=[[NSWindow alloc] initWithContentRect:rect
        styleMask:NSWindowStyleMaskFullSizeContentView|NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable
        backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed=NO;
    window.backgroundColor=NSColor.clearColor; window.opaque=NO;
    return window;
}

// The picker owns this window during discovery. Reuse it for live video so
// the chooser and the normal window opening animation never flash in between.
NSWindow *MirrorReconnectWindow(NSString *identifier){
    NSString *key=mirrorPlacementKey(identifier);
    if(!key) return nil;
    NSDictionary *saved=[NSUserDefaults.standardUserDefaults dictionaryForKey:key];
    NSRect frame=mirrorRestorePlacement(saved,mirrorReadRect(saved[@"frame"]).size);
    if(NSIsEmptyRect(frame)) return nil;
    NSWindow *window=makeMirrorWindow(frame);
    window.animationBehavior=NSWindowAnimationBehaviorNone;
    window.titleVisibility=NSWindowTitleHidden;
    window.titlebarAppearsTransparent=YES;
    window.movable=NO;
    window.styleMask&=~(NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable);
    [window standardWindowButton:NSWindowZoomButton].hidden=YES;
    [window standardWindowButton:NSWindowMiniaturizeButton].hidden=YES;
    [window setFrame:frame display:NO];
    mirror.reconnectingWindow=window;
    return window;
}

static void createWindow(void){
    MirrorDelegate *delegate=[MirrorDelegate new];
    mirror.windowDelegate=delegate;
    NSApp.delegate=delegate;
    mirror.window=mirror.reconnectingWindow.visible ? mirror.reconnectingWindow : nil;
    BOOL reusing=mirror.window!=nil;
    if(reusing){
        mirror.window.delegate=nil;
        mirror.window.styleMask|=NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable;
    }else mirror.window=makeMirrorWindow(NSMakeRect(0,0,880,578));
    mirror.window.delegate=delegate;
    mirror.window.title=mirror.device.name;
    if(!reusing) mirror.window.animationBehavior=NSWindowAnimationBehaviorDocumentWindow;
    MirrorView *view=[[MirrorView alloc] initWithFrame:mirror.window.contentView.bounds];
    view.wantsLayer=YES; view.layer.backgroundColor=NSColor.blackColor.CGColor;
    view.layer.masksToBounds=YES;
    VideoSurface *video=[[VideoSurface alloc] initWithFrame:view.bounds];
    video.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable; video.wantsLayer=YES;
    [view addSubview:video positioned:NSWindowBelow relativeTo:nil];
    // Clip at the same aspect-fit rectangle mapEvent uses, including during resize.
    mirror.display.contentClip=[CALayer layer]; mirror.display.contentClip.masksToBounds=YES;
    [video.layer addSublayer:mirror.display.contentClip];
    mirror.display.nativeClip=[CALayer layer]; mirror.display.nativeClip.masksToBounds=YES;
    [mirror.display.contentClip addSublayer:mirror.display.nativeClip];
    mirror.display.layer=[AVSampleBufferDisplayLayer layer];
    mirror.display.layer.videoGravity=AVLayerVideoGravityResize; // explicit raw-frame geometry owns the aspect ratio
    [mirror.display.nativeClip addSublayer:mirror.display.layer]; mirror.window.contentView=view;
    [view installControls];
    NSMenu *menu=[NSMenu new];
    NSMenuItem *application=[NSMenuItem new]; [menu addItem:application];
    NSMenu *appMenu=[NSMenu new]; application.submenu=appMenu;
    [appMenu addItemWithTitle:[NSString stringWithFormat:MirrorText(@"About %@"),MirrorApplicationName()] action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""].target=NSApp;
    [appMenu addItem:NSMenuItem.separatorItem];
    [appMenu addItemWithTitle:[NSString stringWithFormat:MirrorText(@"Quit %@"),MirrorApplicationName()] action:@selector(terminate:) keyEquivalent:@"q"].target=NSApp;
    NSMenuItem *edit=[NSMenuItem new]; edit.title=MirrorText(@"Edit"); [menu addItem:edit];
    NSMenu *editMenu=[[NSMenu alloc] initWithTitle:MirrorText(@"Edit")]; edit.submenu=editMenu;
    NSArray *titles=@[MirrorText(@"Cut"),MirrorText(@"Copy"),MirrorText(@"Paste"),MirrorText(@"Select All")];
    NSArray *selectors=@[@"cut:",@"copy:",@"paste:",@"selectAll:"];
    NSArray *keys=@[@"x",@"c",@"v",@"a"];
    for(unsigned i=0;i<titles.count;i++){
        NSMenuItem *item=[editMenu addItemWithTitle:titles[i] action:NSSelectorFromString(selectors[i]) keyEquivalent:keys[i]];
        item.target=view;
    }
    [editMenu addItem:NSMenuItem.separatorItem];
    if(directKeyboard()){
        NSMenuItem *next=[editMenu addItemWithTitle:MirrorText(@"Switch iPad Keyboard") action:@selector(nextInputSource:) keyEquivalent:@"i"];
        next.keyEquivalentModifierMask=NSEventModifierFlagShift|NSEventModifierFlagCommand;
        next.target=view;
        next.toolTip=MirrorText(@"Send Control-Space to your iPad to switch keyboards");
    } else {
        NSMenuItem *inputItem=[editMenu addItemWithTitle:MirrorText(@"Input Source") action:nil keyEquivalent:@""];
        NSMenu *inputMenu=[[NSMenu alloc] initWithTitle:MirrorText(@"Input Source")]; inputItem.submenu=inputMenu;
        for(NSString *source in view.inputContext.keyboardInputSources){
            NSMenuItem *item=[inputMenu addItemWithTitle:[NSTextInputContext localizedNameForInputSource:source] ?: source
                action:@selector(selectInputSource:) keyEquivalent:@""];
            item.representedObject=source; item.target=view;
        }
        NSMenuItem *next=[editMenu addItemWithTitle:MirrorText(@"Next Input Source") action:@selector(nextInputSource:) keyEquivalent:@" "];
        next.keyEquivalentModifierMask=NSEventModifierFlagControl; next.target=view;
    }
    [view addControlMenuTo:menu];
    [view updateSession];
    NSMenuItem *windowItem=[NSMenuItem new]; windowItem.title=MirrorText(@"Window"); [menu addItem:windowItem];
    NSMenu *windowMenu=[[NSMenu alloc] initWithTitle:MirrorText(@"Window")]; windowItem.submenu=windowMenu;
    [windowMenu addItemWithTitle:MirrorText(@"Close") action:@selector(performClose:) keyEquivalent:@"w"].target=mirror.window;
    [windowMenu addItemWithTitle:MirrorText(@"Minimize") action:@selector(performMiniaturize:) keyEquivalent:@"m"].target=mirror.window;
    [windowMenu addItemWithTitle:MirrorText(@"Toggle Full Screen") action:@selector(toggleFullScreen:) keyEquivalent:@""].target=mirror.window;
    NSApp.mainMenu=menu;
    [view setNeedsLayout:YES];
    CGSize size=mirror.display.info.nativeSize;
    if(displayRotation()&1) size=CGSizeMake(size.height,size.width);
    if(reusing) mirror.window.contentAspectRatio=size;
    else fitWindow(size);
    positionWindow(mirror.window,size); [mirror.window makeKeyAndOrderFront:nil];
    [delegate beginRemembering];
    [mirror.window makeFirstResponder:view]; [NSApp activateIgnoringOtherApps:YES];
    [view previewBar];
}
