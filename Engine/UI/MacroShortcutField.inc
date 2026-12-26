// A sheet-local capture button and a separate clear button: Return, Escape,
// Tab and Delete are all available as shortcuts while the button is armed.
@interface IMMacroShortcutField : NSStackView
@property(nonatomic,readonly) NSInteger shortcut;
@property(nonatomic,copy) void (^onChange)(NSInteger);
@property(nonatomic,copy) NSString *invalidTitle,*emptyTitle;
@property(nonatomic) NSInteger resetValue;
@property(nonatomic,weak) NSButton *saveButton;
@property(nonatomic,copy) BOOL (^isTaken)(NSInteger);
- (instancetype)initWithShortcut:(NSInteger)value;
- (void)finishCapture;
@end

@implementation IMMacroShortcutField {
    NSButton *_record,*_clear;
    id _monitor;
    IMModifierTracker _modifiers;
}
- (instancetype)initWithShortcut:(NSInteger)value {
    if(!(self=[super initWithFrame:NSZeroRect])) return nil;
    _shortcut=value;
    self.orientation=NSUserInterfaceLayoutOrientationHorizontal;
    self.spacing=4;
    _record=[NSButton buttonWithTitle:@"" target:self action:@selector(toggleCapture:)];
    _record.toolTip=MirrorText(@"Click, then press a key or combination. Click again to cancel.");
    _record.cell.lineBreakMode=NSLineBreakByTruncatingTail;
    _clear=[NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark.circle" accessibilityDescription:nil]
        target:self action:@selector(clear:)];
    _clear.bordered=NO;
    _clear.toolTip=MirrorText(@"Clear shortcut");
    _clear.accessibilityLabel=_clear.toolTip;
    [self addArrangedSubview:_record]; [self addArrangedSubview:_clear];
    [_record.widthAnchor constraintEqualToConstant:174].active=YES;
    [_clear.widthAnchor constraintEqualToConstant:26].active=YES;
    [self finishCapture];
    return self;
}
- (void)finishCapture {
    if(_monitor){ [NSEvent removeMonitor:_monitor]; _monitor=nil; }
    _modifiers=(IMModifierTracker){0};
    _saveButton.enabled=YES;
    _record.contentTintColor=nil;
    _record.title=_shortcut?IMShortcutName(_shortcut):(_emptyTitle ?: MirrorText(@"Set shortcut"));
    _clear.enabled=_shortcut!=_resetValue;
    if(_onChange) _clear.toolTip=_clear.accessibilityLabel=MirrorText(@"Restore recorded key");
}
- (void)clear:(id)sender {
    _shortcut=_resetValue;
    [self finishCapture];
    if(_onChange) _onChange(_shortcut);
}
- (void)captureEvent:(NSEvent *)event {
    NSInteger candidate=0;
    if(event.type==NSEventTypeFlagsChanged) candidate=IMTrackModifier(&_modifiers,event);
    if(event.type==NSEventTypeKeyDown && !event.isARepeat){
        _modifiers=(IMModifierTracker){.chord=(event.modifierFlags & IMShortcutFlags)!=0};
        candidate=IMShortcut(event.keyCode,event.modifierFlags);
    }
    if(!candidate) return;
    if(_isTaken && _isTaken(candidate)){
        _record.title=_invalidTitle ?: MirrorText(@"Already used · Try another");
        _record.contentTintColor=NSColor.systemRedColor;
        return;
    }
    _shortcut=candidate;
    [self finishCapture];
    if(_onChange) _onChange(_shortcut);
}
- (void)toggleCapture:(id)sender {
    if(_monitor){ [self finishCapture]; return; }
    [self.window makeFirstResponder:_record];
    _saveButton.enabled=NO;
    _clear.enabled=YES;
    _record.title=MirrorText(@"Press a key…");
    _record.contentTintColor=NSColor.controlAccentColor;
    __weak IMMacroShortcutField *weakSelf=self;
    _monitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown|NSEventMaskFlagsChanged|NSEventMaskLeftMouseDown
        handler:^NSEvent *(NSEvent *event){
            IMMacroShortcutField *field=weakSelf;
            if(!field.window.isKeyWindow || (event.window && event.window!=field.window)) return event;
            if(event.type==NSEventTypeLeftMouseDown){
                if(!NSPointInRect([field convertPoint:event.locationInWindow fromView:nil],field.bounds))
                    [field finishCapture];
                return event;
            }
            [field captureEvent:event];
            return nil;
        }];
}
- (void)dealloc { if(_monitor) [NSEvent removeMonitor:_monitor]; }
@end
