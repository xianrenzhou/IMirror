#import "MacroController.h"
#import "MacroHost.h"
#import "../Localization.h"
#import "../UI/Commands.h"

@implementation IMMacroController {
    IMMacroStore *_store;
    __weak NSMenuItem *_controlsAlias;
    IMModifierTracker _modifiers;
    NSMutableIndexSet *_triggerKeys;
    NSArray<IMActionMacro *> *_library;
    IMActionMacro *_draft;
    NSButton *_badge;
    NSString *_shortcutBadgeKey;
    BOOL _showShortcutBadge,_playingFromShortcut;
    id<IMMacroHost> _host;
    IMMacroExecution *_execution;
}

- (instancetype)initWithStore:(IMMacroStore *)store host:(id<IMMacroHost>)host {
    if(!(self=[super init])) return nil;
    _host=host;
    _execution=[[IMMacroExecution alloc] initWithOutput:host];
    _store=store;
    _showShortcutBadge=YES;
    if(_host.deviceIdentifier.length){
        _shortcutBadgeKey=[@"MirrorShortcutPlaybackBadge." stringByAppendingString:_host.deviceIdentifier.uppercaseString];
        NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
        if([prefs objectForKey:_shortcutBadgeKey]) _showShortcutBadge=[prefs boolForKey:_shortcutBadgeKey];
    }
    _triggerKeys=[NSMutableIndexSet indexSet];
    _library=[store load] ?: @[];
    _menu=[[NSMenu alloc] initWithTitle:MirrorText(@"Macros")];
    [self rebuildMenu];
    return self;
}
- (IMActionMacro *)recording { return _execution.recording; }
- (IMActionMacro *)playing { return _execution.playing; }
- (Event)lastContact { return _execution.lastContact; }
- (BOOL)available {
    return _host.canControl && _host.window.isKeyWindow && !_host.window.attachedSheet;
}
- (void)placeBadge:(NSRect)content {
    if(!_badge) return;
    CGFloat width=MIN(NSWidth(content),ceil(_badge.fittingSize.width)+8);
    _badge.frame=NSMakeRect(round(NSMidX(content)-width/2),NSMinY(content)+41,width,28);
}
- (void)updateBadge {
    // A hidden shortcut badge must stay hidden when a new loop starts.
    // Recording and playback requested from the menu always show their stop button.
    if(!self.recording && (!self.playing || (_playingFromShortcut && !_showShortcutBadge))){
        [_badge removeFromSuperview]; _badge=nil;
        return;
    }
    if(!_badge){
        _badge=[NSButton buttonWithTitle:@"" target:self action:@selector(stop:)];
        _badge.refusesFirstResponder=YES;
        _badge.font=[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightSemibold];
        _badge.bezelStyle=NSBezelStyleRounded;
        _badge.imagePosition=NSImageLeading;
        _badge.toolTip=MirrorText(@"Stop (Esc)");
        [_host.window.contentView addSubview:_badge];
    }
    NSString *symbol=self.recording?@"record.circle.fill":@"stop.circle.fill";
    _badge.image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    _badge.contentTintColor=self.recording?NSColor.systemRedColor:NSColor.controlAccentColor;
    if(self.recording) _badge.title=_execution.includesKeys?MirrorText(@"Recording + keys · Esc"):MirrorText(@"Recording · Esc");
    else _badge.title=[NSString stringWithFormat:MirrorText(@"Playing %@ · Esc"),
        [NSString stringWithFormat:@"%ld/%@",(long)_execution.iteration,_execution.limit?@(_execution.limit).stringValue:@"∞"]];
    _host.window.contentView.needsLayout=YES;
}
- (void)startRecording:(BOOL)includeKeys {
    if(!_store.enabled || !self.available || self.recording || self.playing || _draft) return;
    [_host prepareMacroInput];
    [_execution startRecordingAtQuarter:_host.inputQuarter includeKeys:includeKeys];
    [self updateBadge];
    [self rebuildMenu];
}
- (void)captureAcceptedEvent:(Event)event {
    [_execution captureAcceptedEvent:event];
}
- (void)endRecording {
    // Capture outstanding mouse, wheel and key releases before detaching.
    [_host finishLiveInput];
    _draft=[_execution finishRecording];
    [self updateBadge];
    [self rebuildMenu];
}
- (void)play:(IMActionMacro *)macro times:(NSInteger)times {
    [self play:macro times:times fromShortcut:NO];
}
- (void)play:(IMActionMacro *)macro times:(NSInteger)times fromShortcut:(BOOL)shortcut {
    if(![_store canPlay:macro] || !macro.complete || !self.available || self.recording || self.playing) return;
    if(macro.quarter!=_host.inputQuarter){
        [_host showSymbol:@"rotate.right" message:MirrorText(@"Return to the recorded orientation")];
        return;
    }
    [_host prepareMacroInput];
    if(![_execution play:macro times:times at:_host.clock]) return;
    _playingFromShortcut=shortcut;
    [self updateBadge];
    [self rebuildMenu];
}
- (void)playbackEnded {
    _playingFromShortcut=NO;
    [self updateBadge];
    [self rebuildMenu];
}
- (void)stopPlayback {
    [_execution stopAt:_host.clock];
    [self playbackEnded];
}
- (void)interrupt {
    _modifiers=(IMModifierTracker){0};
    if(self.playing) [self stopPlayback];
    if(self.recording){
        [self endRecording];
        if(_draft) [_host showSymbol:@"pause.circle" message:MirrorText(@"Recording stopped · Save in Macros")];
    }
}
- (void)tickAt:(double)now {
    IMActionMacro *active=self.playing ?: self.recording;
    if(!active) return;
    if(!_store.enabled || (self.playing && ![_store canPlay:active]) || !self.available || active.quarter!=_host.inputQuarter){
        [self interrupt];
        return;
    }
    if(self.recording){
        if(active.full) [self stop:nil];
        return;
    }
    CGSize points=active.jitterRadius>0?_host.portraitPoints:CGSizeZero;
    IMMacroProgress progress=[_execution advanceAt:now portraitSize:points];
    if(progress==IMMacroNextLoop) [self updateBadge];
    if(progress==IMMacroInterrupted) _modifiers=(IMModifierTracker){0};
    if(progress==IMMacroComplete || progress==IMMacroInterrupted) [self playbackEnded];
}
#include "../UI/MacroMenu.inc"
@end
