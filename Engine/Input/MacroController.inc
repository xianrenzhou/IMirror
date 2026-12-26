#include "../UI/Commands.h"
#include "../UI/MacroShortcutField.inc"
#include "../UI/MacroStepEditor.inc"
// The recorder observes accepted, normalized device events. Playback schedules
// one event at a time against the monotonic session clock, never a batch of
// dispatch_after blocks that could outlive a stop or change of device.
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
    BOOL _recordKeys,_contact,_keys;
    Event _lastContact,_previousContact;
    BOOL _previousKeys,_previousPressed;
    NSUInteger _cursor;
    NSInteger _iteration,_limit;
    double _start,_lastTick,_busySince;
}

- (instancetype)initWithStore:(IMMacroStore *)store {
    if(!(self=[super init])) return nil;
    _store=store;
    _showShortcutBadge=YES;
    if(mirror.device.identifier.length){
        _shortcutBadgeKey=[@"MirrorShortcutPlaybackBadge." stringByAppendingString:mirror.device.identifier.uppercaseString];
        NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
        if([prefs objectForKey:_shortcutBadgeKey]) _showShortcutBadge=[prefs boolForKey:_shortcutBadgeKey];
    }
    _triggerKeys=[NSMutableIndexSet indexSet];
    _library=[store load] ?: @[];
    _menu=[[NSMenu alloc] initWithTitle:MirrorText(@"Macros")];
    [self rebuildMenu];
    return self;
}
- (BOOL)available {
    return mirror.ready && !mirror.closing && !mirror.route.pending && !atomic_load(&mirror.failure) &&
        !deviceNeedsAttention() && !controlPaused() && !mirror.display.updating &&
        mirror.window.isKeyWindow && !mirror.window.attachedSheet && mirror.display.videoSize.width>0;
}
- (void)placeBadge:(NSRect)content {
    if(!_badge) return;
    CGFloat width=MIN(NSWidth(content),ceil(_badge.fittingSize.width)+8);
    _badge.frame=NSMakeRect(round(NSMidX(content)-width/2),NSMinY(content)+41,width,28);
}
- (void)updateBadge {
    // A hidden shortcut badge must stay hidden when a new loop starts.
    // Recording and playback requested from the menu always show their stop button.
    if(!_recording && (!_playing || (_playingFromShortcut && !_showShortcutBadge))){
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
        [mirror.window.contentView addSubview:_badge];
    }
    NSString *symbol=_recording?@"record.circle.fill":@"stop.circle.fill";
    _badge.image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    _badge.contentTintColor=_recording?NSColor.systemRedColor:NSColor.controlAccentColor;
    if(_recording) _badge.title=_recordKeys?MirrorText(@"Recording + keys · Esc"):MirrorText(@"Recording · Esc");
    else _badge.title=[NSString stringWithFormat:MirrorText(@"Playing %@ · Esc"),
        [NSString stringWithFormat:@"%ld/%@",(long)_iteration,_limit?@(_limit).stringValue:@"∞"]];
    mirror.window.contentView.needsLayout=YES;
}
- (void)startRecording:(BOOL)includeKeys {
    if(!self.available || _recording || _playing || _draft) return;
    releaseAllInput();
    _recordKeys=includeKeys;
    _recording=[[IMActionMacro alloc] initWithQuarter:inputRotation() includeKeys:includeKeys];
    [self updateBadge];
    [self rebuildMenu];
}
- (void)endRecording {
    // A scroll without phases may still be open long after the wheel stops.
    // Capture its terminator before detaching, including a held key's UP.
    double now=nowSec();
    releaseMouse(now); releaseScroll(now); releaseKeyboard(NO);
    if(_recording.complete) _draft=_recording;
    _recording=nil;
    [self updateBadge];
    [self rebuildMenu];
}
- (void)play:(IMActionMacro *)macro times:(NSInteger)times {
    [self play:macro times:times fromShortcut:NO];
}
- (void)play:(IMActionMacro *)macro times:(NSInteger)times fromShortcut:(BOOL)shortcut {
    if(!macro.complete || !self.available || _recording || _playing) return;
    if(macro.quarter!=inputRotation()){
        mirrorNotice(@"rotate.right",MirrorText(@"Return to the recorded orientation"));
        return;
    }
    releaseAllInput();
    _playingFromShortcut=shortcut;
    _playing=macro; _cursor=0; _iteration=1; _limit=times;
    _start=_lastTick=nowSec(); _busySince=0;
    [self updateBadge];
    [self rebuildMenu];
}
- (void)stopPlayback {
    _playing=nil; _playingFromShortcut=NO;
    pthread_mutex_lock(&mirror.input.lock);
    BOOL withdrawn=inputWithdrawMacro(&mirror.input.events);
    pthread_mutex_unlock(&mirror.input.lock);
    if(withdrawn){
        _contact=_previousPressed; _keys=_previousKeys; _lastContact=_previousContact;
    }
    // Only replay's own contact is released. These go directly to the FIFO
    // behind the last in-flight action and ahead of any new live input.
    if(_contact){
        Event up=_lastContact;
        up.submit=nowSec();
        up.fromMacro=NO;
        if(isScroll(up.kind)){
            up.kind=ScrollEnd;
            up.pointerValid=NO;
            up.scroll=(ScrollReport){.ends=YES,.phase=up.scroll.phase?4:0,.momentum=up.scroll.momentum?4:0};
        }else up.kind=Up;
        enqueueInput(up,nil);
        _contact=NO;
    }
    if(_keys){
        enqueueInput((Event){.kind=KeyboardState,.submit=nowSec(),.generation=atomic_load(&mirror.input.generation),
            .keyboardEpoch=atomic_load(&mirror.input.keyboardEpoch)},nil);
        _keys=NO;
    }
    [self updateBadge];
    [self rebuildMenu];
}
- (void)interrupt {
    _modifiers=(IMModifierTracker){0};
    if(_playing) [self stopPlayback];
    if(_recording){
        [self endRecording];
        if(_draft) mirrorNotice(@"pause.circle",MirrorText(@"Recording stopped · Save in Macros"));
    }
}
- (void)tickAt:(double)now {
    if(!_playing && !_recording) return;
    IMActionMacro *active=_playing ?: _recording;
    if(!self.available || active.quarter!=inputRotation()){
        [self interrupt];
        return;
    }
    if(_recording){
        if(_recording.full) [self stop:nil];
        return;
    }
    if(now-_lastTick>.5){
        [self interrupt]; // sleep or a blocked main loop must not burst through overdue actions
        return;
    }
    _lastTick=now;
    pthread_mutex_lock(&mirror.input.lock);
    BOOL busy=mirror.input.events.running;
    pthread_mutex_unlock(&mirror.input.lock);
    if(busy){
        if(!_busySince) _busySince=now;
        if(now-_busySince>.5) [self interrupt];
        return;
    }
    _busySince=0;
    if(_cursor==_playing.count){
        if(_limit && _iteration>=_limit){
            [self stopPlayback];
            return;
        }
        _cursor=0; _iteration++; _start=now+_playing.interval;
        [self updateBadge];
    }
    if(now<_start) return;
    Event e=[_playing step:_cursor];
    if(_start+e.submit>now) return;
    // Drop only redundant absolute locations, never a contact boundary,
    // relative wheel delta or keystroke. Slow devices stretch the timeline.
    while(e.kind==Move && _cursor+1<_playing.count){
        Event next=[_playing step:_cursor+1];
        if(next.kind!=Move || next.submit+_start>now) break;
        _cursor++; e=next;
    }
    if(now-_start-e.submit>.04) _start=now-e.submit;
    e.submit=now;
    e.generation=atomic_load(&mirror.input.generation);
    e.keyboardEpoch=atomic_load(&mirror.input.keyboardEpoch);
    if(e.kind==Down || e.scroll.starts) mirror.input.gesture++;
    e.gesture=mirror.input.gesture;
    e.fromMacro=YES;
    if(!enqueueInput(e,nil)){ [self interrupt]; return; }
    _previousPressed=_contact; _previousKeys=_keys; _previousContact=_lastContact;
    if(e.kind<=ScrollEnd){ _contact=!isEnd(e); _lastContact=e; }
    if(e.kind==KeyboardState) _keys=!ipbKeyboardEmpty(e.keyboardState);
    _cursor++;
}
#include "../UI/MacroMenu.inc"
@end
