// Real AppKit menus and FIFO, simulated clock and device. Never activates a
// window, reads the pasteboard, or sends a report to a physical device.
#import <assert.h>
#include "../Engine/Media/AudioPlayer.m"
static _Atomic double testNow=100;
#define nowSec() atomic_load(&testNow)
#include "../Engine/Session/MirrorSession.m"

static char output[160];
static size_t used;
static void mark(char value){
    assert(used<sizeof output-1);
    output[used++]=value; output[used]=0;
}
int MirrorSendReport(const void *p,const uint8_t *d,uint32_t s){
    switch(d[0]){
        case MirrorTouchReport: mark((d[3]&0xc0)?'T':'U'); break;
        case MirrorKeyboardReport: mark(d[1]?'K':'R'); break;
        case MirrorPointerReport: mark('P'); break;
        case MirrorScrollReport: mark(d[1]==4?'E':'S'); break;
        default: abort();
    }
    return 0;
}
int MirrorBarrier(const void *p){return 0;}
int MirrorTapButton(const void *p,NSInteger a,NSInteger b){abort();}
int32_t MirrorSetDeviceMediaMute(const void *p,int32_t v,double t,int32_t (*allowed)(double)){abort();}
static void drain(void){
    assert(!dispatch_group_wait(mirror.input.group,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
    assert(!atomic_load(&mirror.failure));
}
static void expect(const char *expected){
    drain();
    if(strcmp(output,expected)) fprintf(stderr,"expected %s, got %s\n",expected,output);
    assert(!strcmp(output,expected)); output[0]=0; used=0;
}
static void advance(double seconds){
    atomic_store(&testNow,nowSec()+seconds);
    [mirror.input.macros tickAt:nowSec()];
    drain();
}
static NSEvent *key(unsigned short code,NSString *text,NSEventModifierFlags flags,BOOL repeat){
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
        timestamp:nowSec() windowNumber:0 context:nil characters:text charactersIgnoringModifiers:text isARepeat:repeat keyCode:code];
}
@interface MacroWindow : NSWindow
@property BOOL focused;
@property(nonatomic,copy) void (^inspectSheet)(NSWindow *);
@end
@implementation MacroWindow
- (BOOL)isKeyWindow { return _focused; }
// Exercise the real menu and save handler without ordering a window on screen.
- (void)beginSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))completion {
    assert(_inspectSheet);
    _inspectSheet(sheet);
    completion(NSModalResponseOK);
}
@end

@interface TestMacros : IMMacroController @end
@implementation TestMacros
- (void)present:(NSAlert *)alert completion:(void (^)(NSModalResponse))completion {
    NSGridView *grid=(NSGridView *)alert.accessoryView;
    if([alert.accessoryView isKindOfClass:NSTextField.class]){
        NSTextField *name=(NSTextField *)alert.accessoryView;
        name.stringValue=name.stringValue.length?@"Renamed":@"Games";
    }else if(grid){
        assert(grid.numberOfRows==6 && grid.frame.size.width>200 && grid.frame.size.height>75);
        NSTextField *name=(NSTextField *)[grid cellAtColumnIndex:1 rowIndex:0].contentView;
        name.stringValue=@"Example";
        IMMacroShortcutField *hotkey=(IMMacroShortcutField *)[grid cellAtColumnIndex:1 rowIndex:1].contentView;
        [hotkey captureEvent:key(122,@"\uf704",NSEventModifierFlagFunction,NO)];
        NSPopUpButton *times=(NSPopUpButton *)[grid cellAtColumnIndex:1 rowIndex:2].contentView;
        [times selectItemAtIndex:1];
    }
    completion(NSAlertFirstButtonReturn);
}
@end

static NSEvent *flagsChanged(unsigned short code,NSEventModifierFlags flags){
    return [NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint modifierFlags:flags
        timestamp:nowSec() windowNumber:0 context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code];
}

static void checkShortcutCapture(void){
    IMMacroShortcutField *field=[[IMMacroShortcutField alloc] initWithShortcut:0];
    NSButton *save=[NSButton new]; field.saveButton=save;
    assert(IMShortcut(0,0)!=0 && IMShortcutValid(IMShortcut(0,0)));
    assert(IMShortcut(0,0)==IMShortcut(0,NSEventModifierFlagCapsLock));
    assert(IMShortcut(18,0)!=IMShortcut(83,NSEventModifierFlagNumericPad));
    assert(IMShortcut(126,0)==IMShortcut(126,NSEventModifierFlagFunction|NSEventModifierFlagNumericPad));
    assert(IMShortcut(0,NSEventModifierFlagShift)!=IMShortcut(0,0));
    assert(IMShortcut(0,NSEventModifierFlagFunction)!=IMShortcut(0,0));
    assert(IMShortcut(56,0)!=IMShortcut(60,0));
    assert([IMShortcutName(IMShortcut(49,0)) isEqual:@"Space"]);
    assert([IMShortcutName(IMShortcut(123,MirrorCmd)) isEqual:@"⌘←"]);
    assert([IMShortcutName(IMShortcut(122,0)) isEqual:@"F1"]);
    assert([IMShortcutName(IMShortcut(0,0)) length]>0);
    assert(IMShortcutFromPreset(13)==IMShortcut(18,MirrorCmd|NSEventModifierFlagOption));
    assert(IMShortcutFromPreset(21)==IMShortcut(25,MirrorCmd|NSEventModifierFlagOption));
    for(NSNumber *n in @[@0,@49,@48,@36,@51,@53,@123,@125,@82,@128,@65535]){
        [field toggleCapture:nil]; assert(!save.enabled);
        [field captureEvent:key(n.unsignedShortValue,@"",0,NO)];
        assert(field.shortcut==IMShortcut(n.unsignedShortValue,0) && save.enabled);
    }
    [field clear:nil]; assert(!field.shortcut);
    field.isTaken=^BOOL(NSInteger s){return s==IMShortcut(0,0);};
    [field toggleCapture:nil];
    [field captureEvent:key(0,@"a",0,NO)];
    assert(!field.shortcut && !save.enabled);
    [field captureEvent:flagsChanged(56,NSEventModifierFlagShift)];
    [field captureEvent:key(0,@"A",NSEventModifierFlagShift,NO)];
    assert(field.shortcut==IMShortcut(0,NSEventModifierFlagShift) && save.enabled);
    [field toggleCapture:nil];
    [field captureEvent:flagsChanged(62,NSEventModifierFlagControl)];
    assert(!save.enabled);
    [field captureEvent:flagsChanged(62,0)];
    assert(field.shortcut==IMShortcut(62,0) && save.enabled);
    [field toggleCapture:nil]; [field toggleCapture:nil];
    assert(field.shortcut==IMShortcut(62,0) && save.enabled);
    puts("Shortcut field: no preset list, key 0, arrows, keypad, Tab/Return/Esc/Delete, standalone modifier, conflicts and clear passed");
}

