// Adapted from ipb 0.6.0. See LICENSE-ipb.
#define SendDeadlineSeconds 2.0
static void inputError(NSString *reason){
    atomic_fetch_add(&mirror.input.generation,1);
    fail(MirrorControlFailed,[reason stringByAppendingString:@"; gesture abandoned; device release is NOT guaranteed after disconnect/failure"]);
}
// Apple's HID senders are synchronous and cannot be cancelled. On a connection that has gone
// invalid they block for hundreds of milliseconds to seconds -- measured 744 ms to 2846 ms, against
// a 3.5-5.3 ms healthy median. The bounded sender runs the call off the input queue, but retains
// ownership of its connection until the abandoned call really returns; no later call can overlap it.
// Expiry is a send failure, never a retry: nothing is re-sent.
static int sendBounded(ipb_bounded_sender *sender,int (^call)(void)){
    bool started=false;
    int result=ipb_bounded_call(sender,
        ipb_bounded_now_ns()+(uint64_t)(SendDeadlineSeconds*NSEC_PER_SEC),call,&started);
    if(result==IPB_BOUNDED_TIMEOUT && started) atomic_fetch_add(&mirror.input.abandoned,1);
    return result;
}
static int sendReportBounded(MirrorInputReport report){
    return sendBounded(&mirror.input.reports,^{ return MirrorSendReport(mirror.input.handle,report.data,mirror.input.displayID); });
}

#include "InputSender.inc"

static void releaseScroll(double submitted){
    MirrorScrollState *scroll=&mirror.input.scroll;
    [scroll->timer invalidate]; scroll->timer=nil;
    scroll->motion=(WheelMotion){0};
    scroll->momentumAllowed=NO;
    if(!scroll->active) return;
    ScrollReport end={.ends=YES};
    if(scroll->momentum) end.momentum=4;
    else if(scroll->precise) end.phase=4;

    submitEvent((Event){.generation=scroll->generation,.gesture=scroll->gesture,
        .kind=ScrollEnd,.submit=submitted,.mode=Scroll,.scroll=end},nil);
    scroll->active=NO; // end is queued before another producer can take ownership
}
static void releaseMouse(double submitted){
    MirrorPointerState *pointer=&mirror.input.pointer;
    if(!pointer->pressed) return;
    [pointer->timer invalidate]; pointer->timer=nil; pointer->wheelDragging=NO;
    pointer->pressed=NO;
    submit(Up,mirror.input.gesture,pointer->generation,pointer->x,pointer->y,submitted);
}
static void releaseKeyboard(BOOL invalidate){
    if(invalidate) atomic_fetch_add(&mirror.input.keyboardEpoch,1);
    memset(&mirror.input.held,0,sizeof mirror.input.held);
    if(!mirror.input.keyboardTouched) return;
    mirror.input.keyboardTouched=NO;
    submitEvent((Event){.kind=KeyboardState,.generation=atomic_load(&mirror.input.generation),
        .keyboardEpoch=atomic_load(&mirror.input.keyboardEpoch),.submit=nowSec()},nil);
}
static void releaseAllInput(void){
    [mirror.input.macros interrupt];
    double time=nowSec();
    releaseMouse(time);
    releaseScroll(time);
    releaseKeyboard(YES);
}
