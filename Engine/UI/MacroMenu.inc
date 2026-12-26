// Shared by the menu bar and the floating bar's copy of Controls.
static NSString *macroRepeatName(NSInteger count){
    if(!count) return MirrorText(@"Loop until stopped");
    if(count==1) return MirrorText(@"Play once");
    return [NSString stringWithFormat:MirrorText(@"Play %ld times"),(long)count];
}
- (NSMenuItem *)addTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action macro:(IMActionMacro *)m {
    NSMenuItem *item=[menu addItemWithTitle:title action:action keyEquivalent:@""];
    item.target=self; item.representedObject=m;
    return item;
}
- (void)installIn:(NSMenu *)main controls:(NSMenuItem *)alias {
    NSMenuItem *item=[main addItemWithTitle:MirrorText(@"Macros") action:nil keyEquivalent:@""];
    if(_menu.supermenu) _menu=[_menu copy];
    item.submenu=_menu;
    _controlsAlias=alias;
    alias.submenu=[_menu copy];
}
- (void)rebuildMenu {
    [self populateMenu];
    if(_controlsAlias) _controlsAlias.submenu=[_menu copy];
}
- (void)addShortcutBadgeToggle {
    NSMenuItem *item=[self addTo:_menu title:MirrorText(@"Show playback indicator for shortcuts")
                          action:@selector(toggleShortcutBadge:) macro:nil];
    item.state=_showShortcutBadge?NSControlStateValueOn:NSControlStateValueOff;
}
- (void)toggleShortcutBadge:(id)sender {
    _showShortcutBadge=!_showShortcutBadge;
    if(_shortcutBadgeKey) [NSUserDefaults.standardUserDefaults setBool:_showShortcutBadge forKey:_shortcutBadgeKey];
    if(_playingFromShortcut) [self updateBadge];
    [self rebuildMenu];
}
- (void)populateMenu {
    [_menu removeAllItems];
    if(_playing){
        [self addTo:_menu title:MirrorText(@"Stop playback (Esc)") action:@selector(stop:) macro:nil];
        if(_playingFromShortcut) [self addShortcutBadgeToggle];
        return;
    }
    if(_draft){
        [self addTo:_menu title:MirrorText(@"Save recording…") action:@selector(saveDraft:) macro:nil];
        [self addTo:_menu title:MirrorText(@"Discard recording") action:@selector(discard:) macro:nil];
    }else{
        NSMenuItem *record=[self addTo:_menu title:_recording?MirrorText(@"Stop and save…"):MirrorText(@"Record actions")
            action:@selector(toggleRecording:) macro:nil];
        if(_recording || ![self usedShortcut:IMShortcut(15,MirrorShiftCmd) except:nil]){
            record.keyEquivalent=@"r";
            record.keyEquivalentModifierMask=MirrorShiftCmd;
        }
        if(_recording){
            [self addTo:_menu title:MirrorText(@"Discard recording") action:@selector(discard:) macro:nil];
            return;
        }
        [self addTo:_menu title:MirrorText(@"Record actions and keys…") action:@selector(recordKeys:) macro:nil];
    }
    [_menu addItem:NSMenuItem.separatorItem];
    [self addShortcutBadgeToggle];
    if(_library.count) [_menu addItem:NSMenuItem.separatorItem];
    for(IMActionMacro *m in _library){
        NSString *label=m.shortcut?[NSString stringWithFormat:@"%@    %@",m.name,IMShortcutName(m.shortcut)]:m.name;
        NSMenuItem *root=[_menu addItemWithTitle:label action:nil keyEquivalent:@""];
        root.image=[NSImage imageWithSystemSymbolName:m.containsKeys?@"keyboard":@"hand.tap" accessibilityDescription:nil];
        NSMenu *sub=[[NSMenu alloc] initWithTitle:label]; root.submenu=sub;
        [self addTo:sub title:macroRepeatName(m.repetitions) action:@selector(playConfigured:) macro:m];
        if(m.repetitions!=1) [self addTo:sub title:macroRepeatName(1) action:@selector(playOnce:) macro:m];
        if(m.repetitions) [self addTo:sub title:macroRepeatName(0) action:@selector(playLoop:) macro:m];
        [sub addItem:NSMenuItem.separatorItem];
        [self addTo:sub title:MirrorText(@"Edit actions…") action:@selector(editActions:) macro:m];
        [self addTo:sub title:MirrorText(@"Edit macro…") action:@selector(editMacro:) macro:m];
        [self addTo:sub title:MirrorText(@"Delete macro…") action:@selector(deleteMacro:) macro:m];
    }
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if(mirror.window.attachedSheet || mirror.closing) return NO;
    if(item.action==@selector(stop:) || item.action==@selector(discard:) || item.action==@selector(toggleShortcutBadge:)) return YES;
    if(item.action==@selector(editActions:) || item.action==@selector(saveDraft:) || item.action==@selector(editMacro:) || item.action==@selector(deleteMacro:)) return YES;
    return self.available;
}
- (BOOL)trigger:(NSInteger)shortcut repeat:(BOOL)repeat {
    if(!shortcut || _recording || (!_playing && !self.available)) return NO;
    for(IMActionMacro *m in _library) if(m.shortcut==shortcut){
        if(!repeat){
            if(_playing) [self stopPlayback];
            else [self play:m times:m.repetitions fromShortcut:YES];
        }
        return YES;
    }
    return NO;
}
- (void)cancelModifierTap {
    if(_modifiers.candidate) _modifiers=(IMModifierTracker){.chord=YES};
}
- (BOOL)handleFlags:(NSEvent *)event {
    if(_recording || !_library.count || mirror.window.attachedSheet || !mirror.window.isKeyWindow) return NO;
    // A modifier pressed while typing or dragging is part of that action.
    if(event.keyCode!=57 && (mirror.input.pointer.pressed || mirror.input.scroll.active ||
       !ipbKeyboardEmpty(mirror.input.held))) _modifiers=(IMModifierTracker){.chord=YES};
    NSInteger released=IMTrackModifier(&_modifiers,event);
    if([self trigger:released repeat:NO]) return YES;
    // Defer a potential shortcut prefix. An ordinary keyDown still sends
    // the complete modifier state together with the device key.
    if(!ipbKeyboardEmpty(mirror.input.held)) return NO;
    NSEventModifierFlags held=event.modifierFlags & IMShortcutFlags;
    for(IMActionMacro *m in _library){
        if(!m.shortcut) continue;
        NSEventModifierFlags chord=IMShortcutModifiers(m.shortcut) | IMModifierForKey((unsigned short)(m.shortcut-1));
        if(held && (held&chord)==held) return YES;
    }
    return NO;
}
- (BOOL)handleKey:(NSEvent *)event {
    if(mirror.window.attachedSheet || !mirror.window.isKeyWindow || event.type!=NSEventTypeKeyDown) return NO;
    [self cancelModifierTap];
    if(event.isARepeat && [_triggerKeys containsIndex:event.keyCode]) return YES;
    [_triggerKeys removeIndex:event.keyCode];
    if(event.keyCode==53 && (_playing || _recording)){
        if(!event.isARepeat) [self stop:nil];
        [_triggerKeys addIndex:event.keyCode];
        return YES;
    }
    NSInteger shortcut=IMShortcut(event.keyCode,event.modifierFlags);
    if([self trigger:shortcut repeat:event.isARepeat]){
        [_triggerKeys addIndex:event.keyCode];
        return YES;
    }
    if((event.modifierFlags & IMShortcutFlags)==MirrorShiftCmd &&
       [event.charactersIgnoringModifiers.lowercaseString isEqual:@"r"]){
        if(!event.isARepeat){
            if(_playing) [self stop:nil];
            else if(_draft) [self saveDraft:nil];
            else [self toggleRecording:nil];
        }
        return YES;
    }
    return NO;
}
- (void)playConfigured:(NSMenuItem *)sender {
    IMActionMacro *m=sender.representedObject;
    [self play:m times:m.repetitions];
}
- (void)playOnce:(NSMenuItem *)sender { [self play:sender.representedObject times:1]; }
- (void)playLoop:(NSMenuItem *)sender { [self play:sender.representedObject times:0]; }
- (void)toggleRecording:(id)sender {
    if(_recording) [self stop:nil];
    else [self startRecording:NO];
}
- (void)present:(NSAlert *)alert completion:(void (^)(NSModalResponse))completion {
    [alert beginSheetModalForWindow:mirror.window completionHandler:completion];
}
- (void)recordKeys:(id)sender {
    NSAlert *alert=[NSAlert new];
    alert.messageText=MirrorText(@"Record actions and keys?");
    alert.informativeText=MirrorText(@"Keys sent to this device will be saved locally and can reveal passwords. Avoid sensitive input. Clipboard contents are excluded.");
    [alert addButtonWithTitle:MirrorText(@"Start recording")];
    [alert addButtonWithTitle:MirrorText(@"Cancel")];
    [self present:alert completion:^(NSModalResponse response){
        if(response==NSAlertFirstButtonReturn) dispatch_async(dispatch_get_main_queue(),^{
            [self startRecording:YES];
        });
    }];
}
- (void)stop:(id)sender {
    if(_playing){ [self stopPlayback]; return; }
    if(!_recording) return;
    [self endRecording];
    if(_draft) [self saveDraft:nil];
    else mirrorNotice(@"record.circle",MirrorText(@"No actions recorded"));
}
- (void)discard:(id)sender {
    if(_recording) [self endRecording];
    _draft=nil;
    [self rebuildMenu];
}
- (void)saveDraft:(id)sender {
    if(_draft) [self edit:_draft];
}
- (void)editActions:(NSMenuItem *)sender {
    if(mirror.window.attachedSheet || _playing || _recording || mirror.closing) return;
    IMActionMacro *original=sender.representedObject;
    if(![_library containsObject:original]) return;
    IMMacroStepEditor *editor=[[IMMacroStepEditor alloc] initWithMacro:original];
    [editor presentIn:mirror.window save:^BOOL(IMActionMacro *edited){
        if(![self->_store save:edited]) return NO;
        [self replace:original with:edited];
        return YES;
    }];
}
- (void)editMacro:(NSMenuItem *)sender { [self edit:sender.representedObject]; }
- (void)deleteMacro:(NSMenuItem *)sender {
    IMActionMacro *m=sender.representedObject;
    NSAlert *alert=[NSAlert new];
    alert.messageText=[NSString stringWithFormat:MirrorText(@"Delete “%@”?"),m.name];
    [alert addButtonWithTitle:MirrorText(@"Delete macro")].hasDestructiveAction=YES;
    [alert addButtonWithTitle:MirrorText(@"Cancel")];
    [self present:alert completion:^(NSModalResponse response){
        if(response!=NSAlertFirstButtonReturn) return;
        if(![self->_store remove:m]){
            mirrorNotice(@"exclamationmark.triangle",MirrorText(@"Could not delete macro"));
            return;
        }
        [self replace:m with:nil];
    }];
}
- (void)replace:(IMActionMacro *)old with:(IMActionMacro *)replacement {
    NSMutableArray *items=[_library mutableCopy];
    [items removeObjectIdenticalTo:old];
    if(replacement) [items insertObject:replacement atIndex:0];
    _library=[items copy];
    if(old==_draft) _draft=nil;
    [self rebuildMenu];
}
- (BOOL)usedShortcut:(NSInteger)shortcut except:(IMActionMacro *)current {
    for(IMActionMacro *m in _library) if(m!=current && shortcut && m.shortcut==shortcut) return YES;
    return NO;
}
- (void)edit:(IMActionMacro *)original {
    if(mirror.window.attachedSheet || _playing || _recording) return;
    NSAlert *sheet=[NSAlert new];
    sheet.messageText=original==_draft?MirrorText(@"Save recording"):MirrorText(@"Edit macro");
    sheet.informativeText=[NSString stringWithFormat:MirrorText(@"%.1f s · %@\nOpen the same screen on this device before playing. Esc stops playback."),
        original.duration,original.containsKeys?MirrorText(@"Includes keys"):MirrorText(@"Gestures only")];
    NSTextField *name=[NSTextField textFieldWithString:original.name ?:
        [NSString stringWithFormat:MirrorText(@"Macro %ld"),(long)_library.count+1]];
    [name.widthAnchor constraintEqualToConstant:204].active=YES;
    name.cell.usesSingleLineMode=YES; name.cell.scrollable=YES;
    IMMacroShortcutField *key=[[IMMacroShortcutField alloc] initWithShortcut:original.shortcut];
    key.isTaken=^BOOL(NSInteger shortcut){ return [self usedShortcut:shortcut except:original]; };
    NSPopUpButton *repeat=[NSPopUpButton new],*delay=[NSPopUpButton new];
    NSArray *counts=@[@1,@2,@3,@5,@10,@20,@50,@100,@0];
    for(NSNumber *n in counts){
        [repeat addItemWithTitle:macroRepeatName(n.integerValue)];
        repeat.lastItem.representedObject=n;
    }
    [repeat selectItemWithTitle:macroRepeatName(original.repetitions)];
    NSArray *gaps=@[@.1,@.25,@.5,@1,@2,@3,@5,@10,@15,@30,@60];
    for(NSNumber *seconds in gaps){
        [delay addItemWithTitle:[NSString stringWithFormat:MirrorText(@"%@ s"),seconds]];
        delay.lastItem.representedObject=seconds;
        if(seconds.doubleValue==original.interval) [delay selectItem:delay.lastItem];
    }
    NSGridView *grid=[NSGridView gridViewWithViews:@[
        @[[NSTextField labelWithString:MirrorText(@"Name")],name],
        @[[NSTextField labelWithString:MirrorText(@"Shortcut")],key],
        @[[NSTextField labelWithString:MirrorText(@"Playback")],repeat],
        @[[NSTextField labelWithString:MirrorText(@"Loop delay")],delay]]];
    grid.rowSpacing=8; grid.columnSpacing=12; grid.rowAlignment=NSGridRowAlignmentFirstBaseline;
    [grid columnAtIndex:0].xPlacement=NSGridCellPlacementTrailing;
    [grid setFrameSize:grid.fittingSize];
    sheet.accessoryView=grid;
    key.saveButton=[sheet addButtonWithTitle:MirrorText(@"Save")];
    [sheet addButtonWithTitle:MirrorText(@"Cancel")];
    sheet.window.initialFirstResponder=name;
    [self present:sheet completion:^(NSModalResponse response){
        [key finishCapture];
        if(response!=NSAlertFirstButtonReturn) return;
        IMActionMacro *m=original.editableCopy;
        NSString *text=[name.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        m.name=text.length?text:(original.name ?: [NSString stringWithFormat:MirrorText(@"Macro %ld"),(long)self->_library.count+1]);
        if(m.name.length>60) m.name=[m.name substringToIndex:[m.name rangeOfComposedCharacterSequenceAtIndex:60].location];
        m.shortcut=key.shortcut;
        m.repetitions=[repeat.selectedItem.representedObject integerValue];
        m.interval=[delay.selectedItem.representedObject doubleValue];
        if(![self->_store save:m]){
            mirrorNotice(@"exclamationmark.triangle",MirrorText(@"Could not save macro"));
            return;
        }
        [self replace:original with:m];
        mirrorNotice(@"checkmark.circle",MirrorText(@"Macro saved"));
    }];
}