static void checkTriggers(IMMacroStore *store,MirrorView *v,IMActionMacro *tap){
    // Reload the same saved macro with different bindings. Test the physical
    // key even if the user's current keyboard layout produces other text.
    NSArray *keys=@[key(0,@"q",0,NO),key(49,@" ",0,NO),key(48,@"\t",0,NO),
        key(51,@"\177",0,NO),key(53,@"\033",0,NO),key(126,@"\uf700",NSEventModifierFlagFunction,NO),
        key(15,@"r",MirrorShiftCmd,NO),key(8,@"c",MirrorCmd,NO),
        key(28,@"8",NSEventModifierFlagOption|NSEventModifierFlagShift|NSEventModifierFlagControl,NO)];
    for(NSEvent *event in keys){
        tap.shortcut=IMShortcut(event.keyCode,event.modifierFlags);
        assert([store save:tap]);
        IMMacroController *ctl=[[IMMacroController alloc] initWithStore:store]; mirror.input.macros=ctl;
        [v keyDown:event];
        assert(ctl.playing && !ctl.recording && ctl.playing.shortcut==tap.shortcut);
        [v keyDown:key(event.keyCode,@"",0,YES)];
        assert(ctl.playing);
        advance(.01);
        [v keyDown:key(53,@"\033",0,NO)];
        expect("TU");
        assert(!ctl.playing && !ctl.recording && ipbKeyboardEmpty(mirror.input.held));
    }
    tap.shortcut=IMShortcut(56,0);
    assert([store save:tap]);
    IMMacroController *ctl=[[IMMacroController alloc] initWithStore:store]; mirror.input.macros=ctl;
    [v flagsChanged:flagsChanged(56,NSEventModifierFlagShift)];
    assert(!ctl.playing); expect("");
    [v flagsChanged:flagsChanged(56,0)];
    assert(ctl.playing); advance(.01); [ctl interrupt]; expect("TU");
    [v flagsChanged:flagsChanged(56,NSEventModifierFlagShift)];
    assert(![ctl handleKey:key(0,@"A",NSEventModifierFlagShift,NO)]);
    [v flagsChanged:flagsChanged(56,0)];
    assert(!ctl.playing); expect("");
    [v flagsChanged:flagsChanged(56,NSEventModifierFlagShift)];
    [ctl cancelModifierTap];
    [v flagsChanged:flagsChanged(56,0)];
    assert(!ctl.playing); expect("");
    [v flagsChanged:flagsChanged(55,MirrorCmd)];
    [v flagsChanged:flagsChanged(58,MirrorCmd|NSEventModifierFlagOption)];
    assert([v performKeyEquivalent:key(18,@"1",MirrorCmd|NSEventModifierFlagOption,NO)]);
    [v flagsChanged:flagsChanged(58,MirrorCmd)]; [v flagsChanged:flagsChanged(55,0)];
    assert(ctl.playing); advance(.01); [ctl interrupt]; expect("KR");
    puts("Shortcut playback: custom keys after relaunch, overrides, repeats, tap vs chord, no HID trigger leakage passed");
}

