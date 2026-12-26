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
    if(deviceNeedsAttention() || ![_bar showForWindow:self.window]) return;
    [_bar deferHide:3.0];
    [_bar layoutSubtreeIfNeeded];
    [_bar.route setNeedsDisplay:YES];
    [_panel displayIfNeeded];
    NSLog(@"Mirror bar label usb=%d visible=%d",mirror.route.transport==MirrorTransportWired,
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
        if(item.tag==LockAction && mirror.device.screenOff) symbol=@"sun.max";
        if(item.tag==RotateLeft && mirror.display.rotationLocked) symbol=@"lock.rotation";
        if(item.tag==MuteAction) item.image=_bar.speaker.image;
        else if(symbol) item.image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    }
    return menu;
}
- (void)showMore:(NSButton *)sender {
    [self popUpBarMenu:[self moreMenu] sender:sender];
}
- (void)showMacros:(NSButton *)sender {
    [self popUpBarMenu:[mirror.input.macros.menu copy] sender:sender];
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
    _bar=[[MirrorBar alloc] initWithTarget:self];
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
            NSMenuItem *rates=[menu addItemWithTitle:MirrorText(@"Video Bitrate") action:nil keyEquivalent:@""];
            rates.submenu=[[NSMenu alloc] initWithTitle:rates.title];
            for(int i=0;i<MirrorQualityCount;i++){
                int32_t mbps=mirrorQualities[i].mbps;
                if(mbps==MirrorSmoothMbps) [rates.submenu addItem:NSMenuItem.separatorItem];
                NSString *suffix=mbps==MirrorHDMbps?MirrorText(@" (Default)"):mbps==MirrorSmoothMbps?MirrorText(@" (Smooth)"):@"";
                NSString *text=[NSString stringWithFormat:@"%d Mbps%@",mbps,suffix];
                NSMenuItem *rate=[rates.submenu addItemWithTitle:text action:@selector(changeQuality:) keyEquivalent:@""];
                rate.tag=mbps;
                rate.target=self;
                rate.state=mirrorNegotiatedMbps()==mbps?NSControlStateValueOn:NSControlStateValueOff;
                rate.toolTip=MirrorText(@"Set the video bitrate limit for this session. Changing it briefly reconnects the device.");
            }
            _qualityMenu=[menu addItemWithTitle:@"" action:@selector(changeQuality:) keyEquivalent:@""];
            _qualityMenu.target=self;
            _qualityMenu.toolTip=MirrorText(@"Switching briefly reconnects the device. The next session starts in HD when available.");
        }
        if(item.tag==LockAction) _lockMenu=item;
        if(item.tag==MuteAction){
            _soundMenu=item;
            if(mirror.sound.linkKey){
                NSString *title=[NSString stringWithFormat:MirrorText(@"Link Audio with This %@"),mirror.device.family];
                _linkMenu=[menu addItemWithTitle:title action:@selector(toggleSoundLink:) keyEquivalent:@""];
                _linkMenu.target=self;
                _linkMenu.toolTip=[NSString stringWithFormat:MirrorText(@"When playback starts, mute your %@ if audio is playing on the Mac. Restore device audio when Mac playback is off."),mirror.device.family];
            }
        }
    }
    if(!mirror.input.macros){
        NSURL *support=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        IMMacroStore *store=[[IMMacroStore alloc] initWithRoot:[support URLByAppendingPathComponent:@"IMirror/Macros"]
                                                       device:mirror.device.identifier];
        mirror.input.macros=[[IMMacroController alloc] initWithStore:store];
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *macros=[menu addItemWithTitle:MirrorText(@"Macros") action:nil keyEquivalent:@""];
    macros.image=[NSImage imageWithSystemSymbolName:@"record.circle" accessibilityDescription:nil];
    [mirror.input.macros installIn:main controls:macros];
}

- (void)toggleSoundLink:(NSMenuItem *)sender {
    if(!mirror.sound.linkKey || mirror.sound.busy || !mirror.ready || mirror.closing || self.window.attachedSheet) return;
    mirror.sound.handoff.pending=false;
    mirror.sound.linked=!mirror.sound.linked;
    [NSUserDefaults.standardUserDefaults setBool:mirror.sound.linked forKey:mirror.sound.linkKey];
    [self updateSession];
    [_notice showMessage:[NSString stringWithFormat:mirror.sound.linked?
        MirrorText(@"Audio will sync on the next toggle or connection to your %@"):MirrorText(@"Audio link off for this %@"),mirror.device.family] symbol:@"link"];
}

