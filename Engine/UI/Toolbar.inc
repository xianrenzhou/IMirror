// Floating controls use the same commands, validators and shortcuts as the menu.
- (void)hideBar { [_bar hide]; }
- (BOOL)isDraggingBar { return _bar.dragging; }
- (void)repositionBar { [_bar reposition]; }
- (void)setFullScreenControls:(BOOL)fullScreen {
    NSWindow *window=self.window;
    _bar.suspended=fullScreen;
    if(fullScreen) [_bar hide];
    window.titleVisibility=fullScreen?NSWindowTitleVisible:NSWindowTitleHidden;
    window.titlebarAppearsTransparent=!fullScreen;
    window.titlebarSeparatorStyle=fullScreen?NSTitlebarSeparatorStyleAutomatic:NSTitlebarSeparatorStyleNone;
    for(NSNumber *kind in @[@(NSWindowCloseButton),@(NSWindowMiniaturizeButton),@(NSWindowZoomButton)])
        [window standardWindowButton:kind.unsignedIntegerValue].hidden=!fullScreen;
    [self updateTrackingAreas];
    self.needsLayout=YES;
}
- (void)previewBar {
    if([_bar showForWindow:self.window]) [_bar deferHide:2.0];
}
- (void)showTransportChange {
    [_meter resetHealth];
    _suggestedSmooth=NO;
    [self updateSession];
    if(_host.status.attention || ![_bar showForWindow:self.window]) return;
    [_bar deferHide:3.0];
    [_bar layoutSubtreeIfNeeded];
    [_bar.route setNeedsDisplay:YES];
    [_panel displayIfNeeded];
    NSLog(@"Mirror bar label usb=%d visible=%d",_host.status.transport==MirrorTransportWired,
          _panel.visible && !_bar.route.hidden && _bar.route.frame.size.width>0);
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if(![_bar availableForWindow:self.window]){
        if(_topEdge) [self removeTrackingArea:_topEdge];
        _topEdge=nil;
        return;
    }
    NSRect edge=NSMakeRect(0,0,self.bounds.size.width,MIN(barRevealDepth,self.bounds.size.height));
    if(_topEdge && NSEqualRects(_topEdge.rect,edge)) return;
    if(_topEdge) [self removeTrackingArea:_topEdge];
    _topEdge=[[NSTrackingArea alloc] initWithRect:edge options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways
        owner:self userInfo:nil];
    [self addTrackingArea:_topEdge];
}
- (void)mouseEntered:(NSEvent *)event {
    if(_topEdge && event.trackingArea==_topEdge && !NSEvent.pressedMouseButtons) [_bar showForWindow:self.window];
}
- (void)mouseExited:(NSEvent *)event {
    if(_topEdge && event.trackingArea==_topEdge) [_bar deferHide:.32];
}
- (NSMenu *)moreMenu {
    NSMenu *menu=[_controlMenu copy];
    for(NSMenuItem *item in menu.itemArray){
        if(item.action!=@selector(performControl:)) continue;
        NSString *symbol=bindings[item.tag].symbol;
        if(item.tag==LockAction && _host.status.screenOff) symbol=@"sun.max";
        if(item.tag==RotateLeft && _display->rotationLocked) symbol=@"lock.rotation";
        if(item.tag==MuteAction) item.image=_bar.speaker.image;
        else if(symbol) item.image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    }
    return menu;
}
- (void)showMore:(NSButton *)sender {
    [self popUpBarMenu:[self moreMenu] sender:sender];
}
- (void)showMacros:(NSButton *)sender {
    [self popUpBarMenu:[_input->macros.menu copy] sender:sender];
}
- (void)popUpBarMenu:(NSMenu *)menu sender:(NSButton *)sender {
    [_bar keepVisible];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(NSMinX(sender.frame),-3) inView:_bar];
    [_bar deferHide:.4];
}
- (void)installControls {
    _meterEnabled=[NSUserDefaults.standardUserDefaults boolForKey:@"ShowVideoMeter"];
    NSWindow *window=self.window;
    // Prevent AppKit's title-bar drag fallback, including on an inactive
    // window. Both the video title area and the panel use our bounded drag.
    window.movable=NO;
    window.collectionBehavior=NSWindowCollectionBehaviorFullScreenPrimary;
    window.contentMinSize=NSMakeSize(280,184);
    _panel=[[MirrorBarPanel alloc] initWithContentRect:NSMakeRect(0,0,400,barHeight)
        styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    _panel.backgroundColor=NSColor.clearColor;
    _panel.opaque=NO; _panel.hasShadow=YES;
    _panel.hidesOnDeactivate=NO;
    _panel.releasedWhenClosed=NO;
    _panel.animationBehavior=NSWindowAnimationBehaviorNone;
    _panel.collectionBehavior=NSWindowCollectionBehaviorFullScreenNone|NSWindowCollectionBehaviorIgnoresCycle;
    NSGlassEffectView *glass=[[NSGlassEffectView alloc] initWithFrame:_panel.contentView.bounds];
    glass.cornerRadius=barHeight/2;
    id<MirrorViewHost> host=_host;
    _bar=[[MirrorBar alloc] initWithTarget:self name:(_host.name ?: _host.family) closing:^BOOL{ return host.status.closing; }];
    _bar.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    glass.contentView=_bar;
    _panel.contentView=glass;
    [self setFullScreenControls:(window.styleMask & NSWindowStyleMaskFullScreen)!=0];
    _sleepNote=[NSTextField wrappingLabelWithString:@""];
    _sleepNote.maximumNumberOfLines=2;
    _sleepTitle=[NSTextField labelWithString:@""];
    _sleepTitle.font=[NSFont systemFontOfSize:19 weight:NSFontWeightSemibold];
    _sleepTitle.textColor=NSColor.whiteColor;
    _sleepTitle.lineBreakMode=NSLineBreakByTruncatingTail;
    _sleepTitle.alignment=NSTextAlignmentCenter;
    _sleepSymbol=[NSImageView new];
    _sleepSymbol.contentTintColor=NSColor.whiteColor;
    _sleepSymbol.symbolConfiguration=[NSImageSymbolConfiguration configurationWithPointSize:38 weight:NSFontWeightLight];
    _sleepSymbol.accessibilityElement=NO;
    _sleepStack=[NSStackView stackViewWithViews:@[_sleepSymbol,_sleepTitle,_sleepNote]];
    _sleepStack.orientation=NSUserInterfaceLayoutOrientationVertical;
    _sleepStack.alignment=NSLayoutAttributeCenterX;
    _sleepStack.spacing=7;
    [_sleepStack setCustomSpacing:13 afterView:_sleepSymbol];
    _sleepStack.translatesAutoresizingMaskIntoConstraints=NO;
    _sleepStack.hidden=YES;
    [self addSubview:_sleepStack];
    [NSLayoutConstraint activateConstraints:@[
        [_sleepStack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_sleepStack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_sleepStack.widthAnchor constraintLessThanOrEqualToAnchor:self.widthAnchor multiplier:0.9]
    ]];
    _sleepNote.alignment=NSTextAlignmentCenter;
    _sleepNote.font=[NSFont systemFontOfSize:13];
    _sleepNote.textColor=[NSColor colorWithWhite:1 alpha:.7];
}
- (void)performControl:(id)sender {
    MirrorCommand command=(MirrorCommand)[sender tag];
    [self performAction:command];
    if(command!=ChooseDevice && command!=NewMirrorWindow) [self.window makeFirstResponder:self];
}
- (void)addControlMenuTo:(NSMenu*)main {
    NSMenuItem *section=[main addItemWithTitle:MirrorText(@"Controls") action:nil keyEquivalent:@""];
    NSMenu *menu=[[NSMenu alloc] initWithTitle:MirrorText(@"Controls")]; section.submenu=menu; _controlMenu=menu;
    for(MirrorCommand command=0;command<MirrorCommandCount;command++){
        MirrorBinding binding=bindings[command];
        if(!binding.title) continue;
        if(binding.separatorBefore) [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *item=[menu addItemWithTitle:MirrorText(binding.title) action:@selector(performControl:) keyEquivalent:binding.key];
        item.keyEquivalentModifierMask=binding.modifiers;
        item.tag=command;
        item.target=self;
        if(item.tag==ToggleMeter){
            _meterMenu=item;
            if(_host.directInstalled){
                NSMenuItem *mode=[menu addItemWithTitle:MirrorText(@"Wireless Mode") action:nil keyEquivalent:@""];
                mode.submenu=[[NSMenu alloc] initWithTitle:mode.title];
                NSArray *names=@[MirrorText(@"Standard Wi-Fi"),MirrorText(@"AirPlay Direct (AWDL)")];
                for(NSInteger index=0;index<2;index++){
                    NSMenuItem *option=[mode.submenu addItemWithTitle:names[index] action:@selector(selectWirelessMode:) keyEquivalent:@""];
                    option.target=self; option.tag=index;
                    option.toolTip=index==1?IMDirectPanel.playbackHint:MirrorText(@"Remember this device’s wireless mode. Switching reconnects the wireless session.");
                }
                [mode.submenu addItem:NSMenuItem.separatorItem];
                NSMenuItem *forget=[mode.submenu addItemWithTitle:MirrorText(@"Forget AirPlay Pairing…")
                    action:@selector(forgetAirPlay:) keyEquivalent:@""];
                forget.target=self;
            }
            NSMenuItem *rates=[menu addItemWithTitle:MirrorText(@"Video Bitrate") action:nil keyEquivalent:@""];
            rates.hidden=_host.status.direct;
            rates.submenu=[[NSMenu alloc] initWithTitle:rates.title];
            for(int i=0;i<MirrorQualityCount;i++){
                int32_t mbps=mirrorQualities[i].mbps;
                if(mbps==MirrorSmoothMbps) [rates.submenu addItem:NSMenuItem.separatorItem];
                NSString *suffix=mbps==MirrorHDMbps?MirrorText(@" (Default)"):mbps==MirrorSmoothMbps?MirrorText(@" (Smooth)"):@"";
                NSString *text=[NSString stringWithFormat:@"%d Mbps%@",mbps,suffix];
                NSMenuItem *rate=[rates.submenu addItemWithTitle:text action:@selector(changeQuality:) keyEquivalent:@""];
                rate.tag=mbps;
                rate.target=self;
                rate.state=_host.status.negotiatedMbps==mbps?NSControlStateValueOn:NSControlStateValueOff;
                rate.toolTip=MirrorText(@"Set the video bitrate limit for this session. Changing it briefly reconnects the device.");
            }
            _bufferMenu=[menu addItemWithTitle:MirrorText(@"Adaptive Wi-Fi Buffering") action:@selector(toggleBuffering:) keyEquivalent:@""];
            _bufferMenu.target=self;
            _bufferMenu.toolTip=MirrorText(@"Smooth uneven Wi-Fi delivery with up to 50 ms of video buffering. USB is unaffected.");
            _qualityMenu=[menu addItemWithTitle:@"" action:@selector(changeQuality:) keyEquivalent:@""];
            _qualityMenu.target=self;
            _qualityMenu.hidden=_host.status.direct;
            _qualityMenu.toolTip=MirrorText(@"Switching briefly reconnects the device. The next session starts in HD when available.");
        }
        if(item.tag==LockAction) _lockMenu=item;
        if(item.tag==MuteAction){
            _soundMenu=item;
            if(_host.sound.canLink){
                NSString *title=[NSString stringWithFormat:MirrorText(@"Link Audio with This %@"),_host.family];
                _linkMenu=[menu addItemWithTitle:title action:@selector(toggleSoundLink:) keyEquivalent:@""];
                _linkMenu.target=self;
                _linkMenu.toolTip=[NSString stringWithFormat:MirrorText(@"When playback starts, mute your %@ if audio is playing on the Mac. Restore device audio when Mac playback is off."),_host.family];
            }
        }
    }
    [_host prepareMacros];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *macros=[menu addItemWithTitle:MirrorText(@"Macros") action:nil keyEquivalent:@""];
    macros.image=[NSImage imageWithSystemSymbolName:@"record.circle" accessibilityDescription:nil];
    [_input->macros installIn:main controls:macros];
}

- (void)forgetAirPlay:(id)sender {
    if(!_host.status.ready || _host.status.pending || _host.status.closing || self.window.attachedSheet || !_host.hasPairing) return;
    NSAlert *alert=[NSAlert new];
    alert.messageText=MirrorText(@"Forget AirPlay Pairing?");
    alert.informativeText=MirrorText(@"Only this device’s AirPlay pairing on this Mac will be removed. The next direct connection will need a new code.");
    [alert addButtonWithTitle:MirrorText(@"Cancel")];
    [alert addButtonWithTitle:MirrorText(@"Forget Pairing")].hasDestructiveAction=YES;
    id<MirrorViewHost> host=_host;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response){
        if(response!=NSAlertSecondButtonReturn || host.status.closing || host.status.pending) return;
        if(![host forgetPairing]){
            NSAlert *failure=[NSAlert new];
            failure.messageText=MirrorText(@"Couldn’t remove AirPlay pairing");
            [failure runModal];
        }else if(!host.status.direct) [self->_notice showMessage:MirrorText(@"AirPlay pairing removed") symbol:@"checkmark"];
    }];
}
- (void)selectWirelessMode:(NSMenuItem *)sender {
    if(sender.state==NSControlStateValueOn || !_host.status.ready || self.window.attachedSheet) return;
    [_host selectDirect:sender.tag==1];
    if(_host.status.transport==MirrorTransportWired)
        [_notice showMessage:MirrorText(@"Saved for the next wireless session") symbol:@"wifi"];
}
- (void)toggleSoundLink:(NSMenuItem *)sender {
    if(!_host.status.ready || _host.status.closing || self.window.attachedSheet || ![_host toggleSoundLink]) return;
    [self updateSession];
    [_notice showMessage:[NSString stringWithFormat:_host.sound.linked?
        MirrorText(@"Audio will sync on the next toggle or connection to your %@"):MirrorText(@"Audio link off for this %@"),_host.family] symbol:@"link"];
}