static void checkStore(NSURL *root,IMMacroStore *store){
    IMActionMacro *m=[[IMActionMacro alloc] initWithQuarter:1 includeKeys:NO];
    m.name=@"Tap"; m.shortcut=IMShortcutFromPreset(13); m.interval=.25; m.repetitions=0;
    Event keyEvent={.kind=KeyboardState,.submit=7};
    ipbKeyboardSet(&keyEvent.keyboardState,4,true);
    [m capture:keyEvent];
    [m capture:(Event){.kind=KeyKeyboard,.keyboardUsage=0x20}];
    [m capture:(Event){.kind=PasteText,.pasteFromHost=YES}];
    [m capture:(Event){.kind=KeyHome}];
    [m capture:(Event){.kind=Move,.submit=7}];
    [m capture:(Event){.kind=Down,.x=NAN,.submit=8}];
    assert(!m.count);
    [m capture:(Event){.kind=Down,.mode=BottomEdge,.edgeQuarter=3,.x=.21,.y=.35,.submit=10}];
    assert(![store save:m]);
    [m capture:(Event){.kind=Up,.mode=BottomEdge,.edgeQuarter=3,.x=.21,.y=.35,.submit=10.5}];
    assert([store save:m]);
    IMMacroStore *other=[[IMMacroStore alloc] initWithRoot:root device:NSUUID.UUID.UUIDString];
    assert(!other.load.count);
    IMActionMacro *saved=store.load.firstObject;
    assert(saved.count==2 && saved.shortcut==IMShortcutFromPreset(13) && saved.repetitions==0 && saved.interval==.25);
    assert([saved step:0].edgeQuarter==3 && [saved step:0].mode==BottomEdge);
    assert([saved step:1].submit==.5 && [saved step:0].x==.21 && !saved.containsKeys);
    saved.name=@"Renamed";
    assert([store save:saved] && store.load.count==1 && [store.load.firstObject.name isEqual:saved.name]);
    assert([store remove:saved] && !store.load.count);
    // Truncated, unsupported or malformed steps cannot produce a partial macro.
    NSURL *dir=[NSFileManager.defaultManager contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil options:0 error:nil].firstObject;
    NSURL *bad=[[dir URLByAppendingPathComponent:NSUUID.UUID.UUIDString] URLByAppendingPathExtension:@"plist"];
    NSMutableDictionary *file=[@{@"version":@1,@"name":@"invalid",@"quarter":@0,@"repetitions":@1,
        @"interval":@1,@"shortcut":@1} mutableCopy];
    file[@"actions"]=@[@[@0,@"down",@0,@0,@(-1)],@[@.1,@"up",@0,@0,@(-1)]];
    for(NSInteger preset=0;preset<=21;preset++){
        file[@"shortcut"]=@(preset);
        assert([file writeToURL:bad error:nil] && store.load.count==1);
        assert(store.load.firstObject.shortcut==IMShortcutFromPreset(preset));
    }
    file[@"shortcut"]=@22;
    assert([file writeToURL:bad error:nil] && !store.load.count);
    file[@"version"]=@2;
    file[@"shortcut"]=@(1+NSEventModifierFlagCapsLock);
    assert([file writeToURL:bad error:nil] && !store.load.count);
    file[@"shortcut"]=@(IMShortcut(0,0));
    for(NSArray *action in @[@[@0,@"down",@0,@0,@(-1)],@[@0,@"paste",@123],@[@0,@"up",@0,@0,@0],
                              @[@0,@"keys",@0,@4],@[@0,@"keys",@0,@999],@[@0,@"scroll",@0]]){
        file[@"actions"]=@[action];
        assert([file writeToURL:bad error:nil] && !store.load.count);
    }
    IMActionMacro *limit=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:NO];
    [limit capture:(Event){.kind=Down,.submit=5}];
    [limit capture:(Event){.kind=Move,.submit=310}];
    [limit capture:(Event){.kind=Up,.submit=311}];
    assert(limit.complete && limit.full && limit.duration==IMMacroMaxSeconds);
    puts("Macro storage, device isolation, timing, bounds, privacy and malformed files passed");
}

