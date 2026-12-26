// Adapted from ipb 0.6.0. See LICENSE-ipb.
#import "../UI/MirrorWindow.h"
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
    if(deviceNeedsAttention()) mirrorSoundCancelRequest(&mirror.sound);
    if(!before && deviceNeedsAttention()){
        releaseAllInput();
        [(MirrorView*)mirror.window.contentView cancelComposition];
    }
    [(MirrorView*)mirror.window.contentView updateSession];
}

NSWindow *MirrorReconnectWindow(NSString *identifier){
    NSWindow *window=makeMirrorReconnectWindow(identifier);
    if(window) mirror.reconnectingWindow=window;
    return window;
}

static MirrorDelegate *makeMirrorDelegate(NSWindow *window,MirrorView *view){
    return [[MirrorDelegate alloc] initWithWindow:window content:view
        closing:^BOOL{ return mirror.closing; }
        videoSize:^CGSize{ return mirror.display.videoSize; }
        releaseInput:^{ releaseAllInput(); }
        requestClose:^{ requestClose(); }];
}

static void createWindow(void){
    mirror.window=mirror.reconnectingWindow.visible ? mirror.reconnectingWindow : nil;
    BOOL reusing=mirror.window!=nil;
    if(reusing){
        mirror.window.delegate=nil;
        mirror.window.styleMask|=NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable;
    }else mirror.window=makeMirrorWindow(NSMakeRect(0,0,880,578));
    mirror.window.title=mirror.device.name;
    if(!reusing) mirror.window.animationBehavior=NSWindowAnimationBehaviorDocumentWindow;
    MirrorView *view=makeMirrorView(mirror.window.contentView.bounds);
    MirrorDelegate *delegate=makeMirrorDelegate(mirror.window,view);
    mirror.windowDelegate=delegate;
    NSApp.delegate=delegate;
    mirror.window.delegate=delegate;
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
    mirrorPositionWindow(mirror.window,size,mirror.device.identifier); [mirror.window makeKeyAndOrderFront:nil];
    [delegate beginRememberingForDevice:mirror.device.identifier];
    [mirror.window makeFirstResponder:view]; [NSApp activateIgnoringOtherApps:YES];
    [view previewBar];
}
