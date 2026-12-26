// Adapted from ipb 0.6.0. See LICENSE-ipb.
#import "InputLifecycle.h"
#import "MacroController.h"

// Only live mirror input passes this boundary. A manual action takes over
// after the replay's final UP. Replay never feeds back into the recorder.
void mirrorSubmitEvent(MirrorInputState *input,Event event,NSData *text){
    IMMacroController *macros=input->macros;
    if(macros.playing) [macros interrupt];
    if(mirrorEnqueueInput(input,event,text) && !text) [macros captureAcceptedEvent:event];
}

void mirrorSubmit(MirrorInputState *input,Kind kind,uint64_t gesture,uint64_t generation,double x,double y,double submitted){
    mirrorSubmitEvent(input,(Event){.generation=generation,.gesture=gesture,.kind=kind,.x=x,.y=y,.submit=submitted,
        .mode=kind<=Up?input->pointer.mode:Touch,.edgeQuarter=input->pointer.edgeQuarter},nil);
}
void mirrorReleaseScroll(MirrorInputState *input,double submitted){
    MirrorScrollState *scroll=&input->scroll;
    [scroll->timer invalidate]; scroll->timer=nil;
    scroll->motion=(WheelMotion){0};
    scroll->momentumAllowed=NO;
    if(!scroll->active) return;
    ScrollReport end={.ends=YES};
    if(scroll->momentum) end.momentum=4;
    else if(scroll->precise) end.phase=4;

    mirrorSubmitEvent(input,(Event){.generation=scroll->generation,.gesture=scroll->gesture,
        .kind=ScrollEnd,.submit=submitted,.mode=Scroll,.scroll=end},nil);
    scroll->active=NO; // end is queued before another producer can take ownership
}
void mirrorReleaseMouse(MirrorInputState *input,double submitted){
    MirrorPointerState *pointer=&input->pointer;
    if(!pointer->pressed) return;
    [pointer->timer invalidate]; pointer->timer=nil; pointer->wheelDragging=NO;
    pointer->pressed=NO;
    mirrorSubmit(input,Up,input->gesture,pointer->generation,pointer->x,pointer->y,submitted);
}
void mirrorReleaseKeyboard(MirrorInputState *input,BOOL invalidate){
    if(invalidate) atomic_fetch_add(&input->keyboardEpoch,1);
    memset(&input->held,0,sizeof input->held);
    if(!input->keyboardTouched) return;
    input->keyboardTouched=NO;
    mirrorSubmitEvent(input,(Event){.kind=KeyboardState,.generation=atomic_load(&input->generation),
        .keyboardEpoch=atomic_load(&input->keyboardEpoch),.submit=mirrorInputNow(input)},nil);
}
void mirrorReleaseAll(MirrorInputState *input){
    [input->macros interrupt];
    double time=mirrorInputNow(input);
    mirrorReleaseMouse(input,time);
    mirrorReleaseScroll(input,time);
    mirrorReleaseKeyboard(input,YES);
}

void mirrorReleaseTransitionGestures(MirrorInputState *input){
    if(input->scroll.timer) mirrorReleaseScroll(input,mirrorInputNow(input));
    if(input->pointer.wheelDragging) mirrorReleaseMouse(input,mirrorInputNow(input));
}