static void changeField(IMMacroStepEditor *editor,IMStepField tag,NSString *text){
    for(NSTextField *field in [editor valueForKey:@"fields"]){
        if(field.tag!=tag) continue;
        field.stringValue=text;
        [editor controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:field]];
        return;
    }
    abort();
}
static void checkEditor(IMMacroStore *store){
    IMActionMacro *m=[[IMActionMacro alloc] initWithQuarter:1 includeKeys:YES];
    m.name=@"Landscape"; m.shortcut=IMShortcut(49,0); m.repetitions=3; m.interval=.3;
    [m capture:(Event){.kind=Down,.x=.8,.y=.2,.submit=1}];
    [m capture:(Event){.kind=Move,.x=.6,.y=.45,.submit=1.25}];
    [m capture:(Event){.kind=Up,.x=.4,.y=.6,.submit=1.5}];
    [m capture:(Event){.kind=ScrollPrecise,.mode=Scroll,.pointerValid=YES,.pointerX=.2,.pointerY=.4,
        .scroll={.starts=YES,.phase=1,.rawY=3,.accelY=3},.submit=2}];
    [m capture:(Event){.kind=ScrollEnd,.mode=Scroll,.scroll={.ends=YES,.phase=4},.submit=2.25}];
    Event held={.kind=KeyboardState,.submit=3};
    ipbKeyboardSet(&held.keyboardState,4,true);
    [m capture:held]; [m capture:(Event){.kind=KeyboardState,.submit=3.1}];
    assert(m.count==7 && [store save:m]);
    IMMacroStepEditor *editor=[[IMMacroStepEditor alloc] initWithMacro:store.load.lastObject];
    NSButton *save=[editor valueForKey:@"save"];
    NSTableView *table=[editor valueForKey:@"table"];
    assert(save.enabled && table.numberOfRows==3 && table.selectedRow==0);
    [editor moveDown:nil]; [editor duplicate:nil]; [editor moveUp:nil];
    [editor insertTap:nil]; [editor deleteStep:nil];
    assert(table.numberOfRows==4 && table.selectedRow==2);
    [editor reset:nil];
    NSArray<IMMacroStep *> *steps=[editor valueForKey:@"steps"];
    assert(steps.count==3 && steps[0].kind==IMDrag && steps[1].kind==IMScroll && steps[2].kind==IMKeys);
    assert(fabs(steps[0].start.x-.2)<1e-8 && fabs(steps[0].start.y-.2)<1e-8);
    assert(steps[1].delay==.5 && steps[2].originalKey==IMShortcut(0,0));
    changeField(editor,IMWait,@"300"); assert(!save.enabled);
    changeField(editor,IMWait,@"0,25");
    changeField(editor,IMHold,@"1");
    changeField(editor,IMStartX,@"101"); assert(!save.enabled);
    changeField(editor,IMEndY,@"-"); assert(!save.enabled);
    changeField(editor,IMStartX,@"10"); assert(!save.enabled);
    changeField(editor,IMEndY,@"80"); changeField(editor,IMEndX,@"70"); assert(save.enabled);
    [editor select:1];
    changeField(editor,IMScale,@"-200"); changeField(editor,IMStartX,@"65");
    [editor select:2];
    IMMacroShortcutField *field=[editor valueForKey:@"key"];
    [field captureEvent:key(11,@"B",NSEventModifierFlagShift,NO)];
    assert(steps[2].replacementKey==IMShortcut(11,NSEventModifierFlagShift));
    [field clear:nil]; assert(!steps[2].replacementKey);
    [field captureEvent:key(11,@"B",NSEventModifierFlagShift,NO)];
    IMActionMacro *edited=[IMMacroStep apply:steps toMacro:m];
    assert(edited.count==7 && m.duration==2.1 && [m step:0].submit==0 && [m step:0].y==.2);
    assert([edited step:0].submit==.25 && [edited step:2].submit==1.25);
    assert(fabs([edited step:0].x-.8)<1e-8 && fabs([edited step:0].y-.1)<1e-8);
    assert(fabs([edited step:1].x-.5)<1e-8 && fabs([edited step:1].y-.45)<1e-8);
    assert(fabs([edited step:2].x-.2)<1e-8 && fabs([edited step:2].y-.7)<1e-8);
    assert([edited step:3].scroll.rawY==-6 && fabs([edited step:3].pointerX-.65)<1e-8);
    assert(ipbKeyboardHas([edited step:5].keyboardState,5) && ipbKeyboardHas([edited step:5].keyboardState,0xe1));
    assert(ipbKeyboardEmpty([edited step:6].keyboardState));
    assert([store save:edited] && store.load.count==1);
    IMActionMacro *loaded=store.load.lastObject;
    assert([loaded.name isEqual:m.name] && loaded.shortcut==m.shortcut && loaded.interval==.3 && loaded.repetitions==3);
    assert([loaded step:0].submit==.25 && fabs(loaded.duration-2.85)<1e-8);
    assert([IMMacroStep stepsForMacro:loaded].lastObject.originalKey==IMShortcut(11,NSEventModifierFlagShift));
    assert([store remove:loaded]);
    steps[0].duration=300; assert(![IMMacroStep apply:steps toMacro:m]);
    IMMacroStep *tap=IMMacroStep.tap; tap.start=CGPointMake(.1,.99);
    IMActionMacro *bottom=[IMMacroStep apply:@[tap] toMacro:m];
    assert([bottom step:0].mode==BottomEdge && [bottom step:0].edgeQuarter==3 && !bottom.containsKeys);
    IMActionMacro *pad=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:YES];
    [pad capture:(Event){.kind=KeyKeyboard,.keyboardUsage=0x20,.submit=1}];
    IMMacroStep *num=[IMMacroStep stepsForMacro:pad].firstObject;
    assert(num.count==1); num.duration=.2;
    IMActionMacro *longKey=[IMMacroStep apply:@[num] toMacro:pad];
    assert(longKey.complete && longKey.count==2 && [longKey step:1].submit==.2);
    puts("Macro editor: AppKit tools, validation, landscape drag, scroll, keys, first delay and reloading passed");
}

static void checkEditedPlayback(IMMacroStore *store,MirrorView *v,MacroWindow *w){
    IMMacroController *ctl=mirror.input.macros;
    NSMenu *main=[NSMenu new]; [v addControlMenuTo:main];
    NSMenu *macros=[main itemWithTitle:@"Macros"].submenu;
    assert(macros==ctl.menu);
    NSMenuItem *edit=nil;
    for(NSMenuItem *item in macros.itemArray){
        NSMenuItem *candidate=[item.submenu itemWithTitle:@"Edit actions…"];
        IMActionMacro *m=candidate.representedObject;
        if([m.name isEqual:@"Example"]) edit=candidate;
    }
    assert(edit && edit.target==ctl && [ctl validateMenuItem:edit]);
    IMActionMacro *before=edit.representedObject;
    w.inspectSheet=^(NSWindow *sheet){
        IMMacroStepEditor *editor=sheet.windowController;
        assert([editor isKindOfClass:IMMacroStepEditor.class]);
        changeField(editor,IMWait,@"0.2"); changeField(editor,IMHold,@"0.1");
        [editor duplicate:nil]; [editor save:nil];
    };
    [ctl editActions:edit]; w.inspectSheet=nil;
    // Saving replaces the edited macro in place.
    NSMenuItem *play=nil;
    for(NSMenuItem *item in macros.itemArray){
        NSMenuItem *candidate=[item.submenu itemWithTitle:@"Play once"];
        IMActionMacro *m=candidate.representedObject;
        if([m.name isEqual:before.name]) play=candidate;
    }
    assert(play && play.target==ctl);
    IMActionMacro *after=play.representedObject;
    assert(before.count==2 && after.count==4 && after.shortcut==before.shortcut && after.repetitions==2);
    for(IMActionMacro *m in store.load) if([m.name isEqual:before.name]) assert(m.count==4);
    [ctl playOnce:play];
    advance(.10); expect("");
    advance(.11); expect("T"); advance(.10); expect("U");
    advance(.20); expect("T"); advance(.10); advance(.01); expect("U");
    assert(!ctl.playing);
    puts("Menu to sheet to save to simulated playback: edited delay and duplicate tap passed");
}

