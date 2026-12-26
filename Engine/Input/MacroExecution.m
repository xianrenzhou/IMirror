#import "MacroExecution.h"
#import "MacroOffset.h"

// The FIFO can withdraw at most the single latest event. Keep its predecessor
// until the next submission so that cancelling a pending press/release is safe.
typedef struct {
    BOOL contact,keys;
    Event lastContact;
} IMHeldActions;

@implementation IMMacroExecution {
    id<IMMacroOutput> _output;
    IMHeldActions _held,_previous;
    CGPoint _offset;
    NSUInteger _cursor;
    double _start,_lastTick,_busySince;
    BOOL _waitingForOutput;
}
- (instancetype)initWithOutput:(id<IMMacroOutput>)output {
    if((self=[super init])) _output=output;
    return self;
}
- (Event)lastContact { return _held.lastContact; }
- (BOOL)startRecordingAtQuarter:(NSInteger)quarter includeKeys:(BOOL)keys {
    if(_playing || _recording) return NO;
    _includesKeys=keys;
    _recording=[[IMActionMacro alloc] initWithQuarter:quarter includeKeys:keys];
    return _recording!=nil;
}
- (void)captureAcceptedEvent:(Event)event {
    if(_recording && !event.fromMacro) [_recording capture:event];
}
- (IMActionMacro *)finishRecording {
    IMActionMacro *draft=_recording.complete?_recording:nil;
    _recording=nil;
    return draft;
}
- (BOOL)play:(IMActionMacro *)macro times:(NSInteger)times at:(double)now {
    if(_recording || _playing || !macro.complete || times<0) return NO;
    _playing=macro;
    _cursor=0; _iteration=1; _limit=times;
    _start=_lastTick=now; _waitingForOutput=NO;
    _offset=CGPointZero;
    _held=_previous=(IMHeldActions){0};
    return YES;
}
- (void)stopAt:(double)now {
    if(!_playing) return;
    _playing=nil;
    if([_output withdrawPendingMacro]) _held=_previous;
    // Cleanup precedes new live input, but is never eligible for withdrawal.
    if(_held.contact){
        Event up=_held.lastContact;
        up.submit=now;
        up.fromMacro=NO;
        if(isScroll(up.kind)){
            up.kind=ScrollEnd;
            up.pointerValid=NO;
            up.scroll=(ScrollReport){.ends=YES,.phase=up.scroll.phase?4:0,.momentum=up.scroll.momentum?4:0};
        }else up.kind=Up;
        [_output enqueueMacroEvent:&up];
    }
    if(_held.keys){
        Event release={.kind=KeyboardState,.submit=now};
        [_output enqueueMacroEvent:&release];
    }
    _held=_previous=(IMHeldActions){0};
}
- (IMMacroProgress)advanceAt:(double)now portraitSize:(CGSize)points {
    if(!_playing) return IMMacroWaiting;
    // A sleep or stalled main loop must not burst through overdue actions.
    if(now-_lastTick>.5){
        [self stopAt:now];
        return IMMacroInterrupted;
    }
    _lastTick=now;
    if(_output.macroOutputBusy){
        if(!_waitingForOutput){ _waitingForOutput=YES; _busySince=now; }
        if(now-_busySince>.5){
            [self stopAt:now];
            return IMMacroInterrupted;
        }
        return IMMacroWaiting;
    }
    _waitingForOutput=NO;
    IMMacroProgress progress=IMMacroWaiting;
    if(_cursor==_playing.count){
        if(_limit && _iteration>=_limit){
            [self stopAt:now];
            return IMMacroComplete;
        }
        _cursor=0; _iteration++; _start=now+_playing.interval;
        progress=IMMacroNextLoop;
    }
    if(now<_start) return progress;
    Event e=[_playing step:_cursor];
    if(_start+e.submit>now) return progress;
    // Drop only redundant absolute locations. Never skip a contact boundary,
    // relative wheel delta or keystroke. Slow devices stretch the timeline.
    while(e.kind==Move && _cursor+1<_playing.count){
        Event next=[_playing step:_cursor+1];
        if(next.kind!=Move || next.submit+_start>now) break;
        _cursor++; e=next;
    }
    if(now-_start-e.submit>.04) _start=now-e.submit;
    if(_playing.jitterRadius>0 && e.kind<=Up)
        e=IMMacroOffsetEvent(_playing,_cursor,e,points,&_offset);
    e.submit=now;
    e.fromMacro=YES;
    if(![_output enqueueMacroEvent:&e]){
        [self stopAt:now];
        return IMMacroInterrupted;
    }
    _previous=_held;
    if(e.kind<=ScrollEnd){ _held.contact=!isEnd(e); _held.lastContact=e; }
    if(e.kind==KeyboardState) _held.keys=!ipbKeyboardEmpty(e.keyboardState);
    _cursor++;
    return progress;
}
@end
