// Includes code adapted from ipb 0.6.0 (MIT). See Engine/LICENSE-ipb.
// Single consumer shared by touch, scrolling, device buttons and keyboard.
// A key chord keeps its dispatch group reservation through asynchronous steps.
static void drainInput(void);
static void finishKey(void){
    dispatch_async(mirror.input.queue,^{
        drainInput();
        dispatch_group_leave(mirror.input.group);
    });
}

static int flushInput(void){
    return sendBounded(&mirror.input.reports,^{ return MirrorBarrier(mirror.input.handle); });
}

#include "KeyboardSender.inc"

// Hardware keys and media handoff both use ButtonController. The worker
// holds the same sender reservation from down through the final barrier.
static int tapDeviceButton(Kind kind){
    NSInteger page=kind==KeyRecents?0xff01:MirrorConsumerPage;
    NSInteger usage;
    switch(kind){
        case KeyHome: usage=0x40; break;
        case KeyRecents: usage=0x10; break;
        case KeyVolumeUp: usage=MirrorVolumeUp; break;
        case KeyVolumeDown: usage=MirrorVolumeDown; break;
        case KeyLock: usage=0x30; break;
        default: return -1;
    }
    return sendBounded(&mirror.input.buttons,^{ return MirrorTapButton(mirror.input.handle,page,usage); });
}

// The numeric keypad uses the keyboard service, not a physical button.
static void keyStep(Event event,unsigned step){
    if(!step && (event.generation!=atomic_load(&mirror.input.generation) ||
                 event.keyboardEpoch!=atomic_load(&mirror.input.keyboardEpoch))){
        finishKey();
        return;
    }
    int code=step==2?flushInput():sendReportBounded(keyboardReport(&event.keyboardUsage,step==0?1:0));
    if(code || step==2){
        if(code==IPB_BOUNDED_TIMEOUT && step==2) LOGE("shortcut flush timed out");
        else if(code) inputError(@"shortcut sender failed");
        finishKey();
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(step==0?MirrorPressMS:MirrorReleaseMS)*NSEC_PER_MSEC),mirror.input.queue,^{
        keyStep(event,step+1);
    });
}

static void sendGesture(GestureState *state,Event event){
    BOOL scrolling=isScroll(event.kind);
    BOOL starts=scrolling?event.scroll.starts:event.kind==Down;
    BOOL ends=isEnd(event);
    if(starts){
        if(state->pressed){ inputError(@"gesture already active"); return; }
        *state=(GestureState){.pressed=YES,.gesture=event.gesture,.generation=event.generation,.mode=event.mode};
    }else if(!state->pressed || state->gesture!=event.gesture || state->mode!=event.mode){
        inputError(@"gesture continuation without matching start");
        return;
    }
    double received=nowSec();
    // Moving the absolute pointer selects the scroll target. Never scroll
    // when placement failed, even if a previous pointer position is valid.
    if(scrolling && event.pointerValid &&
       (starts || fabs(event.pointerX-state->pointerX)>.001 || fabs(event.pointerY-state->pointerY)>.001)){
        if(sendReportBounded(pointerReport(event.pointerX,event.pointerY))){
            inputError(@"scroll target unavailable");
            return;
        }
        state->pointerX=event.pointerX;
        state->pointerY=event.pointerY;
    }
    ScrollReport s=event.scroll;
    MirrorInputReport report=scrolling?scrollReport(s.rawX,s.rawY,s.phase,s.momentum,s.accelX,s.accelY)
        :touchReport(event.x,event.y,!ends,state->mode==BottomEdge?event.edgeQuarter:-1);
    int code=sendReportBounded(report);
    double sent=nowSec(),flushed=0;
    if(code) inputError(@"HID report sender failed");
    else if(ends && event.generation==atomic_load(&mirror.input.generation)){
        state->pressed=NO;
        code=flushInput();
        flushed=nowSec();
        // A slow flush alone cannot strand a contact or prove disconnect.
        if(code==IPB_BOUNDED_TIMEOUT) LOGE("UHID flush timed out");
        else if(code) inputError(@"UHID barrier failed");
    }
    if(atomic_load(&mirror.trace.enabled)){
        pthread_mutex_lock(&mirror.input.lock);
        measure(&mirror.trace.samples.queued,received-event.submit);
        measure(&mirror.trace.samples.send,sent-received);
        if(flushed) measure(&mirror.trace.samples.barrier,flushed-sent);
        pthread_mutex_unlock(&mirror.input.lock);
    }
}

static void drainInput(void){
    GestureState *active=&mirror.input.sending;
    for(;;){ @autoreleasepool {
        InputJob job={0};
        pthread_mutex_lock(&mirror.input.lock);
        bool next=inputAdvance(&mirror.input.events,&job);
        pthread_mutex_unlock(&mirror.input.lock);
        if(!next) return;
        Event event=job.event;
        uint64_t generation=atomic_load(&mirror.input.generation);
        if(active->generation!=generation) active->pressed=NO;
        if((event.generation!=generation || atomic_load(&mirror.failure)) && !isEnd(event)) continue;
        if(event.kind<KeyHome){ sendGesture(active,event); continue; }
        if(active->pressed){ inputError(@"shortcut reached active touch"); continue; }
        if(event.kind<KeyKeyboard){
            if(event.generation==atomic_load(&mirror.input.generation) && tapDeviceButton(event.kind))
                inputError(@"device button sender failed");
            continue;
        }
        dispatch_group_enter(mirror.input.group);
        if(event.kind>=KeyboardState) beginKeyboard(event,job.text);
        else keyStep(event,0);
        return;
    }}
}

static BOOL enqueueInput(Event event,NSData *text){
    NSCAssert(NSThread.isMainThread,@"producer must run on main thread");
    pthread_mutex_lock(&mirror.input.lock);
    if(mirror.input.stopping || ((event.generation!=atomic_load(&mirror.input.generation) || atomic_load(&mirror.failure)) && !isEnd(event))){
        pthread_mutex_unlock(&mirror.input.lock);
        return NO;
    }
    Admission status=inputPush(&mirror.input.events,event,text,MirrorDevicePayloadLimit);
    if(status==InputAccepted && !mirror.input.events.running){
        mirror.input.events.running=true;
        dispatch_group_async(mirror.input.group,mirror.input.queue,^{ drainInput(); });
    }
    pthread_mutex_unlock(&mirror.input.lock);
    if(status==InputFull){
        NSLog(@"Mirror input queue full during transition=%d",mirror.route.inputPaused);
        inputError(@"pending input queue overloaded");
    }
    if(status==InputTextFull) NSBeep();
    return status==InputAccepted;
}

// Only live mirror input passes this boundary. A manual action takes over
// after the replay's final UP. Replay never feeds back into the recorder.
static void submitEvent(Event event,NSData *text){
    IMMacroController *macros=mirror.input.macros;
    if(macros.playing) [macros interrupt];
    if(enqueueInput(event,text) && !text && macros.recording) [macros.recording capture:event];
}

static void submit(Kind kind,uint64_t gesture,uint64_t generation,double x,double y,double submitted){
    submitEvent((Event){.generation=generation,.gesture=gesture,.kind=kind,.x=x,.y=y,.submit=submitted,
        .mode=kind<=Up?mirror.input.pointer.mode:Touch,.edgeQuarter=mirror.input.pointer.edgeQuarter},nil);
}