static void checkShortcutBadge(IMMacroStore *store,MirrorView *view,IMActionMacro *tap,NSEvent *f1){
    IMMacroController *ctl=mirror.input.macros;
    NSString *title=@"Show playback indicator for shortcuts";
    NSString *device=mirror.device.identifier;
    NSMenuItem *toggle=[ctl.menu itemWithTitle:title];
    assert(toggle && toggle.state==NSControlStateValueOn && [ctl validateMenuItem:toggle]);
    assert([view performKeyEquivalent:f1] && ctl.playing);
    assert([[ctl valueForKey:@"badge"] superview]==view);
    // Toggle through the floating menu's copy during playback.
    toggle=[[ctl.menu copy] itemWithTitle:title];
    assert(toggle.target==ctl && toggle.action==@selector(toggleShortcutBadge:));
    assert([NSApp sendAction:toggle.action to:toggle.target from:toggle]);
    assert(![ctl valueForKey:@"badge"] && ctl.playing && [ctl.menu itemWithTitle:@"Stop playback (Esc)"]);
    NSMenuItem *alias=[[[view moreMenu] itemWithTitle:@"Macros"].submenu itemWithTitle:title];
    assert(alias && alias.state==NSControlStateValueOff);
    advance(0); advance(.11); advance(.01); advance(.40); expect("TU");
    assert(ctl.playing && ![ctl valueForKey:@"badge"]);
    advance(.11); advance(.11); advance(.01); expect("TU");
    assert(!ctl.playing && ![ctl valueForKey:@"badge"]);
    IMMacroController *reloaded=[[IMMacroController alloc] initWithStore:store];
    assert([reloaded.menu itemWithTitle:title].state==NSControlStateValueOff);
    mirror.device.identifier=NSUUID.UUID.UUIDString;
    IMMacroController *other=[[IMMacroController alloc] initWithStore:store];
    assert([other.menu itemWithTitle:title].state==NSControlStateValueOn);
    mirror.device.identifier=device;
    assert([view performKeyEquivalent:f1] && ctl.playing && ![ctl valueForKey:@"badge"]);
    advance(.01);
    assert([view performKeyEquivalent:f1] && !ctl.playing);
    expect("TU");
    [ctl play:tap times:1];
    assert([[ctl valueForKey:@"badge"] superview]==view);
    [ctl stop:nil];
    [ctl startRecording:NO];
    assert(ctl.recording && [[ctl valueForKey:@"badge"] superview]==view);
    [ctl discard:nil];
    assert([view performKeyEquivalent:f1] && ctl.playing && ![ctl valueForKey:@"badge"]);
    [view keyDown:key(53,@"\033",0,NO)];
    assert(!ctl.playing);
    assert([view performKeyEquivalent:f1] && ctl.playing);
    toggle=[ctl.menu itemWithTitle:title];
    assert([NSApp sendAction:toggle.action to:toggle.target from:toggle]);
    assert(ctl.playing && [[ctl valueForKey:@"badge"] superview]==view);
    [ctl stop:nil]; expect("");
    assert(![ctl valueForKey:@"badge"] && [ctl.menu itemWithTitle:title].state==NSControlStateValueOn);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:[ctl valueForKey:@"shortcutBadgeKey"]];
    puts("Shortcut badge: live toggle, loop, both stop keys, recording, manual playback, device isolation and persistence passed");
}

static void invoke(NSMenuItem *item){
    assert(item && item.target && [item.target validateMenuItem:item]);
    assert([NSApp sendAction:item.action to:item.target from:item]);
}
// A generated buffer exercises the real Core Image path without opening a
// session. No image data is written to the user's Pictures directory.
static void checkEditorBackground(IMMacroStepEditor *editor,IMMacroCanvas *canvas){
    NSButton *background=[editor valueForKey:@"background"];
    int oldQuarter=mirror.display.quarter;
    CGRect oldRect=mirror.frames.crop.rect;
    assert(!mirror.frames.screenshot && !canvas.backgroundImage && !background.state);
    CVPixelBufferRef frame=NULL;
    assert(CVPixelBufferCreate(NULL,390,844,kCVPixelFormatType_32BGRA,NULL,&frame)==kCVReturnSuccess);
    CVPixelBufferLockBaseAddress(frame,0);
    memset(CVPixelBufferGetBaseAddress(frame),0xff,CVPixelBufferGetBytesPerRow(frame)*844);
    CVPixelBufferUnlockBaseAddress(frame,0);
    mirror.frames.screenshot=frame; mirror.display.quarter=0;
    mirror.frames.crop.rect=CGRectMake(0,0,390,844);
    assert(!canvas.backgroundImage);
    background.state=NSControlStateValueOn; [editor backgroundChanged:background];
    assert(canvas.backgroundImage && CGSizeEqualToSize(canvas.backgroundImage.size,canvas.screenSize));
    background.state=NSControlStateValueOff; [editor backgroundChanged:background];
    assert(!canvas.backgroundImage);
    mirror.display.quarter=1;
    background.state=NSControlStateValueOn; [editor backgroundChanged:background];
    assert(!canvas.backgroundImage && !background.state);
    mirror.display.quarter=0; mirror.device.screenOff=YES;
    background.state=NSControlStateValueOn; [editor backgroundChanged:background];
    assert(!canvas.backgroundImage && !background.state);
    mirror.device.screenOff=NO; mirror.frames.screenshot=NULL;
    mirror.frames.crop.rect=oldRect; mirror.display.quarter=oldQuarter;
    CVPixelBufferRelease(frame);
}

