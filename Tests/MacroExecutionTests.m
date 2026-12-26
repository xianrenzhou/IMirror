// A deterministic clock and a memory-only sender. No window, session, local
// preference, device service or hardware input is required.
#import "../Engine/Input/MacroExecution.h"
#include <assert.h>

@interface TestOutput : NSObject <IMMacroOutput> {
@public
    Event events[32];
    NSUInteger count;
}
@property(nonatomic) BOOL macroOutputBusy;
@property(nonatomic) BOOL withdraw,reject;
@end
@implementation TestOutput
- (BOOL)enqueueMacroEvent:(Event *)e {
    if(_reject && e->fromMacro) return NO;
    if(e->fromMacro) e->gesture=42;
    assert(count<32);
    events[count++]=*e;
    return YES;
}
- (BOOL)withdrawPendingMacro {
    if(!_withdraw || !count || !events[count-1].fromMacro || isEnd(events[count-1])) return NO;
    count--;
    return YES;
}
@end

static IMActionMacro *drag(IMMacroExecution *engine){
    assert([engine startRecordingAtQuarter:1 includeKeys:NO]);
    assert(![engine startRecordingAtQuarter:2 includeKeys:YES]);
    [engine captureAcceptedEvent:(Event){.kind=Down,.fromMacro=YES,.submit=.5}];
    [engine captureAcceptedEvent:(Event){.kind=KeyKeyboard,.keyboardUsage=0x1e,.submit=1}];
    [engine captureAcceptedEvent:(Event){.kind=Down,.x=.10,.y=.20,.submit=2}];
    [engine captureAcceptedEvent:(Event){.kind=Move,.x=.15,.y=.25,.submit=2.0625}];
    [engine captureAcceptedEvent:(Event){.kind=Move,.x=.25,.y=.35,.submit=2.125}];
    [engine captureAcceptedEvent:(Event){.kind=Up,.x=.30,.y=.40,.submit=2.25}];
    assert(![engine play:engine.recording times:1 at:0]);
    IMActionMacro *macro=[engine finishRecording];
    assert(!engine.recording && macro.quarter==1 && macro.count==4 && !macro.containsKeys);
    macro.interval=.125;
    macro.jitterRadius=10;
    return macro;
}

static const CGSize portrait={390,844};

static void testScheduling(void){
    TestOutput *out=[TestOutput new];
    IMMacroExecution *engine=[[IMMacroExecution alloc] initWithOutput:out];
    IMActionMacro *macro=drag(engine);
    assert([engine play:macro times:2 at:0]);
    assert(![engine startRecordingAtQuarter:0 includeKeys:YES]);
    assert(![engine play:macro times:2 at:0]);
    for(NSUInteger loop=0;loop<2;loop++){
        double now=.375*loop;
        [engine advanceAt:now portraitSize:portrait];
        [engine advanceAt:now+.125 portraitSize:portrait];
        [engine advanceAt:now+.25 portraitSize:portrait];
        assert(out->count==3*(1+loop));
        const Event *e=&out->events[3*loop];
        assert(e[0].kind==Down && e[1].kind==Move && e[2].kind==Up);
        assert(hypot((e[0].x-.10)*390,(e[0].y-.20)*844)<=10.0001);
        assert(fabs(e[1].x-e[0].x-.15)<1e-6 && fabs(e[2].y-e[0].y-.20)<1e-6);
        IMMacroProgress result=[engine advanceAt:now+.25 portraitSize:portrait];
        if(!loop){
            assert(result==IMMacroNextLoop && engine.iteration==2);
            [engine advanceAt:now+.35 portraitSize:portrait];
            assert(out->count==3);
        }else assert(result==IMMacroComplete && !engine.playing);
    }
    [engine stopAt:1];
    assert(out->count==6 && [macro step:0].x==.10);
}

