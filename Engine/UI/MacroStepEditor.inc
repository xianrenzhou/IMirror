#import "../Input/MacroStep.h"

typedef NS_ENUM(NSInteger, IMStepField) { IMWait, IMHold, IMStartX, IMStartY, IMEndX, IMEndY, IMScale };

static NSString *stepTitle(IMMacroStep *step){
    switch(step.kind){
        case IMTap: return step.duration>=.5?MirrorText(@"Long press"):MirrorText(@"Tap");
        case IMDrag: return MirrorText(@"Drag");
        case IMScroll: return MirrorText(@"Scroll");
        case IMMixed: return MirrorText(@"Keys and gesture");
        case IMKeys:{
            NSInteger shortcut=step.replacementKey ?: step.originalKey;
            return shortcut?[NSString stringWithFormat:MirrorText(@"Key · %@"),IMShortcutName(shortcut)]:MirrorText(@"Key sequence");
        }
    }
}
static NSString *stepSymbol(IMMacroStep *step){
    switch(step.kind){
        case IMTap: return @"hand.tap";
        case IMDrag: return @"hand.draw";
        case IMScroll: return @"scroll";
        case IMKeys: return @"keyboard";
        case IMMixed: return @"square.stack";
    }
}

@interface IMMacroStepEditor : NSWindowController <NSTableViewDataSource,NSTableViewDelegate,NSTextFieldDelegate>
- (instancetype)initWithMacro:(IMActionMacro *)macro;
- (void)presentIn:(NSWindow *)parent save:(BOOL (^)(IMActionMacro *))save;
@end