static void checkGroupCommands(NSURL *root,MirrorView *view,MacroWindow *w){
    IMMacroStore *store=[[IMMacroStore alloc] initWithRoot:root device:NSUUID.UUID.UUIDString];
    mirror.display.info.nativeSize=CGSizeMake(1170,2532);
    mirror.display.info.pointScale=3;
    mirror.display.info.deviceQuarter=0;
    IMActionMacro *tap=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:NO];
    tap.name=@"Shortcut"; tap.repetitions=0; tap.shortcut=IMShortcut(0,0); tap.jitterRadius=12;
    tap=[IMMacroStep apply:@[IMMacroStep.tap] toMacro:tap];
    assert([store save:tap]);
    TestMacros *ctl=[[TestMacros alloc] initWithStore:store]; mirror.input.macros=ctl;
    NSMenu *main=[NSMenu new]; [view addControlMenuTo:main];
    NSMenu *menu=ctl.menu;
    NSEvent *a=key(0,@"a",0,NO);
    invoke([menu itemWithTitle:@"New macro group…"]);
    assert(store.groups.count==1);
    NSMenu *group=[menu itemWithTitle:@"Games"].submenu;
    assert([group itemWithTitle:@"Enable this group"].state==NSControlStateValueOn);
    NSMenu *sub=menu.itemArray.lastObject.submenu;
    invoke([[sub itemWithTitle:@"Move to group"].submenu itemWithTitle:@"Games"]);
    assert([store.load.firstObject.groupID isEqual:store.groups.firstObject.identifier]);
    assert([ctl handleKey:a] && ctl.playing);
    advance(.01);
    Event last;
    [[ctl valueForKey:@"lastContact"] getValue:&last size:sizeof(last)];
    assert(last.kind==Down && last.fromMacro && [ctl.playing step:0].x==.5);
    assert(hypot((last.x-.5)*390,(last.y-.5)*844)<=12.00001);
    invoke([[[view moreMenu] itemWithTitle:@"Macros"].submenu itemWithTitle:@"Enable this group"]);
    expect("TU");
    assert(!ctl.playing && !mirror.input.sending.pressed && ![ctl handleKey:a]);
    group=[menu itemWithTitle:@"Games"].submenu;
    sub=group.itemArray.lastObject.submenu;
    NSMenuItem *play=[sub itemWithTitle:@"Play once"];
    assert(play && ![ctl validateMenuItem:play] && [sub itemWithTitle:@"Enable this macro"].state);
    [ctl playOnce:play]; assert(!ctl.playing);
    invoke([sub itemWithTitle:@"Enable this macro"]);
    invoke([[menu itemWithTitle:@"Games"].submenu itemWithTitle:@"Enable this group"]);
    assert(![ctl handleKey:a] && !store.load.firstObject.enabled && store.groups.firstObject.enabled);
    invoke([[menu itemWithTitle:@"Games"].submenu.itemArray.lastObject.submenu itemWithTitle:@"Enable this macro"]);
    assert([ctl handleKey:a]); advance(.01);
    invoke([menu itemWithTitle:@"Enable this macro"]); expect("TU");
    assert(!ctl.playing && ![ctl handleKey:a]);
    invoke([[menu itemWithTitle:@"Games"].submenu.itemArray.lastObject.submenu itemWithTitle:@"Enable this macro"]);
    assert([ctl handleKey:a]); advance(.01);
    invoke([menu itemWithTitle:@"Enable macros"]); expect("TU");
    assert(!ctl.playing && !store.enabled && ![ctl handleKey:a] && ![ctl handleKey:key(15,@"r",MirrorShiftCmd,NO)]);
    [ctl startRecording:YES]; assert(!ctl.recording);
    [view keyDown:a]; mirrorReleaseKeyboard(&mirror.input,NO); expect("KR");
    // Even with master off, both a blank draft and a saved macro can be edited.
    w.inspectSheet=^(NSWindow *sheet){
        IMMacroStepEditor *editor=sheet.windowController;
        NSButton *save=[editor valueForKey:@"save"];
        assert(!save.enabled);
        IMMacroCanvas *canvas=[editor valueForKey:@"canvas"];
        assert(!canvas.backgroundImage && CGSizeEqualToSize(canvas.screenSize,CGSizeMake(390,844)));
        checkEditorBackground(editor,canvas);
        canvas.onInsert(CGPointMake(.2,.3),CGPointZero,NO);
        assert(save.enabled && canvas.steps.count==1 && canvas.steps.firstObject.kind==IMTap);
        [editor deleteStep:nil]; assert(!save.enabled && !canvas.steps.count);
        canvas.onInsert(CGPointMake(.2,.3),CGPointZero,NO);
        canvas.onInsert(CGPointMake(.3,.8),CGPointMake(.5,.4),YES);
        canvas.onEdit(1,CGPointMake(.4,.8),CGPointMake(.5,.3));
        assert(canvas.steps[1].start.x==.4 && canvas.steps[1].end.y==.3);
        [editor reset:nil]; assert(!canvas.steps.count && !save.enabled);
        NSSegmentedControl *tools=[editor valueForKey:@"tools"];
        for(NSInteger i=0;i<4;i++){
            tools.selectedSegment=i;
            assert(tools.selectedSegment==i && tools.enabled);
            assert([NSApp sendAction:tools.action to:tools.target from:tools]);
            assert(canvas.steps.count==(NSUInteger)i+1);
        }
        assert(canvas.steps.count==4 && canvas.steps[1].duration>=.5 && canvas.steps[3].kind==IMKeys);
        [(IMMacroRadiusControl *)[editor valueForKey:@"radius"] setRadius:9];
        assert(canvas.jitterRadius==9);
        [(NSTextField *)[editor valueForKey:@"name"] setStringValue:@"Drawn"];
        [editor save:nil];
    };
    invoke([[menu itemWithTitle:@"Games"].submenu itemWithTitle:@"New virtual macro…"]);
    w.inspectSheet=nil; expect("");
    IMActionMacro *drawn=store.load.firstObject;
    assert(store.load.count==2 && [drawn.name isEqual:@"Drawn"] && drawn.jitterRadius==9);
    assert([drawn.groupID isEqual:store.groups.firstObject.identifier] && drawn.containsKeys && ![store canPlay:drawn]);
    invoke([menu itemWithTitle:@"Enable macros"]);
    invoke([[menu itemWithTitle:@"Games"].submenu itemWithTitle:@"Rename group…"]);
    invoke([[menu itemWithTitle:@"Renamed"].submenu itemWithTitle:@"Dissolve group…"]);
    assert(!store.groups.count && store.load.count==2);
    for(IMActionMacro *m in store.load) assert(!m.groupID && [store canPlay:m]);
    assert([ctl handleKey:a]); advance(.01); [ctl interrupt]; expect("TU");
    puts("Group and master switches, held contact release, key pass-through and virtual authoring passed");
}

