// These commands are shared by the main menu and the floating menu's copy.
// The three enable flags are independent. Muting a group never rewrites its members.
- (void)settingsChanged:(BOOL)saved {
    if(!saved){
        [self->_host showSymbol:@"exclamationmark.triangle" message:MirrorText(@"Could not save macro settings")];
        return;
    }
    _modifiers=(IMModifierTracker){0};
    if((self.recording && !_store.enabled) || (self.playing && ![_store canPlay:self.playing])) [self interrupt];
    else [self rebuildMenu];
}
- (void)toggleMaster:(id)sender {
    [self settingsChanged:[_store updateEnabled:!_store.enabled]];
}
- (void)toggleGroup:(NSMenuItem *)sender {
    IMMacroGroup *g=sender.representedObject;
    [self settingsChanged:[_store setGroup:g enabled:!g.enabled]];
}
- (void)updateMember:(IMActionMacro *)m enabled:(BOOL)enabled groupID:(NSString *)identifier {
    if(![_library containsObject:m]) return;
    IMActionMacro *edited=m.editableCopy;
    edited.enabled=enabled; edited.groupID=identifier;
    if(![_store save:edited]){ [self settingsChanged:NO]; return; }
    if(self.playing==m && ![_store canPlay:edited]) [self stopPlayback];
    [self replace:m with:edited];
}
- (void)toggleMember:(NSMenuItem *)sender {
    IMActionMacro *m=sender.representedObject;
    [self updateMember:m enabled:!m.enabled groupID:m.groupID];
}
- (void)moveMember:(NSMenuItem *)sender {
    NSArray *pair=sender.representedObject;
    IMActionMacro *m=pair.firstObject;
    IMMacroGroup *group=pair.count>1?pair[1]:nil;
    [self updateMember:m enabled:m.enabled groupID:group.identifier];
}
- (void)editGroup:(NSMenuItem *)sender {
    IMMacroGroup *group=sender.representedObject;
    NSAlert *sheet=[NSAlert new];
    sheet.messageText=group?MirrorText(@"Rename group"):MirrorText(@"New macro group");
    NSTextField *name=[NSTextField textFieldWithString:group.name ?: @""];
    name.placeholderString=MirrorText(@"Group name");
    name.cell.usesSingleLineMode=YES; name.cell.scrollable=YES;
    name.frame=NSMakeRect(0,0,280,25);
    sheet.accessoryView=name;
    [sheet addButtonWithTitle:MirrorText(@"Save")];
    [sheet addButtonWithTitle:MirrorText(@"Cancel")];
    sheet.window.initialFirstResponder=name;
    [self present:sheet completion:^(NSModalResponse result){
        if(result!=NSAlertFirstButtonReturn) return;
        BOOL ok=group?[self->_store renameGroup:group name:name.stringValue]:
            [self->_store createGroup:name.stringValue]!=nil;
        if(ok) [self rebuildMenu];
        else [self->_host showSymbol:@"exclamationmark.triangle" message:MirrorText(@"Could not save group. Use a unique name of 1–60 characters.")];
    }];
}
- (void)dissolveGroup:(NSMenuItem *)sender {
    IMMacroGroup *g=sender.representedObject;
    NSAlert *sheet=[NSAlert new];
    sheet.messageText=[NSString stringWithFormat:MirrorText(@"Dissolve “%@”?"),g.name];
    sheet.informativeText=MirrorText(@"Macros move to Ungrouped and keep their own switches. Enabled shortcuts may become active again.");
    [sheet addButtonWithTitle:MirrorText(@"Dissolve group")];
    [sheet addButtonWithTitle:MirrorText(@"Cancel")];
    [self present:sheet completion:^(NSModalResponse result){
        if(result!=NSAlertFirstButtonReturn) return;
        if(![self->_store removeGroup:g]){ [self settingsChanged:NO]; return; }
        self->_library=self->_store.load;
        [self settingsChanged:YES];
    }];
}
- (NSMenu *)submenu:(NSString *)label symbol:(NSString *)symbol inMenu:(NSMenu *)menu {
    NSMenuItem *root=[menu addItemWithTitle:label action:nil keyEquivalent:@""];
    root.image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    root.submenu=[[NSMenu alloc] initWithTitle:label];
    return root.submenu;
}
- (void)addMember:(IMActionMacro *)m toMenu:(NSMenu *)menu {
    NSString *label=m.shortcut?[NSString stringWithFormat:@"%@    %@",m.name,IMShortcutName(m.shortcut)]:m.name;
    NSString *symbol=m.enabled?(m.containsKeys?@"keyboard":@"hand.tap"):@"pause.circle";
    NSMenu *sub=[self submenu:label symbol:symbol inMenu:menu];
    [self addTo:sub title:MirrorText(@"Enable this macro") action:@selector(toggleMember:) macro:m].state=m.enabled;
    [sub addItem:NSMenuItem.separatorItem];
    [self addTo:sub title:macroRepeatName(m.repetitions) action:@selector(playConfigured:) macro:m];
    if(m.repetitions!=1) [self addTo:sub title:macroRepeatName(1) action:@selector(playOnce:) macro:m];
    if(m.repetitions) [self addTo:sub title:macroRepeatName(0) action:@selector(playLoop:) macro:m];
    [sub addItem:NSMenuItem.separatorItem];
    [self addTo:sub title:MirrorText(@"Edit actions…") action:@selector(editActions:) macro:m];
    [self addTo:sub title:MirrorText(@"Edit macro…") action:@selector(editMacro:) macro:m];
    if(_store.groups.count){
        NSMenu *move=[self submenu:MirrorText(@"Move to group") symbol:@"folder" inMenu:sub];
        [self addTo:move title:MirrorText(@"Ungrouped") action:@selector(moveMember:) macro:@[m]].state=!m.groupID;
        [move addItem:NSMenuItem.separatorItem];
        for(IMMacroGroup *g in _store.groups)
            [self addTo:move title:g.name action:@selector(moveMember:) macro:@[m,g]].state=[m.groupID isEqual:g.identifier];
    }
    [self addTo:sub title:MirrorText(@"Delete macro…") action:@selector(deleteMacro:) macro:m];
}
- (void)addLibrary {
    if(_store.groups.count || _library.count) [_menu addItem:NSMenuItem.separatorItem];
    NSMutableDictionary<NSString *,NSMenu *> *groups=[NSMutableDictionary dictionary];
    for(IMMacroGroup *g in _store.groups){
        NSMenu *sub=[self submenu:g.name symbol:g.enabled?@"folder":@"folder.badge.minus" inMenu:_menu];
        groups[g.identifier]=sub;
        [self addTo:sub title:MirrorText(@"Enable this group") action:@selector(toggleGroup:) macro:g].state=g.enabled;
        [self addTo:sub title:MirrorText(@"New virtual macro…") action:@selector(newVirtual:) macro:g];
        [self addTo:sub title:MirrorText(@"Rename group…") action:@selector(editGroup:) macro:g];
        [self addTo:sub title:MirrorText(@"Dissolve group…") action:@selector(dissolveGroup:) macro:g];
    }
    NSMutableSet *seen=[NSMutableSet set];
    BOOL hasUngrouped=NO;
    for(IMActionMacro *m in _library){
        NSMenu *sub=m.groupID?groups[m.groupID]:nil;
        if(sub && ![seen containsObject:m.groupID]){
            [sub addItem:NSMenuItem.separatorItem]; [seen addObject:m.groupID];
        }
        if(!sub && !hasUngrouped && groups.count){
            [_menu addItem:[NSMenuItem sectionHeaderWithTitle:MirrorText(@"Ungrouped")]];
            hasUngrouped=YES;
        }
        [self addMember:m toMenu:sub ?: _menu];
    }
}