@implementation IMMacroStepEditor {
    IMActionMacro *_original;
    NSMutableArray<IMMacroStep *> *_steps;
    NSInteger _index;
    NSTableView *_table;
    NSView *_detail;
    NSTextField *_summary,*_error,*_heading;
    NSMutableArray<NSTextField *> *_fields;
    NSButton *_up,*_down,*_duplicate,*_delete,*_insert,*_save;
    IMMacroShortcutField *_key;
    BOOL _loading,_valid;
    NSMutableIndexSet *_invalid;
    BOOL (^_commit)(IMActionMacro *);
}
- (NSTextField *)label:(NSString *)title in:(NSView *)view rect:(NSRect)rect {
    NSTextField *label=[NSTextField labelWithString:title];
    label.frame=rect; label.lineBreakMode=NSLineBreakByTruncatingTail;
    [view addSubview:label];
    return label;
}
- (NSButton *)tool:(NSString *)symbol title:(NSString *)title x:(CGFloat)x action:(SEL)action {
    NSButton *button=[NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title]
                                        target:self action:action];
    button.bezelStyle=NSBezelStyleRounded;
    button.frame=NSMakeRect(x,62,40,30);
    button.toolTip=title; button.accessibilityLabel=title;
    [self.window.contentView addSubview:button];
    return button;
}
- (NSButton *)button:(NSString *)title x:(CGFloat)x action:(SEL)action {
    NSButton *button=[NSButton buttonWithTitle:title target:self action:action];
    button.bezelStyle=NSBezelStyleRounded;
    button.frame=NSMakeRect(x,13,94,32);
    [self.window.contentView addSubview:button];
    return button;
}
- (instancetype)initWithMacro:(IMActionMacro *)macro {
    NSPanel *panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,580,402)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    if(!(self=[super initWithWindow:panel])) return nil;
    panel.releasedWhenClosed=NO;
    panel.title=MirrorText(@"Edit actions");
    _original=macro;
    NSView *root=panel.contentView;
    NSTextField *title=[self label:macro.name in:root rect:NSMakeRect(20,360,310,24)];
    title.font=[NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    _summary=[self label:@"" in:root rect:NSMakeRect(331,361,229,20)];
    _summary.alignment=NSTextAlignmentRight; _summary.textColor=NSColor.secondaryLabelColor;
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(20,96,230,250)];
    scroll.hasVerticalScroller=YES; scroll.autohidesScrollers=YES;
    scroll.borderType=NSBezelBorder;
    _table=[[NSTableView alloc] initWithFrame:scroll.contentView.bounds];
    _table.headerView=nil; _table.rowHeight=36; _table.intercellSpacing=NSMakeSize(0,2);
    _table.style=NSTableViewStyleInset;
    _table.allowsEmptySelection=NO;
    NSTableColumn *col=[[NSTableColumn alloc] initWithIdentifier:@"step"];
    col.width=210; [_table addTableColumn:col];
    _table.columnAutoresizingStyle=NSTableViewUniformColumnAutoresizingStyle;
    _table.delegate=self; _table.dataSource=self;
    scroll.documentView=_table; [root addSubview:scroll];
    _up=[self tool:@"chevron.up" title:MirrorText(@"Move up") x:18 action:@selector(moveUp:)];
    _down=[self tool:@"chevron.down" title:MirrorText(@"Move down") x:61 action:@selector(moveDown:)];
    _insert=[self tool:@"plus" title:MirrorText(@"Insert tap") x:112 action:@selector(insertTap:)];
    _duplicate=[self tool:@"plus.square.on.square" title:MirrorText(@"Duplicate action") x:156 action:@selector(duplicate:)];
    _delete=[self tool:@"trash" title:MirrorText(@"Delete action") x:210 action:@selector(deleteStep:)];
    _detail=[[NSView alloc] initWithFrame:NSMakeRect(270,85,290,262)];
    [root addSubview:_detail];
    _fields=[NSMutableArray array];
    _invalid=[NSMutableIndexSet indexSet];
    _error=[self label:@"" in:root rect:NSMakeRect(267,56,297,30)];
    _error.maximumNumberOfLines=2; _error.font=[NSFont systemFontOfSize:11]; _error.textColor=NSColor.systemRedColor;
    _error.cell.wraps=YES;
    [self button:MirrorText(@"Reset edits") x:16 action:@selector(reset:)];
    [self button:MirrorText(@"Cancel") x:370 action:@selector(cancel:)].keyEquivalent=@"\033";
    _save=[self button:MirrorText(@"Save") x:466 action:@selector(save:)];
    _save.keyEquivalent=@"\r";
    [self reset:nil];
    return self;
}
- (void)presentIn:(NSWindow *)parent save:(BOOL (^)(IMActionMacro *))save {
    _commit=[save copy];
    [parent beginSheet:self.window completionHandler:^(NSModalResponse result){
        [self->_key finishCapture];
        self->_commit=nil;
    }];
}
- (void)cancel:(id)sender {
    [_key finishCapture];
    [self.window.sheetParent endSheet:self.window returnCode:NSModalResponseCancel];
}
- (void)save:(id)sender {
    if(!_valid || !_save.enabled) return;
    IMActionMacro *edited=[IMMacroStep apply:_steps toMacro:_original];
    if(!edited || !_commit || !_commit(edited)){
        _error.stringValue=MirrorText(@"Could not save macro");
        return;
    }
    [self.window.sheetParent endSheet:self.window returnCode:NSModalResponseOK];
    mirrorNotice(@"checkmark.circle",MirrorText(@"Macro saved"));
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return _steps.count; }
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    IMMacroStep *s=_steps[row];
    NSTableCellView *cell=[tableView makeViewWithIdentifier:@"ActionCell" owner:self];
    if(!cell){
        cell=[[NSTableCellView alloc] initWithFrame:NSMakeRect(0,0,column.width,36)];
        cell.identifier=@"ActionCell";
        NSImageView *icon=[[NSImageView alloc] initWithFrame:NSMakeRect(4,9,18,18)];
        [cell addSubview:icon]; cell.imageView=icon;
        cell.textField=[self label:@"" in:cell rect:NSMakeRect(29,16,column.width-33,18)];
        cell.textField.font=[NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        cell.textField.autoresizingMask=NSViewWidthSizable;
        NSTextField *time=[self label:@"" in:cell rect:NSMakeRect(29,1,column.width-33,15)];
        time.tag=1; time.font=[NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
        time.textColor=NSColor.secondaryLabelColor; time.autoresizingMask=NSViewWidthSizable;
    }
    cell.imageView.image=[NSImage imageWithSystemSymbolName:stepSymbol(s) accessibilityDescription:nil];
    cell.textField.stringValue=[NSString stringWithFormat:@"%ld.  %@",(long)row+1,stepTitle(s)];
    NSTextField *time=(NSTextField *)[cell viewWithTag:1];
    time.stringValue=[NSString stringWithFormat:MirrorText(@"Wait %.2f s · %.2f s"),s.delay,s.duration];
    return cell;
}
- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row { return _loading || _valid; }
- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    if(_loading || _table.selectedRow<0 || _table.selectedRow==_index) return;
    _index=_table.selectedRow;
    [self showStep];
}
- (void)select:(NSInteger)index {
    _loading=YES; _index=index;
    [_table reloadData];
    [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
    [_table scrollRowToVisible:index];
    _loading=NO;
    [self showStep];
}
- (void)reset:(id)sender {
    _steps=[IMMacroStep stepsForMacro:_original];
    [self select:0];
}
- (void)moveUp:(id)sender {
    if(!_valid || !_index) return;
    [_steps exchangeObjectAtIndex:_index withObjectAtIndex:_index-1]; [self select:_index-1];
}
- (void)moveDown:(id)sender {
    if(!_valid || _index+1>=(NSInteger)_steps.count) return;
    [_steps exchangeObjectAtIndex:_index withObjectAtIndex:_index+1]; [self select:_index+1];
}
- (void)duplicate:(id)sender {
    if(!_duplicate.enabled) return;
    [_steps insertObject:[_steps[_index] copy] atIndex:_index+1]; [self select:_index+1];
}
- (void)insertTap:(id)sender {
    if(!_insert.enabled) return;
    [_steps insertObject:IMMacroStep.tap atIndex:_index+1]; [self select:_index+1];
}
- (void)deleteStep:(id)sender {
    if(!_valid || _steps.count<=1) return;
    [_steps removeObjectAtIndex:_index]; [self select:MIN(_index,(NSInteger)_steps.count-1)];
}
- (void)field:(IMStepField)tag value:(double)value x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width label:(NSString *)label {
    NSTextField *field=[NSTextField textFieldWithString:@(round(value*1000)/1000).stringValue];
    field.frame=NSMakeRect(x,y,width,24); field.tag=tag; field.delegate=self;
    field.accessibilityLabel=label; field.alignment=NSTextAlignmentRight;
    field.font=[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightRegular];
    [_detail addSubview:field]; [_fields addObject:field];
}
- (void)point:(CGPoint)point title:(NSString *)title first:(IMStepField)tag y:(CGFloat)y {
    [self label:title in:_detail rect:NSMakeRect(0,y+2,105,20)];
    [self label:@"X" in:_detail rect:NSMakeRect(110,y+2,15,20)];
    [self label:@"Y" in:_detail rect:NSMakeRect(202,y+2,15,20)];
    [self field:tag value:point.x*100 x:126 y:y width:68 label:[title stringByAppendingString:@" X"]];
    [self field:tag+1 value:point.y*100 x:218 y:y width:68 label:[title stringByAppendingString:@" Y"]];
}
- (void)showStep {
    [_key finishCapture]; _key=nil;
    [_invalid removeAllIndexes];
    [_fields removeAllObjects]; _detail.subviews=@[];
    IMMacroStep *s=_steps[_index];
    _heading=[self label:stepTitle(s) in:_detail rect:NSMakeRect(0,232,284,25)];
    _heading.font=[NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    [self label:MirrorText(@"Wait before (s)") in:_detail rect:NSMakeRect(0,196,176,21)];
    [self field:IMWait value:s.delay x:184 y:195 width:102 label:MirrorText(@"Wait before (s)")];
    if(s.count>1 || s.kind==IMKeys){
        [self label:MirrorText(@"Duration (s)") in:_detail rect:NSMakeRect(0,161,176,21)];
        [self field:IMHold value:s.duration x:184 y:160 width:102 label:MirrorText(@"Duration (s)")];
    }
    NSString *hint=MirrorText(@"The keys and gesture stay together.");
    if(s.kind==IMKeys){
        _key=[[IMMacroShortcutField alloc] initWithShortcut:s.replacementKey ?: s.originalKey];
        _key.resetValue=s.originalKey;
        _key.emptyTitle=MirrorText(@"Replace key sequence");
        _key.invalidTitle=MirrorText(@"Unsupported device key");
        _key.isTaken=^BOOL(NSInteger value){ return ![IMMacroStep canSendKey:value]; };
        __weak IMMacroStepEditor *weakSelf=self;
        _key.onChange=^(NSInteger value){
            s.replacementKey=value==s.originalKey?0:value;
            [weakSelf refresh];
        };
        [_key finishCapture];
        [_detail addSubview:_key];
        [_key setFrame:NSMakeRect(0,112,204,30)];
        hint=MirrorText(@"Press a new key or chord to replace the whole action. × restores the original keys.");
    }else if(s.kind!=IMMixed){
        [self point:s.start title:s.kind==IMDrag?MirrorText(@"Start (%)"):MirrorText(@"Position (%)") first:IMStartX y:119];
        if(s.kind==IMDrag) [self point:s.end title:MirrorText(@"End (%)") first:IMEndX y:84];
        if(s.kind==IMScroll){
            [self label:MirrorText(@"Scroll amount (%)") in:_detail rect:NSMakeRect(0,85,178,20)];
            [self field:IMScale value:s.scrollScale*100 x:184 y:83 width:102 label:MirrorText(@"Scroll amount (%)")];
        }
        hint=s.kind==IMScroll?MirrorText(@"Position is measured from the top left. Use a negative amount to reverse scrolling."):
            MirrorText(@"X and Y are percentages from the top left of the recorded screen.");
    }
    NSTextField *tip=[NSTextField wrappingLabelWithString:hint];
    tip.font=[NSFont systemFontOfSize:12]; tip.textColor=NSColor.secondaryLabelColor;
    tip.frame=NSMakeRect(0,3,286,64); [_detail addSubview:tip];
    [self refresh];
}
- (void)controlTextDidChange:(NSNotification *)note {
    IMMacroStep *s=_steps[_index];
    for(NSTextField *field in _fields){
        NSString *text=[field.stringValue stringByReplacingOccurrencesOfString:@"," withString:@"."];
        NSScanner *scanner=[NSScanner scannerWithString:text];
        double value=0;
        BOOL valid=[scanner scanDouble:&value] && scanner.isAtEnd && isfinite(value);
        if(field.tag==IMScale) valid=valid && fabs(value)<=1000;
        else valid=valid && value>=0 && value<=(field.tag<=IMHold?IMMacroMaxSeconds:100);
        field.textColor=valid?NSColor.labelColor:NSColor.systemRedColor;
        if(!valid){ [_invalid addIndex:field.tag]; continue; }
        [_invalid removeIndex:field.tag];
        if(field!=note.object) continue; // keep untouched samples at full precision
        switch((IMStepField)field.tag){
            case IMWait: s.delay=value; break;
            case IMHold: s.duration=value; break;
            case IMStartX: s.start=CGPointMake(value/100,s.start.y); break;
            case IMStartY: s.start=CGPointMake(s.start.x,value/100); break;
            case IMEndX: s.end=CGPointMake(value/100,s.end.y); break;
            case IMEndY: s.end=CGPointMake(s.end.x,value/100); break;
            case IMScale: s.scrollScale=value/100; break;
        }
    }
    [self refresh];
}
- (void)refresh {
    _valid=YES; NSString *error=@"";
    for(NSTextField *field in _fields) if([_invalid containsIndex:field.tag]){
        _valid=NO;
        error=field.tag==IMScale?MirrorText(@"Use −1000 to 1000%"):
            field.tag<=IMHold?MirrorText(@"Use 0 to 300 seconds."):MirrorText(@"Use 0 to 100%");
        break;
    }
    double duration=0;
    NSUInteger count=0;
    for(IMMacroStep *step in _steps){ duration+=step.delay+step.duration; count+=step.count; }
    if(_valid && (duration>IMMacroMaxSeconds+1e-8 || count>IMMacroMaxSteps))
        error=MirrorText(@"Maximum 300 seconds or 12,000 input events.");
    IMMacroStep *current=_steps[_index];
    _save.enabled=_valid && !error.length;
    _error.stringValue=error;
    _up.enabled=_valid && _index>0;
    _down.enabled=_valid && _index+1<(NSInteger)_steps.count;
    _duplicate.enabled=_valid && count+current.count<=IMMacroMaxSteps;
    _insert.enabled=_valid && count+2<=IMMacroMaxSteps;
    _delete.enabled=_valid && _steps.count>1;
    _summary.stringValue=[NSString stringWithFormat:MirrorText(@"%ld actions · %.2f s"),(long)_steps.count,duration];
    _heading.stringValue=stepTitle(current);
    [_table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:_index] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
}
@end