int main(void){ @autoreleasepool {
    mirror.input.services=inputServices();
    [NSApplication sharedApplication];
    NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    mirror.device.identifier=NSUUID.UUID.UUIDString;
    mirrorSetFamily(&mirror.device,@"iPad");
    IMMacroStore *store=[[IMMacroStore alloc] initWithRoot:root device:mirror.device.identifier];
    checkShortcutCapture();
    checkStore(root,store);
    checkEditor(store);
    mirror.input.group=dispatch_group_create();
    mirror.input.queue=dispatch_queue_create("test.macros",DISPATCH_QUEUE_SERIAL);
    ipb_bounded_sender_init(&mirror.input.reports);
    MacroWindow *w=[[MacroWindow alloc] initWithContentRect:NSMakeRect(0,0,330,670)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    w.focused=YES; mirror.window=w; mirror.ready=YES;
    mirror.display.videoSize=CGSizeMake(330,670);
    MirrorView *v=makeMirrorView(w.contentView.bounds); w.contentView=v;
    TestMacros *ctl=[[TestMacros alloc] initWithStore:store]; mirror.input.macros=ctl;
    NSMenu *menu=[NSMenu new]; [v addControlMenuTo:menu];
    assert([menu itemWithTitle:@"Macros"].submenu==ctl.menu);
    NSEvent *record=key(15,@"r",MirrorShiftCmd,NO),*stop=key(53,@"\033",0,NO);
    NSEvent *f1=key(122,@"\uf704",0,NO);
    assert([v performKeyEquivalent:record] && ctl.recording);
    NSMenu *recordingMenu=[[v moreMenu] itemWithTitle:@"Macros"].submenu;
    assert([recordingMenu itemWithTitle:@"Enable macros"].state==NSControlStateValueOn);
    assert([recordingMenu itemWithTitle:@"Stop and save…"] && [recordingMenu itemWithTitle:@"Discard recording"]);
    for(unsigned i=0;i<2;i++){
        NSEvent *event=[NSEvent mouseEventWithType:i?NSEventTypeLeftMouseUp:NSEventTypeLeftMouseDown
            location:NSMakePoint(165,335) modifierFlags:0 timestamp:nowSec() windowNumber:w.windowNumber
            context:nil eventNumber:1 clickCount:1 pressure:i?0:1];
        if(i) [v mouseUp:event]; else [v mouseDown:event];
        advance(.10);
    }
    expect("TU");
    assert(ctl.recording.count==2 && fabs([ctl.recording step:0].x-.5)<.001);
    [v keyDown:stop];
    IMActionMacro *tap=store.load.lastObject;
    assert(!ctl.recording && tap.count==2 && tap.shortcut==IMShortcut(122,0) && tap.repetitions==2 && tap.interval==.5);
    assert([[v moreMenu] itemWithTitle:@"Macros"].submenu.numberOfItems>=4);
    assert([ctl.menu.itemArray.lastObject.submenu itemWithTitle:@"Edit actions…"].target==ctl);
    assert([[[v moreMenu] itemWithTitle:@"Macros"].submenu.itemArray.lastObject.submenu itemWithTitle:@"Edit actions…"].target==ctl);
    checkShortcutBadge(store,v,tap,f1);
    assert([v performKeyEquivalent:f1] && ctl.playing);
    advance(0); advance(.06); expect("T");
    advance(.05); advance(.01); advance(.40); expect("U");
    advance(.11); advance(.11); advance(.01); expect("TU");
    assert(!ctl.playing && !mirror.input.sending.pressed);
    [v keyDown:f1]; advance(.01); [v keyDown:stop]; advance(.25);
    expect("TU"); assert(!ctl.playing);
    [ctl play:tap times:0]; advance(.01); advance(.11); advance(.01); advance(.3); advance(.21);
    assert(ctl.playing);
    w.focused=NO; advance(.01); expect("TUTU");
    assert(!ctl.playing && ![v performKeyEquivalent:f1]);
    w.focused=YES;
    mirror.display.info.deviceQuarter=1;
    [ctl play:tap times:1]; assert(!ctl.playing);
    mirror.display.info.deviceQuarter=0;
    [ctl play:tap times:1]; advance(0); mirror.display.info.deviceQuarter=1; advance(.01);
    assert(!ctl.playing); expect("TU");
    mirror.display.info.deviceQuarter=0;
    [ctl play:tap times:1]; advance(0);
    mirrorSubmit(&mirror.input,Down,++mirror.input.gesture,1,.2,.2,nowSec());
    mirrorSubmit(&mirror.input,Up,mirror.input.gesture,1,.2,.2,nowSec());
    expect("TUTU"); assert(!ctl.playing);
    puts("Real menu, simulated tap, F1, repeats, interval, Escape, rotation, manual takeover and focus passed");
    IMActionMacro *wheel=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:YES];
    [wheel capture:(Event){.kind=ScrollPrecise,.mode=Scroll,.pointerValid=YES,.pointerX=.5,.pointerY=.4,
        .scroll={.phase=1,.starts=YES},.submit=1}];
    [wheel capture:(Event){.kind=ScrollEnd,.mode=Scroll,.scroll={.phase=4,.ends=YES},.submit=1.1}];
    [ctl play:wheel times:0]; advance(.01); mirrorReleaseAll(&mirror.input); expect("PSE");
    IMActionMacro *keys=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:YES];
    Event held={.kind=KeyboardState,.submit=3};
    ipbKeyboardSet(&held.keyboardState,4,true);
    [keys capture:held]; [keys capture:(Event){.kind=KeyboardState,.submit=3.1}];
    [keys capture:(Event){.kind=PasteText,.submit=3.2}];
    assert(keys.complete && keys.count==2 && keys.containsKeys);
    [ctl play:keys times:1]; advance(.01); [ctl interrupt]; expect("KR");
    [ctl play:keys times:1]; advance(.01); advance(.12); advance(.01); expect("KR");
    [ctl play:tap times:0]; advance(.01); advance(1); expect("TU"); assert(!ctl.playing);
    dispatch_suspend(mirror.input.queue);
    [ctl play:tap times:0]; [ctl tickAt:nowSec()];
    for(int i=0;i<30;i++) [ctl tickAt:nowSec()+i*.01];
    assert(mirror.input.events.count==1);
    [ctl interrupt]; dispatch_resume(mirror.input.queue); expect("");
    // A queued release still belongs to an already delivered DOWN.
    [ctl play:tap times:1]; advance(.01);
    dispatch_suspend(mirror.input.queue);
    [ctl tickAt:nowSec()+.15];
    assert(mirror.input.events.count==1);
    [ctl interrupt]; dispatch_resume(mirror.input.queue); expect("TU");
    assert(!mirror.input.sending.pressed && !mirror.input.events.count);
    puts("Scroll/key release, playback stall and bounded FIFO passed");
    // Confirm a second shortcut, and verify that a held key cannot start a
    // second loop on autorepeat. Check the passive window does not handle it.
    keys.name=@"Shortcut"; keys.shortcut=IMShortcutFromPreset(13);
    assert([store save:keys]);
    mirrorSetFamily(&mirror.device,@"iPhone");
    mirror.display.info.contentQuarter=0;
    ctl=[[TestMacros alloc] initWithStore:store]; mirror.input.macros=ctl;
    NSEventModifierFlags chord=MirrorCmd|NSEventModifierFlagOption;
    assert([v performKeyEquivalent:key(18,@"1",chord,NO)] && ctl.playing);
    advance(.01);
    assert([v performKeyEquivalent:key(18,@"1",chord,YES)] && ctl.playing);
    advance(.11); advance(.01); expect("KR"); assert(!ctl.playing);
    assert([ctl usedShortcut:IMShortcutFromPreset(13) except:nil] && ![ctl usedShortcut:IMShortcutFromPreset(14) except:nil]);
    // Real producer, including release of a held key on loss of focus.
    [ctl startRecording:YES];
    [v forwardKey:key(0,@"a",0,NO)];
    assert(ctl.recording.count==1 && ctl.recording.containsKeys);
    [ctl interrupt]; expect("KR");
    assert(!ctl.recording && [ctl.menu itemWithTitle:@"Save recording…"]);
    [ctl discard:nil];
    [ctl startRecording:NO];
    [v forwardKey:key(0,@"a",0,NO)]; mirrorReleaseKeyboard(&mirror.input,NO);
    assert(!ctl.recording.count);
    [ctl discard:nil]; expect("KR");
    IMActionMacro *drag=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:NO];
    [drag capture:(Event){.kind=Down,.x=.1,.y=.3,.submit=5}];
    [drag capture:(Event){.kind=Move,.x=.2,.y=.4,.submit=5.21}];
    [drag capture:(Event){.kind=Move,.x=.3,.y=.5,.submit=5.22}];
    [drag capture:(Event){.kind=Up,.x=.3,.y=.5,.submit=5.32}];
    [ctl play:drag times:1]; advance(.01); advance(.17); expect("T");
    advance(.05); advance(.10); advance(.01); expect("TU");
    assert(!ctl.playing);
    [ctl play:drag times:0]; advance(.01);
    mirror.device.screenOff=YES; advance(.03); expect("TU");
    assert(!ctl.playing && !mirror.input.sending.pressed);
    mirror.device.screenOff=NO;
    [ctl play:drag times:0]; advance(.01);
    mirror.route.inputPaused=YES; advance(.03); expect("TU");
    assert(!ctl.playing && !mirror.input.sending.pressed);
    puts("iPhone hotkey, repeat suppression, opt-in keys, draft, drag, lock and paused transport passed");
    mirror.route.inputPaused=NO;
    checkTriggers(store,v,tap);
    checkEditedPlayback(store,v,w);
    checkGroupCommands(root,v,w);
    assert([NSFileManager.defaultManager removeItemAtURL:root error:nil]);
    return 0;
}}
