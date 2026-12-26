// Adapted from ipb 0.6.0. See LICENSE-ipb.
- (void)toggleKeypad:(id)sender {

    mirrorReleaseMouse(_input,mirrorInputNow(_input)); mirrorReleaseScroll(_input,mirrorInputNow(_input));
    _keypad.hidden=!_keypad.hidden;

    [self.window makeFirstResponder:self];
}
- (void)sendKeypadUsage:(uint32_t)usage {
    if(_host.status.paused || _host.status.attention || !_host.status.ready || _host.status.closing || _host.status.failed) return;

    double t=mirrorInputNow(_input); mirrorReleaseMouse(_input,t); mirrorReleaseScroll(_input,t);
    mirrorReleaseKeyboard(_input,NO); _input->keyboardTouched=YES;
    mirrorSubmitEvent(_input,(Event){.kind=KeyKeyboard,.generation=atomic_load(&_input->generation),
        .submit=t,.keyboardUsage=usage,.keyboardEpoch=atomic_load(&_input->keyboardEpoch)},nil);
}
- (void)keypadPress:(NSButton*)button {
    [self sendKeypadUsage:(uint32_t)button.tag];
    [self.window makeFirstResponder:self];
}
- (BOOL)canSendKeyboard {
    if(!_host.status.ready || _host.status.closing || _display->updating || _host.status.paused || _host.status.attention || _host.status.failed) return NO;

    return YES;
}
- (void)updateModifiers:(NSEventModifierFlags)flags {
    for(uint32_t u=0xe0;u<=0xe7;u++) ipbKeyboardSet(&_input->held,u,false);
    if(flags&NSEventModifierFlagControl) ipbKeyboardSet(&_input->held,0xe0,true);
    if(flags&NSEventModifierFlagShift) ipbKeyboardSet(&_input->held,0xe1,true);
    if(flags&NSEventModifierFlagOption) ipbKeyboardSet(&_input->held,0xe2,true);
    if(flags&NSEventModifierFlagCommand) ipbKeyboardSet(&_input->held,0xe3,true);
}
- (void)queueHeldKeys:(uint32_t)repeatUsage {
    double t=mirrorInputNow(_input); mirrorReleaseMouse(_input,t); mirrorReleaseScroll(_input,t); _input->keyboardTouched=YES;
    mirrorSubmitEvent(_input,(Event){.kind=KeyboardState,.generation=atomic_load(&_input->generation),
        .keyboardEpoch=atomic_load(&_input->keyboardEpoch),.keyboardState=_input->held,
        .keyboardUsage=repeatUsage,.submit=t},nil);
}
- (void)forwardKey:(NSEvent*)event {
    if(![self canSendKeyboard]) return;
    uint32_t usage=ipbKeyboardUsage(event.keyCode);
    if(!usage){ NSBeep(); return; }
    BOOL repeat=event.isARepeat && ipbKeyboardHas(_input->held,usage);
    [self updateModifiers:event.modifierFlags]; ipbKeyboardSet(&_input->held,usage,true);
    [self queueHeldKeys:repeat?usage:0];
}
- (BOOL)handleVolumeArrow:(NSEvent*)event {
    if(event.keyCode!=125 && event.keyCode!=126) return NO;
    BOOL up=event.keyCode==126;
    NSEventModifierFlags flags=event.modifierFlags &
        (NSEventModifierFlagCommand|NSEventModifierFlagShift|NSEventModifierFlagControl|NSEventModifierFlagOption);
    // A repeat must never become a new iPad press if the audio goes quiet,
    // the modifier is released or playback is switched mid-press.
    BOOL held=event.isARepeat && _localVolumeKeys[up];
    BOOL local=(_host.sound.linked || _host.status.direct) && !_host.sound.muted;
    BOOL volume=flags==NSEventModifierFlagCommand;
    _localVolumeKeys[up]=held || (local && (volume || (!flags && (_host.sound.busy || _host.recentSound))));
    if(!_localVolumeKeys[up]) return NO;
    if(local && !self.window.attachedSheet && [self canSendKeyboard]) [_host adjustVolumeUp:up];
    return YES;
}
- (void)keyDown:(NSEvent*)event {
    if([_input->macros handleKey:event]) return;
    if(![self canSendKeyboard]) return;
    if([self handleVolumeArrow:event]) return;
    if(![self hasMarkedText] && !_notice.hidden) [_notice dismiss];
    // iPadOS handles composition, candidate selection and keyboard layout.
    // Never run printable iPad keystrokes through the Mac IME or clipboard.
    if(_host.capabilities.deviceKeyboard){ [self forwardKey:event]; return; }
    if(event.keyCode==49 && (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption))==NSEventModifierFlagControl){
        if(!event.isARepeat) [self nextInputSource:nil]; return;
    }
    if(event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl)) { [self forwardKey:event]; return; }
    _keyEvent=event;
    if(![self.inputContext handleEvent:event]) [self forwardKey:event];
    _keyEvent=nil;
}
- (void)keyUp:(NSEvent*)event {
    if(event.keyCode==125 || event.keyCode==126) _localVolumeKeys[event.keyCode==126]=NO;
    uint32_t usage=ipbKeyboardUsage(event.keyCode);
    if(![self canSendKeyboard] || !ipbKeyboardHas(_input->held,usage)) return;
    [self updateModifiers:event.modifierFlags]; ipbKeyboardSet(&_input->held,usage,false);
    [self queueHeldKeys:0];
}
- (void)flagsChanged:(NSEvent*)event {
    if([_input->macros handleFlags:event] || _input->macros.playing) return;
    if(![self canSendKeyboard] || [self hasMarkedText]) return;
    if(event.keyCode==57){
        BOOL caps=(event.modifierFlags&NSEventModifierFlagCapsLock)!=0;
        if(caps!=_capsLock){ _capsLock=caps; [self sendKeypadUsage:0x39]; }
        return;
    }
    IPBKeyboardState previous=_input->held;
    [self updateModifiers:event.modifierFlags];
    if(memcmp(&previous,&_input->held,sizeof previous)) [self queueHeldKeys:0];
}
- (void)queueClipboard:(Kind)kind text:(NSString*)text {
    if(![self canSendKeyboard]) return;
    if(_display->control.misses){ [_notice showMessage:MirrorText(@"Restoring device control…") symbol:@"arrow.triangle.2.circlepath"]; return; }
    NSData *payload=kind==PasteText?[text dataUsingEncoding:NSUTF8StringEncoding]:nil;
    if(kind==PasteText && text && !payload.length){ NSBeep(); return; }
    if(payload.length>MirrorDevicePayloadLimit){ NSBeep(); return; }
    [self cancelComposition];
    mirrorReleaseMouse(_input,mirrorInputNow(_input)); mirrorReleaseScroll(_input,mirrorInputNow(_input)); mirrorReleaseKeyboard(_input,NO);
    _input->keyboardTouched=YES;
    mirrorSubmitEvent(_input,(Event){.kind=kind,.generation=atomic_load(&_input->generation),
        .keyboardEpoch=atomic_load(&_input->keyboardEpoch),.hostClipboardCount=NSPasteboard.generalPasteboard.changeCount,
        .pasteFromHost=kind==PasteText && !text,.submit=mirrorInputNow(_input)},payload);
}
- (void)paste:(id)sender { [self queueClipboard:PasteText text:nil]; }
- (void)copy:(id)sender { [self queueClipboard:CopyText text:nil]; }
- (void)cut:(id)sender { [self queueClipboard:CutText text:nil]; }
- (void)selectAll:(id)sender {
    NSEvent *event=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:self.window.windowNumber context:nil
        characters:@"a" charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:0];
    [self forwardKey:event];
    event=[NSEvent keyEventWithType:NSEventTypeKeyUp location:NSZeroPoint modifierFlags:0 timestamp:0
        windowNumber:self.window.windowNumber context:nil characters:@"a" charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:0];
    [self keyUp:event];
}
- (void)selectInputSource:(NSMenuItem*)item {
    [self cancelComposition]; mirrorReleaseKeyboard(_input,YES);
    self.inputContext.selectedKeyboardInputSource=item.representedObject;
    [self.window makeFirstResponder:self];
    NSString *selected=self.inputContext.selectedKeyboardInputSource;
    [_notice showMessage:selected?[NSString stringWithFormat:MirrorText(@"Input source  %@"),[NSTextInputContext localizedNameForInputSource:selected] ?: selected]:MirrorText(@"Input source unavailable") symbol:@"keyboard"];
}
- (void)nextInputSource:(id)sender {
    if(_host.capabilities.deviceKeyboard){
        if(![self canSendKeyboard] || self.window.attachedSheet) return;
        double t=mirrorInputNow(_input);
        mirrorReleaseMouse(_input,t); mirrorReleaseScroll(_input,t); mirrorReleaseKeyboard(_input,NO);
        _input->keyboardTouched=YES;
        mirrorSubmitEvent(_input,(Event){.kind=NextDeviceInputSource,.generation=atomic_load(&_input->generation),
            .keyboardEpoch=atomic_load(&_input->keyboardEpoch),.submit=t},nil);
        return;
    }
    NSArray *sources=self.inputContext.keyboardInputSources;
    NSUInteger index=[sources indexOfObject:self.inputContext.selectedKeyboardInputSource];
    if(!sources.count) return;
    NSMenuItem *item=[NSMenuItem new];
    item.representedObject=sources[index==NSNotFound?0:(index+1)%sources.count];
    [self selectInputSource:item];
}
- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
    if(item.action==@selector(forgetAirPlay:))
        return _host.status.ready && !_host.status.closing && !_host.status.pending && !self.window.attachedSheet &&
            _host.hasPairing;
    if(item.action==@selector(selectWirelessMode:)){
        BOOL selected=_host.status.transport==MirrorTransportNetwork ? _host.status.direct :
            _host.directPreferred;
        [(NSMenuItem *)item setState:selected==(item.tag==1)?NSControlStateValueOn:NSControlStateValueOff];
        return _host.status.ready && !_host.status.closing && !_host.status.pending && !_host.sound.busy && !self.window.attachedSheet;
    }
    if(item.action==@selector(toggleBuffering:)) return [self canToggleBuffering];
    if(item.action==@selector(changeQuality:)) return [self canChangeQuality];
    if(item.action==@selector(toggleSoundLink:)) return _host.sound.canLink && !_host.sound.busy && _host.status.ready && !_host.status.closing && !self.window.attachedSheet;
    if(item.action==@selector(performControl:)){
        if(self.window.attachedSheet) return NO;
        if(item.tag==LockAction || item.tag==ChooseDevice || item.tag==NewMirrorWindow || item.tag==ToggleMeter) return _host.status.ready && !_host.status.closing;
        if(item.tag==MuteAction) return _host.canChangeSound;
    }
    if(item.action==@selector(selectInputSource:)){
        NSMenuItem *menuItem=(NSMenuItem*)item;
        menuItem.state=[menuItem.representedObject isEqual:self.inputContext.selectedKeyboardInputSource]?NSControlStateValueOn:NSControlStateValueOff;
    }
    return [self canSendKeyboard];
}
- (void)insertText:(id)value replacementRange:(NSRange)range {
    if(_host.capabilities.deviceKeyboard) return;
    NSString *text=[value isKindOfClass:NSAttributedString.class]?[value string]:value;
    if(![text isKindOfClass:NSString.class] || !text.length) return;
    BOOL composed=[self hasMarkedText];
    [self unmarkText];
    if(!composed && _keyEvent && text.length==1 && [text characterAtIndex:0]<128){ [self forwardKey:_keyEvent]; }
    else [self queueClipboard:PasteText text:text];
}
- (void)doCommandBySelector:(SEL)selector {
    if(_keyEvent && ![self hasMarkedText]) [self forwardKey:_keyEvent];
}
- (void)setMarkedText:(id)value selectedRange:(NSRange)selection replacementRange:(NSRange)range {
    if(_host.capabilities.deviceKeyboard) return;
    NSAttributedString *text=[value isKindOfClass:NSAttributedString.class]?value:
        [[NSAttributedString alloc] initWithString:[value isKindOfClass:NSString.class]?value:@""];
    if(text.length>65536){ [self cancelComposition]; NSBeep(); return; }
    mirrorReleaseKeyboard(_input,NO);
    [_markedText setAttributedString:text];
    _markedSelection=NSMakeRange(MIN(selection.location,text.length),MIN(selection.length,text.length-MIN(selection.location,text.length)));
    [_notice showComposition:text.string];
}
- (void)unmarkText { [_markedText setAttributedString:[[NSAttributedString alloc] initWithString:@""]]; _markedSelection=NSMakeRange(0,0); [_notice dismiss]; }
- (void)cancelComposition { [self unmarkText]; [self.inputContext discardMarkedText]; }
- (BOOL)hasMarkedText { return _markedText.length>0; }
- (NSRange)markedRange { return [self hasMarkedText]?NSMakeRange(0,_markedText.length):NSMakeRange(NSNotFound,0); }
- (NSRange)selectedRange { return _markedSelection; }
- (NSArray*)validAttributesForMarkedText { return @[NSUnderlineStyleAttributeName,NSForegroundColorAttributeName]; }
- (NSAttributedString*)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual {
    if(range.location>_markedText.length) return nil;
    range.length=MIN(range.length,_markedText.length-range.location);
    if(actual) *actual=range; return [_markedText attributedSubstringFromRange:range];
}
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual {
    if(actual) *actual=NSMakeRange(MIN(range.location,_markedText.length),0);
    return [self.window convertRectToScreen:[self convertRect:_notice.candidateAnchor toView:nil]];
}
- (NSUInteger)characterIndexForPoint:(NSPoint)point { return NSNotFound; }
- (NSTextInputContext*)inputContext {
    if(_host.capabilities.deviceKeyboard) return nil;
    if(!_textContext) _textContext=[[NSTextInputContext alloc] initWithClient:self];
    return _textContext;
}
- (void)setTextContextActive:(BOOL)active {
    if(active==_textContextActive) return;
    _textContextActive=active;
    if(active) [self.inputContext activate]; else [self.inputContext deactivate];
}
- (BOOL)becomeFirstResponder {
    BOOL accepted=[super becomeFirstResponder];
    if(accepted && self.window.isKeyWindow) [self setTextContextActive:YES];
    return accepted;
}
- (BOOL)resignFirstResponder { [self cancelComposition]; [self setTextContextActive:NO]; mirrorReleaseKeyboard(_input,YES); return [super resignFirstResponder]; }