- (BOOL)canChangeQuality {
    return mirrorKnownTransport(mirror.route.transport) && mirror.ready && !mirror.closing && !mirror.route.pending &&
        !deviceNeedsAttention() && !mirror.sound.busy && !self.window.attachedSheet &&
        !atomic_load(&mirror.display.saving) && !atomic_load(&mirror.failure);
}
- (void)changeQuality:(id)sender {
    if(![self canChangeQuality]) return;
    if(![sender isKindOfClass:NSMenuItem.class] &&
       (!sender || sender!=_smoothHint || mirror.route.transport!=MirrorTransportNetwork)) return;
    int32_t rate=mirrorQuality([sender tag]).mbps;
    if(!rate || rate==mirrorNegotiatedMbps()) return;
    // Only an explicit button/menu action may restart a healthy session.
    mirror.route.requestedMbps=(int32_t)rate;
    mirror.route.pending=YES;
    NSLog(@"Mirror user selected video rate=%d usb=%d",mirror.route.requestedMbps,mirror.route.transport==MirrorTransportWired);
}
- (void)suggestSmooth {
    if(_suggestedSmooth || mirror.route.transport!=MirrorTransportNetwork || ![self canChangeQuality] || !mirrorDesktopProfile() ||
       !_keypad.hidden || mirror.input.pointer.pressed || mirror.input.scroll.active || [self hasMarkedText]) return;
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
    BOOL wireless=mirror.route.transport==MirrorTransportNetwork,hd=mirrorDesktopProfile();
    _qualityMenu.tag=mirrorDefaultRate(!hd);
    _qualityMenu.title=hd?MirrorText(@"Switch to Smooth"):MirrorText(@"Switch to HD");
    BOOL active=!deviceNeedsAttention() && !mirror.closing;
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
        _meter=[[MirrorMeterView alloc] initWithFrame:NSMakeRect(0,0,172,26)];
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
    NSString *rotation=mirror.display.rotationLocked?MirrorText(@"Rotation Locked"):MirrorText(@"Rotate Left");
    _bar.rotate.accessibilityLabel=rotation;
    _bar.rotate.toolTip=mirror.display.rotationLocked?rotationHint():[rotation stringByAppendingFormat:@"  %@",mirrorShortcut(RotateLeft)];
    _bar.rotate.image=[NSImage imageWithSystemSymbolName:mirror.display.rotationLocked?@"lock.rotation":@"rotate.left"
                                  accessibilityDescription:rotation];
    AudioSnapshot snapshot=mirrorAudioSnapshot();
    BOOL available=mirrorAudioAvailable();
    BOOL flowing=available && nowSec()-snapshot.lastDecoded<3;
    _linkMenu.state=mirror.sound.linked?NSControlStateValueOn:NSControlStateValueOff;
    NSString *sound=mirror.sound.busy?MirrorText(@"Switching audio…"):!available?MirrorText(@"Mirror audio unavailable"):mirror.sound.linked?
        [NSString stringWithFormat:mirror.sound.muted?MirrorText(@"Play audio on Mac and mute %@"):MirrorText(@"Stop Mac playback and restore audio on %@"),mirror.device.family]:
        (mirror.sound.muted?MirrorText(@"Turn On Mac Audio"):MirrorText(@"Stop Mac Audio"));
    NSString *audioSymbol=mirror.sound.busy?@"arrow.triangle.2.circlepath":!available?@"speaker.badge.exclamationmark":mirror.sound.muted?@"speaker.slash":@"speaker.wave.2.fill";
    NSString *soundStatus=!available?MirrorText(@"Unavailable"):mirror.sound.muted?MirrorText(@"Mac playback off"):
        !flowing?MirrorText(@"Waiting for audio"):nowSec()-snapshot.lastPlayedSignal>=1?MirrorText(@"Connected, waiting for sound"):
        mirrorOutputReady()?MirrorText(@"Playing"):MirrorText(@"Check Mac output and volume");
    _bar.speaker.image=[NSImage imageWithSystemSymbolName:audioSymbol accessibilityDescription:sound];
    _bar.speaker.accessibilityLabel=sound;
    _soundMenu.state=available && !mirror.sound.muted?NSControlStateValueOn:NSControlStateValueOff;
    if(available && !mirror.sound.muted && mirror.sound.linked)
        soundStatus=[soundStatus stringByAppendingFormat:MirrorText(@" · Playback volume %d%%  ⌘↑ ⌘↓"),mirror.sound.percent];
    if(available && mirror.sound.handoff.pending)
        soundStatus=[soundStatus stringByAppendingFormat:mirror.sound.muted?
            MirrorText(@" · Will restore %@ audio when playback starts"):MirrorText(@" · Will mute %@ when playback starts"),mirror.device.family];
    _bar.speaker.toolTip=[NSString stringWithFormat:@"%@  %@ · %@",sound,mirrorShortcut(MuteAction),soundStatus];
    _bar.speaker.enabled=canChangeSound();
    NSString *lock=[NSString stringWithFormat:(mirror.device.screenOff?MirrorText(@"Wake %@"):mirror.device.passcodeRequired?MirrorText(@"Turn Off %@ Screen"):MirrorText(@"Lock %@")),mirror.device.family];
    _lockMenu.title=lock;
    _bar.route.stringValue=mirror.device.screenOff?MirrorText(@"Asleep"):mirror.device.passcodeRequired?MirrorText(@"Locked"):mirrorTransportLabel(mirror.route.transport);
    _bar.toolTip=[NSString stringWithFormat:MirrorText(@"%@ · %@    Drag to move window"),mirror.device.name,mirrorTransportLabel(mirror.route.transport)];
    _bar.rotate.enabled=_bar.home.enabled=_bar.switcher.enabled=!deviceNeedsAttention() && !controlPaused() && !mirror.display.control.misses;
    self.window.subtitle=mirror.device.screenOff?MirrorText(@"Screen off"):mirror.device.passcodeRequired?MirrorText(@"Unlock on the device"):mirrorTransportLabel(mirror.route.transport);
    if(deviceNeedsAttention()){
        _keypad.hidden=YES;
        _sleepSymbol.image=[NSImage imageWithSystemSymbolName:mirror.device.screenOff?@"moon.zzz":@"lock.fill" accessibilityDescription:nil];
        _sleepTitle.stringValue=[NSString stringWithFormat:mirror.device.screenOff?MirrorText(@"%@ screen is off"):MirrorText(@"%@ is locked"),mirror.device.family];
        _sleepNote.stringValue=mirror.device.screenOff?MirrorText(@"Press ⌘L to wake the screen"):MirrorText(@"Unlock the device to resume");
    }
    _sleepStack.hidden=!deviceNeedsAttention();
    mirror.display.contentClip.hidden=deviceNeedsAttention();
}