- (BOOL)canToggleBuffering {
    return _host.status.transport==MirrorTransportNetwork && _host.status.ready && !_host.status.closing &&
        !_host.status.pending && !self.window.attachedSheet && !_host.status.failed;
}
- (void)toggleBuffering:(id)sender {
    if(![self canToggleBuffering] || ![_host toggleBuffering]) return;
    [self updateMeter];
}

- (BOOL)canChangeQuality {
    return !_host.status.direct && mirrorKnownTransport(_host.status.transport) && _host.status.ready && !_host.status.closing && !_host.status.pending &&
        !_host.status.attention && !_host.sound.busy && !self.window.attachedSheet &&
        !atomic_load(&_display->saving) && !_host.status.failed;
}
- (void)changeQuality:(id)sender {
    if(![self canChangeQuality]) return;
    if(![sender isKindOfClass:NSMenuItem.class] &&
       (!sender || sender!=_smoothHint || _host.status.transport!=MirrorTransportNetwork)) return;
    // Only an explicit button/menu action may restart a healthy session.
    [_host selectRate:(int32_t)[sender tag]];
}
- (void)suggestSmooth {
    if(_suggestedSmooth || _host.status.transport!=MirrorTransportNetwork || ![self canChangeQuality] || !_host.status.desktop ||
       !_keypad.hidden || _input->pointer.pressed || _input->scroll.active || [self hasMarkedText]) return;
    _suggestedSmooth=YES;
    NSButton *hint=[NSButton buttonWithTitle:MirrorText(@"Wi-Fi lag · Use Smooth") target:self action:@selector(changeQuality:)];
    hint.image=[NSImage imageWithSystemSymbolName:@"wifi.exclamationmark" accessibilityDescription:nil];
    hint.imagePosition=NSImageLeading;
    hint.tag=MirrorSmoothMbps;
    hint.bezelStyle=NSBezelStyleRounded;
    hint.toolTip=MirrorText(@"Lower the Wi-Fi bitrate and briefly reconnect. You can also switch in More Controls.");
    hint.refusesFirstResponder=YES;
    _smoothHint=hint;
    [self addSubview:hint positioned:NSWindowBelow relativeTo:_keypad];
    [self updateMeter];
    [self setNeedsLayout:YES];
    NSLog(@"Mirror wireless smooth suggestion");
    __weak MirrorView *owner=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        MirrorView *view=owner;
        if(view && view->_smoothHint==hint){
            [hint removeFromSuperview];
            view->_smoothHint=nil;
        }
    });
}
- (void)updateMeter {
    BOOL wireless=_host.status.transport==MirrorTransportNetwork,hd=_host.status.desktop;
    _bufferMenu.hidden=!wireless;
    _bufferMenu.state=_host.status.buffering?NSControlStateValueOn:NSControlStateValueOff;
    _qualityMenu.tag=mirrorDefaultRate(!hd);
    _qualityMenu.title=hd?MirrorText(@"Switch to Smooth"):MirrorText(@"Switch to HD");
    BOOL active=!_host.status.attention && !_host.status.closing;
    BOOL watch=active && wireless && hd && !_suggestedSmooth;
    if(!active || !wireless || !hd){
        [_smoothHint removeFromSuperview];
        _smoothHint=nil;
    }
    _meterMenu.state=_meterEnabled?NSControlStateValueOn:NSControlStateValueOff;
    if(!active || (!_meterEnabled && !watch)){
        [_meter removeFromSuperview];
        _meter=nil;
        return;
    }
    if(!_meter){
        id<MirrorViewHost> host=_host;
        _meter=[[MirrorMeterView alloc] initWithFrame:NSMakeRect(0,0,172,26) source:^MirrorMeterSnapshot{
            return host.meter;
        }];
        [self addSubview:_meter positioned:NSWindowBelow relativeTo:_keypad];
    }
    // The HUD and the stall detector share the same socket sample.
    _meter.hidden=!_meterEnabled;
    if(watch && !_meter.onStall){
        __weak MirrorView *owner=self;
        _meter.onStall=^{ [owner suggestSmooth]; };
    }
    if(!watch) _meter.onStall=nil;
    [self setNeedsLayout:YES];
}