static void testInterruptions(void){
    TestOutput *out=[TestOutput new];
    IMMacroExecution *engine=[[IMMacroExecution alloc] initWithOutput:out];
    IMActionMacro *macro=drag(engine);
    assert([engine play:macro times:0 at:0]);
    out.macroOutputBusy=YES;
    [engine advanceAt:0 portraitSize:portrait];
    [engine advanceAt:.4 portraitSize:portrait];
    assert([engine advanceAt:.51 portraitSize:portrait]==IMMacroInterrupted);
    assert(!out->count && !engine.playing);
    out.macroOutputBusy=NO;
    out.withdraw=YES;
    assert([engine play:macro times:0 at:1]);
    [engine advanceAt:1 portraitSize:portrait];
    [engine stopAt:1.01];
    assert(!out->count);
    assert([engine play:macro times:0 at:2]);
    [engine advanceAt:2 portraitSize:portrait];
    [engine advanceAt:2.125 portraitSize:portrait];
    [engine stopAt:2.13];
    assert(out->count==2 && out->events[1].kind==Up && !out->events[1].fromMacro);
    assert(out->events[1].x==out->events[0].x && out->events[1].gesture==42);
    out.withdraw=NO;
    assert([engine play:macro times:0 at:3]);
    [engine advanceAt:3 portraitSize:portrait];
    out.reject=YES;
    assert([engine advanceAt:3.125 portraitSize:portrait]==IMMacroInterrupted);
    assert(out->count==4 && out->events[3].kind==Up);
    out.reject=NO;
    assert([engine play:macro times:0 at:4]);
    [engine advanceAt:4 portraitSize:portrait];
    assert([engine advanceAt:5 portraitSize:portrait]==IMMacroInterrupted);
    assert(out->count==6 && out->events[5].kind==Up);
}

static void testKeyRelease(void){
    TestOutput *out=[TestOutput new];
    IMMacroExecution *engine=[[IMMacroExecution alloc] initWithOutput:out];
    assert([engine startRecordingAtQuarter:0 includeKeys:YES]);
    Event held={.kind=KeyboardState,.submit=1};
    ipbKeyboardSet(&held.keyboardState,4,true);
    [engine captureAcceptedEvent:held];
    assert(![engine finishRecording]); // incomplete draft discarded
    assert([engine startRecordingAtQuarter:0 includeKeys:YES]);
    [engine captureAcceptedEvent:held];
    [engine captureAcceptedEvent:(Event){.kind=KeyboardState,.submit=1.5}];
    IMActionMacro *keys=[engine finishRecording];
    assert(keys.containsKeys && [engine play:keys times:0 at:1]);
    [engine advanceAt:1 portraitSize:portrait];
    [engine stopAt:1.01];
    assert(out->count==2 && isEnd(out->events[1]) && !out->events[1].fromMacro);
}
static void testIndependentOutputs(void){
    TestOutput *left=[TestOutput new],*right=[TestOutput new];
    IMMacroExecution *a=[[IMMacroExecution alloc] initWithOutput:left];
    IMMacroExecution *b=[[IMMacroExecution alloc] initWithOutput:right];
    IMActionMacro *wheel=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:NO];
    Event step={.kind=ScrollPrecise,.mode=Scroll,.pointerValid=YES,.pointerX=.3,.pointerY=.6,
        .scroll={.starts=YES,.phase=1},.submit=2};
    [wheel capture:step];
    step.scroll=(ScrollReport){.phase=2,.rawY=3,.accelY=3};
    step.submit=2.01; [wheel capture:step];
    step.submit=2.02; [wheel capture:step];
    [wheel capture:(Event){.kind=ScrollEnd,.mode=Scroll,.scroll={.ends=YES,.phase=4},.submit=2.3}];
    assert([a play:wheel times:0 at:0] && [b play:wheel times:0 at:0]);
    right.macroOutputBusy=YES;
    for(int i=0;i<3;i++){
        [a advanceAt:i*.04 portraitSize:portrait];
        [b advanceAt:i*.04 portraitSize:portrait];
    }
    [a stopAt:.1];
    assert(left->count==4 && left->events[1].scroll.rawY==3 && left->events[2].scroll.rawY==3);
    assert(left->events[3].kind==ScrollEnd && left->events[3].scroll.phase==4);
    assert(!left->events[3].pointerValid && !left->events[3].fromMacro);
    assert(!right->count && !a.playing && b.playing);
    right.macroOutputBusy=NO;
    [b advanceAt:.12 portraitSize:portrait];
    assert(right->count==1 && right->events[0].scroll.starts);
    [b stopAt:.13];
    assert(right->count==2 && isEnd(right->events[1]) && left->count==4);
}

int main(void){ @autoreleasepool {
    testScheduling(); testInterruptions(); testKeyRelease(); testIndependentOutputs();
    puts("Macro execution: isolated recording, loops, offsets, backpressure, withdrawal, failure and releases passed");
    return 0;
}}
