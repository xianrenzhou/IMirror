// Shared by the menu bar and the floating bar's copy of Controls.
static NSString *macroRepeatName(NSInteger count){
    if(!count) return MirrorText(@"Loop until stopped");
    if(count==1) return MirrorText(@"Play once");
    return [NSString stringWithFormat:MirrorText(@"Play %ld times"),(long)count];
}
- (NSMenuItem *)addTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action macro:(id)m {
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
#include "MacroGroups.inc"
- (void)populateMenu {
    [_menu removeAllItems];
    [self addTo:_menu title:MirrorText(@"Enable macros") action:@selector(toggleMaster:) macro:nil].state=_store.enabled;
    [_menu addItem:NSMenuItem.separatorItem];
    if(self.playing){
        [self addTo:_menu title:MirrorText(@"Stop playback (Esc)") action:@selector(stop:) macro:nil];
        if(_playingFromShortcut) [self addShortcutBadgeToggle];
        [self addTo:_menu title:MirrorText(@"Enable this macro") action:@selector(toggleMember:) macro:self.playing].state=self.playing.enabled;
        IMMacroGroup *group=[_store groupForID:self.playing.groupID];
        if(group) [self addTo:_menu title:MirrorText(@"Enable this group") action:@selector(toggleGroup:) macro:group].state=group.enabled;
        return;
    }
    if(_draft){
        [self addTo:_menu title:MirrorText(@"Save recording…") action:@selector(saveDraft:) macro:nil];
        [self addTo:_menu title:MirrorText(@"Discard recording") action:@selector(discard:) macro:nil];
    }else{
        NSMenuItem *record=[self addTo:_menu title:self.recording?MirrorText(@"Stop and save…"):MirrorText(@"Record actions")
            action:@selector(toggleRecording:) macro:nil];
        if(self.recording || (_store.enabled && ![self usedShortcut:IMShortcut(15,MirrorShiftCmd) except:nil])){
            record.keyEquivalent=@"r";
            record.keyEquivalentModifierMask=MirrorShiftCmd;
        }
        if(self.recording){
            [self addTo:_menu title:MirrorText(@"Discard recording") action:@selector(discard:) macro:nil];
            return;
        }
        [self addTo:_menu title:MirrorText(@"Record actions and keys…") action:@selector(recordKeys:) macro:nil];
    }
    [self addTo:_menu title:MirrorText(@"New virtual macro…") action:@selector(newVirtual:) macro:nil];
    [self addTo:_menu title:MirrorText(@"New macro group…") action:@selector(editGroup:) macro:nil];
    [_menu addItem:NSMenuItem.separatorItem];
    [self addShortcutBadgeToggle];
    [self addLibrary];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if(_host.window.attachedSheet || _host.closing) return NO;
    SEL action=item.action;
    if(action==@selector(playConfigured:) || action==@selector(playOnce:) || action==@selector(playLoop:))
        return self.available && !self.recording && !self.playing && [_store canPlay:item.representedObject];
    if(action==@selector(toggleRecording:) || action==@selector(recordKeys:)) return _store.enabled && self.available;
    if(action==@selector(newVirtual:)) return _host.hasScreen;
    return YES;
}
- (BOOL)trigger:(NSInteger)shortcut repeat:(BOOL)repeat {
    if(!_store.enabled || !shortcut || self.recording || (!self.playing && !self.available)) return NO;
    for(IMActionMacro *m in _library) if(m.shortcut==shortcut && [_store canPlay:m]){
        if(!repeat){
            if(self.playing) [self stopPlayback];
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
    if(!_store.enabled || self.recording || !_library.count || _host.window.attachedSheet || !_host.window.isKeyWindow) return NO;
    // A modifier pressed while typing or dragging is part of that action.
    if(event.keyCode!=57 && (_host.pointerActive || _host.keysHeld)) _modifiers=(IMModifierTracker){.chord=YES};
    NSInteger released=IMTrackModifier(&_modifiers,event);
    if([self trigger:released repeat:NO]) return YES;
    // Defer a potential shortcut prefix. An ordinary keyDown still sends
    // the complete modifier state together with the device key.
    if(_host.keysHeld) return NO;
    NSEventModifierFlags held=event.modifierFlags & IMShortcutFlags;
    for(IMActionMacro *m in _library){
        if(!m.shortcut || ![_store canPlay:m]) continue;
        NSEventModifierFlags chord=IMShortcutModifiers(m.shortcut) | IMModifierForKey((unsigned short)(m.shortcut-1));
        if(held && (held&chord)==held) return YES;
    }
    return NO;
}
- (BOOL)handleKey:(NSEvent *)event {
    if(_host.window.attachedSheet || !_host.window.isKeyWindow || event.type!=NSEventTypeKeyDown) return NO;
    [self cancelModifierTap];
    if(event.isARepeat && [_triggerKeys containsIndex:event.keyCode]) return YES;
    [_triggerKeys removeIndex:event.keyCode];
    if(event.keyCode==53 && (self.playing || self.recording)){
        if(!event.isARepeat) [self stop:nil];
        [_triggerKeys addIndex:event.keyCode];
        return YES;
    }
    if(!_store.enabled) return NO;
    NSInteger shortcut=IMShortcut(event.keyCode,event.modifierFlags);
    if([self trigger:shortcut repeat:event.isARepeat]){
        [_triggerKeys addIndex:event.keyCode];
        return YES;
    }
    if((event.modifierFlags & IMShortcutFlags)==MirrorShiftCmd &&
       [event.charactersIgnoringModifiers.lowercaseString isEqual:@"r"]){
        if(!event.isARepeat){
            if(self.playing) [self stop:nil];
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
    if(self.recording) [self stop:nil];
    else [self startRecording:NO];
}
- (void)present:(NSAlert *)alert completion:(void (^)(NSModalResponse))completion {
    [alert beginSheetModalForWindow:_host.window completionHandler:completion];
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
    if(self.playing){ [self stopPlayback]; return; }
    if(!self.recording) return;
    [self endRecording];
    if(_draft) [self saveDraft:nil];
    else [self->_host showSymbol:@"record.circle" message:MirrorText(@"No actions recorded")];
}
- (void)discard:(id)sender {
    if(self.recording) [self endRecording];
    _draft=nil;
    [self rebuildMenu];
}
- (void)saveDraft:(id)sender {
    if(_draft) [self edit:_draft];
}
- (void)editActions:(NSMenuItem *)sender {
    if(_host.window.attachedSheet || self.playing || self.recording || _host.closing) return;
    IMActionMacro *original=sender.representedObject;
    if(![_library containsObject:original]) return;
    [self showEditor:original];
}
- (void)newVirtual:(NSMenuItem *)sender {
    if(_host.window.attachedSheet || self.playing || self.recording || _host.closing) return;
    IMMacroGroup *group=sender.representedObject;
    IMActionMacro *m=[[IMActionMacro alloc] initWithQuarter:_host.inputQuarter includeKeys:YES];
    m.groupID=group.identifier;
    m.name=[NSString stringWithFormat:MirrorText(@"Macro %ld"),(long)_library.count+1];
    [self showEditor:m];
}
- (void)showEditor:(IMActionMacro *)original {
    IMMacroStepEditor *editor=[[IMMacroStepEditor alloc] initWithMacro:original source:_host];
    [editor presentIn:_host.window save:^BOOL(IMActionMacro *edited){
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
            [self->_host showSymbol:@"exclamationmark.triangle" message:MirrorText(@"Could not delete macro")];
            return;
        }
        [self replace:m with:nil];
    }];
}
- (void)replace:(IMActionMacro *)old with:(IMActionMacro *)replacement {
    NSMutableArray *items=[_library mutableCopy];
    NSUInteger index=[items indexOfObjectIdenticalTo:old];
    if(index!=NSNotFound) [items removeObjectAtIndex:index];
    if(replacement) [items insertObject:replacement atIndex:index==NSNotFound?0:index];
    _modifiers=(IMModifierTracker){0};
    _library=[items copy];
    if(old==_draft) _draft=nil;
    [self rebuildMenu];
}
- (BOOL)usedShortcut:(NSInteger)shortcut except:(IMActionMacro *)current {
    for(IMActionMacro *m in _library) if(m!=current && shortcut && m.shortcut==shortcut) return YES;
    return NO;
}
- (void)edit:(IMActionMacro *)original {
    if(_host.window.attachedSheet || self.playing || self.recording) return;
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
    NSPopUpButton *group=[NSPopUpButton new];
    [group.widthAnchor constraintEqualToConstant:204].active=YES;
    [group addItemWithTitle:MirrorText(@"Ungrouped")];
    for(IMMacroGroup *g in _store.groups){
        NSMenuItem *item=[[NSMenuItem alloc] initWithTitle:g.name action:nil keyEquivalent:@""];
        item.representedObject=g.identifier; [group.menu addItem:item];
        if([original.groupID isEqual:g.identifier]) [group selectItem:item];
    }
    IMMacroRadiusControl *radius=[[IMMacroRadiusControl alloc] initWithRadius:original.jitterRadius];
    NSGridView *grid=[NSGridView gridViewWithViews:@[
        @[[NSTextField labelWithString:MirrorText(@"Name")],name],
        @[[NSTextField labelWithString:MirrorText(@"Shortcut")],key],
        @[[NSTextField labelWithString:MirrorText(@"Playback")],repeat],
        @[[NSTextField labelWithString:MirrorText(@"Loop delay")],delay],
        @[[NSTextField labelWithString:MirrorText(@"Group")],group],
        @[[NSTextField labelWithString:MirrorText(@"Random offset")],radius]]];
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
        m.groupID=group.selectedItem.representedObject;
        m.jitterRadius=radius.radius;
        m.repetitions=[repeat.selectedItem.representedObject integerValue];
        m.interval=[delay.selectedItem.representedObject doubleValue];
        if(![self->_store save:m]){
            [self->_host showSymbol:@"exclamationmark.triangle" message:MirrorText(@"Could not save macro")];
            return;
        }
        [self replace:original with:m];
        [self->_host showSymbol:@"checkmark.circle" message:MirrorText(@"Macro saved")];
    }];
}