- (void)updateSession {
    [self updateMeter];
    NSString *rotation=_display->rotationLocked?MirrorText(@"Rotation Locked"):MirrorText(@"Rotate Left");
    _bar.rotate.accessibilityLabel=rotation;
    _bar.rotate.toolTip=_display->rotationLocked?_host.rotationHint:[rotation stringByAppendingFormat:@"  %@",mirrorShortcut(RotateLeft)];
    _bar.rotate.image=[NSImage imageWithSystemSymbolName:_display->rotationLocked?@"lock.rotation":@"rotate.left"
                                  accessibilityDescription:rotation];
    BOOL available=_host.audioAvailable;
    BOOL flowing=available && mirrorInputNow(_input)-_host.lastDecoded<3;
    _linkMenu.state=_host.sound.linked?NSControlStateValueOn:NSControlStateValueOff;
    NSString *sound=_host.sound.busy?MirrorText(@"Switching audio…"):!available?MirrorText(@"Mirror audio unavailable"):_host.sound.linked?
        [NSString stringWithFormat:_host.sound.muted?MirrorText(@"Play audio on Mac and mute %@"):MirrorText(@"Stop Mac playback and restore audio on %@"),_host.family]:
        (_host.sound.muted?MirrorText(@"Turn On Mac Audio"):MirrorText(@"Stop Mac Audio"));
    NSString *audioSymbol=_host.sound.busy?@"arrow.triangle.2.circlepath":!available?@"speaker.badge.exclamationmark":_host.sound.muted?@"speaker.slash":@"speaker.wave.2.fill";
    NSString *soundStatus=!available?MirrorText(@"Unavailable"):_host.sound.muted?MirrorText(@"Mac playback off"):
        !flowing?MirrorText(@"Waiting for audio"):mirrorInputNow(_input)-_host.lastPlayedSignal>=1?MirrorText(@"Connected, waiting for sound"):
        _host.outputReady?MirrorText(@"Playing"):MirrorText(@"Check Mac output and volume");
    _bar.speaker.image=[NSImage imageWithSystemSymbolName:audioSymbol accessibilityDescription:sound];
    _bar.speaker.accessibilityLabel=sound;
    _soundMenu.state=available && !_host.sound.muted?NSControlStateValueOn:NSControlStateValueOff;
    if(available && !_host.sound.muted && (_host.sound.linked || _host.status.direct))
        soundStatus=[soundStatus stringByAppendingFormat:MirrorText(@" · Playback volume %d%%  ⌘↑ ⌘↓"),_host.sound.percent];
    if(available && _host.sound.pending)
        soundStatus=[soundStatus stringByAppendingFormat:_host.sound.muted?
            MirrorText(@" · Will restore %@ audio when playback starts"):MirrorText(@" · Will mute %@ when playback starts"),_host.family];
    _bar.speaker.toolTip=[NSString stringWithFormat:@"%@  %@ · %@",sound,mirrorShortcut(MuteAction),soundStatus];
    _bar.speaker.enabled=_host.canChangeSound;
    NSString *lock=[NSString stringWithFormat:(_host.status.screenOff?MirrorText(@"Wake %@"):_host.status.passcodeRequired?MirrorText(@"Turn Off %@ Screen"):MirrorText(@"Lock %@")),_host.family];
    _lockMenu.title=lock;
    NSString *routeName=_host.status.direct?(_host.status.directReady?@"AWDL":MirrorText(@"Connecting")):mirrorTransportLabel(_host.status.transport);
    _bar.route.stringValue=_host.status.screenOff?MirrorText(@"Asleep"):_host.status.passcodeRequired?MirrorText(@"Locked"):routeName;
    _bar.toolTip=[NSString stringWithFormat:MirrorText(@"%@ · %@    Drag to move window"),_host.name,routeName];
    _bar.rotate.enabled=_bar.home.enabled=_bar.switcher.enabled=!_host.status.attention && !_host.status.paused && !_display->control.misses;
    self.window.subtitle=_host.status.screenOff?MirrorText(@"Screen off"):_host.status.passcodeRequired?MirrorText(@"Unlock on the device"):routeName;
    if(_host.status.attention){
        _keypad.hidden=YES;
        _sleepSymbol.image=[NSImage imageWithSystemSymbolName:_host.status.screenOff?@"moon.zzz":@"lock.fill" accessibilityDescription:nil];
        _sleepTitle.stringValue=[NSString stringWithFormat:_host.status.screenOff?MirrorText(@"%@ screen is off"):MirrorText(@"%@ is locked"),_host.family];
        _sleepNote.stringValue=_host.status.screenOff?MirrorText(@"Press ⌘L to wake the screen"):MirrorText(@"Unlock the device to resume");
    }
    _sleepStack.hidden=!_host.status.attention;
    _display->contentClip.hidden=_host.status.attention;
}
