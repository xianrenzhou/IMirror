// Adapted from ipb 0.6.0. See LICENSE-ipb.
#import "InputSender.h"
#import "Reports.h"
#import "../Session/Clock.h"
#import "../Localization.h"
#import <AppKit/AppKit.h>
#include <unistd.h>
#define LOGE(...) do{ fprintf(stderr, "ipb-mirror: " __VA_ARGS__); fprintf(stderr,"\n"); }while(0)

double mirrorInputNow(const MirrorInputState *input){
    // Setup can fail before any input services have been attached.
    return input->services.time ? input->services.time() : nowSec();
}

void mirrorStartInput(MirrorInputState *input,MirrorInputServices services){
    input->services=services;
    input->queue=dispatch_queue_create("ipb.mirror.input",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    input->group=dispatch_group_create();
    ipb_bounded_sender_init(&input->reports);
    ipb_bounded_sender_init(&input->buttons);
    input->sendersInitialized=YES;
}

bool mirrorInputStopping(MirrorInputState *input){
    pthread_mutex_lock(&input->lock);
    BOOL stopping=input->stopping;
    pthread_mutex_unlock(&input->lock);
    return stopping;
}

bool mirrorDrainInput(MirrorInputState *input,uint64_t deadline){
    // Clipboard publication completes on main. Service it while draining, or
    // the serial worker can wait forever for the last key's completion.
    while(input->group && dispatch_group_wait(input->group,DISPATCH_TIME_NOW) && ipb_bounded_now_ns()<deadline)
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    bool idle=!input->group || !dispatch_group_wait(input->group,DISPATCH_TIME_NOW);
    pthread_mutex_lock(&input->lock);
    input->stopping=YES;
    pthread_mutex_unlock(&input->lock);
    return idle;
}

bool mirrorCloseInput(MirrorInputState *input,uint64_t deadline){
    if(!input->sendersInitialized) return true;
    bool reports=ipb_bounded_sender_close(&input->reports,deadline);
    bool buttons=ipb_bounded_sender_close(&input->buttons,deadline);
    return reports && buttons;
}

void mirrorInputExtendDeadline(MirrorInputState *input,uint64_t durationNS){
    if(input->sendersInitialized)
        atomic_store(&input->reports.handoffUntil,ipb_bounded_now_ns()+durationNS);
}

void mirrorInputCollectTiming(MirrorInputState *input,MirrorTimingSamples *samples){
    pthread_mutex_lock(&input->lock);
    samples->queued=input->queued;
    samples->send=input->send;
    samples->barrier=input->barrier;
    input->queued=(Timing){0};
    input->send=(Timing){0};
    input->barrier=(Timing){0};
    pthread_mutex_unlock(&input->lock);
}

static void inputError(MirrorInputState *input,NSString *reason){
    atomic_fetch_add(&input->generation,1);
    input->services.reportError([reason stringByAppendingString:@"; gesture abandoned; device release is NOT guaranteed after disconnect/failure"]);
}
// Apple's HID senders are synchronous and cannot be cancelled. On a connection that has gone
// invalid they block for hundreds of milliseconds to seconds -- measured 744 ms to 2846 ms, against
// a 3.5-5.3 ms healthy median. The bounded sender runs the call off the input queue, but retains
// ownership of its connection until the abandoned call really returns; no later call can overlap it.
// Expiry is a send failure, never a retry: nothing is re-sent.
int mirrorSendBounded(MirrorInputState *input,ipb_bounded_sender *sender,int (^call)(void)){
    bool started=false;
    int result=ipb_bounded_call(sender,
        ipb_bounded_now_ns()+(uint64_t)(SendDeadlineSeconds*NSEC_PER_SEC),call,&started);
    if(result==IPB_BOUNDED_TIMEOUT && started) atomic_fetch_add(&input->abandoned,1);
    return result;
}
static int sendReportBounded(MirrorInputState *input,MirrorInputReport report){
    return mirrorSendBounded(input,&input->reports,^{ return MirrorSendReport(input->handle,report.data,input->displayID); });
}

// Includes code adapted from ipb 0.6.0 (MIT). See Engine/LICENSE-ipb.
// Single consumer shared by touch, scrolling, device buttons and keyboard.
// A key chord keeps its dispatch group reservation through asynchronous steps.
static void drainInput(MirrorInputState *input);
static void finishKey(MirrorInputState *input){
    dispatch_async(input->queue,^{
        drainInput(input);
        dispatch_group_leave(input->group);
    });
}

static int flushInput(MirrorInputState *input){
    return mirrorSendBounded(input,&input->reports,^{ return MirrorBarrier(input->handle); });
}

// Includes code adapted from ipb 0.6.0 (MIT). See Engine/LICENSE-ipb.
// A keyboard operation owns the serial input worker until its barrier and
// any clipboard exchange have finished. Only value snapshots cross queues.
static int sendKeyboardState(MirrorInputState *input,IPBKeyboardState state){
    uint32_t usages[232];
    unsigned count=ipbKeyboardUsages(state,usages);
    return sendReportBounded(input,keyboardReport(usages,count));
}

static int64_t clipboardChangeCount(MirrorInputState *input,NSString **error){
    NSDictionary *info=[input->services.commands control:@[@"device",@"pasteboard",@"info"] failure:error];
    id count=info[@"changeCount"];
    if(![count isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)count)==CFBooleanGetTypeID() || [count longLongValue]<0){
        if(!*error) *error=@"device clipboard has no valid change count";
        return -1;
    }
    return [count longLongValue];
}

static void publishClipboard(MirrorInputState *input,Event event,NSString *text,NSString *error,BOOL unchanged){
    if(event.keyboardEpoch!=atomic_load(&input->keyboardEpoch)) return;
    if(unchanged){
        NSBeep();
        input->services.notice(@"clipboard",event.kind==CutText?MirrorText(@"Couldn’t cut text"):MirrorText(@"Couldn’t copy text"));
        return;
    }
    if(error){ input->services.reportError(error); return; }
    NSPasteboard *board=NSPasteboard.generalPasteboard;
    if(board.changeCount!=event.hostClipboardCount){
        // Universal Clipboard can already have installed exactly this text.
        if(!text || ![[board stringForType:NSPasteboardTypeString] isEqualToString:text]){
            input->services.notice(@"clipboard",MirrorText(@"Kept newer text on the Mac clipboard"));
            return;
        }
    }else{
        if(!text) return;
        [board clearContents];
        if(![board setString:text forType:NSPasteboardTypeString]){
            input->services.reportError(@"could not write Mac text clipboard");
            return;
        }
    }
    input->services.notice(event.kind==CutText?@"scissors":@"doc.on.doc",event.kind==CutText?MirrorText(@"Cut to Mac"):MirrorText(@"Copied to Mac"));
}

static void copyClipboardResult(MirrorInputState *input,Event event,int64_t before){
    dispatch_group_async(input->services.commandGroup,input->services.commandQueue,^{ @autoreleasepool {
        NSString *error=nil;
        NSData *data=nil;
        BOOL unchanged=NO;
        double deadline=nowSec()+1;
        while(event.keyboardEpoch==atomic_load(&input->keyboardEpoch)){
            int64_t count=clipboardChangeCount(input,&error);
            if(error) break;
            if(count!=before){
                data=[input->services.commands clipboard:@[@"device",@"pasteboard",@"paste"] input:nil failure:&error];
                break;
            }
            if(nowSec()>=deadline){ unchanged=YES; break; }
            usleep(50000);
        }
        NSString *text=data?[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]:nil;
        if(data && !text) error=@"invalid UTF-8 from device clipboard";
        dispatch_async(dispatch_get_main_queue(),^{
            publishClipboard(input,event,text,error,unchanged);
            finishKey(input);
        });
    }});
}

static void keyboardStep(MirrorInputState *input,Event event,unsigned step,int64_t before){
    BOOL stateEvent=event.kind==KeyboardState;
    BOOL repeat=stateEvent && event.keyboardUsage!=0;
    unsigned barrierStep=stateEvent?(repeat?2:1):4;
    BOOL interrupted=event.keyboardEpoch!=atomic_load(&input->keyboardEpoch) || event.generation!=atomic_load(&input->generation);
    if(interrupted && !isEnd(event)){
        // A chord may already have reached the device. Always release it.
        int code=sendKeyboardState(input,(IPBKeyboardState){0});
        if(!code) code=flushInput(input);
        if(code) inputError(input,@"keyboard release failed");
        finishKey(input);
        return;
    }
    BOOL tracing=stateEvent && (input->services.tracing && atomic_load(input->services.tracing));
    double start=tracing?nowSec():0;
    int code;
    if(step==barrierStep) code=flushInput(input);
    else {
        IPBKeyboardState held={0};
        if(stateEvent){
            held=event.keyboardState;
            if(repeat && step==0) ipbKeyboardSet(&held,event.keyboardUsage,false);
        }else if(event.kind==NextDeviceInputSource) held=ipbInputSourceStep(step);
        else {
            uint32_t key=event.kind==PasteText?0x19:event.kind==CutText?0x1b:0x06;
            if(step<2) ipbKeyboardSet(&held,0xe3,true);
            if(step==1 || step==2) ipbKeyboardSet(&held,key,true);
        }
        code=sendKeyboardState(input,held);
    }
    if(tracing){
        double end=nowSec();
        pthread_mutex_lock(&input->lock);
        if(!step) measure(&input->queued,start-event.submit);
        measure(step==barrierStep?&input->barrier:&input->send,end-start);
        pthread_mutex_unlock(&input->lock);
    }
    if(code){
        inputError(input,@"keyboard/clipboard sender failed; input is not replayed");
        finishKey(input);
    }else if(step==barrierStep){
        if(event.kind==CopyText || event.kind==CutText) copyClipboardResult(input,event,before);
        else finishKey(input);
    }else{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,stateEvent?0:20*NSEC_PER_MSEC),input->queue,^{
            keyboardStep(input,event,step+1,before);
        });
    }
}

static void transferClipboard(MirrorInputState *input,Event event,NSData *text){
    dispatch_group_async(input->services.commandGroup,input->services.commandQueue,^{ @autoreleasepool {
        NSString *error=nil;
        int64_t before=-1;
        if(event.keyboardEpoch==atomic_load(&input->keyboardEpoch)){
            if(event.kind==PasteText)
                (void)[input->services.commands clipboard:@[@"device",@"pasteboard",@"copy"] input:text failure:&error];
            else before=clipboardChangeCount(input,&error);
        }
        dispatch_async(input->queue,^{
            if(event.keyboardEpoch!=atomic_load(&input->keyboardEpoch)) finishKey(input);
            else if(error){ input->services.reportError(error); finishKey(input); }
            else keyboardStep(input,event,0,before);
        });
    }});
}

static void beginKeyboard(MirrorInputState *input,Event event,NSData *text){
    if(event.kind==KeyboardState || event.kind==NextDeviceInputSource){ keyboardStep(input,event,0,-1); return; }
    if(event.keyboardEpoch!=atomic_load(&input->keyboardEpoch)){ finishKey(input); return; }
    if(!event.pasteFromHost){ transferClipboard(input,event,text); return; }
    // This read must see a preceding Copy published on the main thread.
    dispatch_async(dispatch_get_main_queue(),^{
        if(event.keyboardEpoch!=atomic_load(&input->keyboardEpoch)){ finishKey(input); return; }
        NSData *payload=[[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString] dataUsingEncoding:NSUTF8StringEncoding];
        pthread_mutex_lock(&input->lock);
        BOOL admitted=inputReservePaste(&input->events,payload.length,MirrorDevicePayloadLimit);
        pthread_mutex_unlock(&input->lock);
        if(admitted) transferClipboard(input,event,payload);
        else{
            NSBeep();
            input->services.notice(@"clipboard",MirrorText(@"No text to paste (2 MiB limit)"));
            finishKey(input);
        }
    });
}


// Hardware keys and media handoff both use ButtonController. The worker
// holds the same sender reservation from down through the final barrier.
static int tapDeviceButton(MirrorInputState *input,Kind kind){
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
    return mirrorSendBounded(input,&input->buttons,^{ return MirrorTapButton(input->handle,page,usage); });
}

// The numeric keypad uses the keyboard service, not a physical button.
static void keyStep(MirrorInputState *input,Event event,unsigned step){
    if(!step && (event.generation!=atomic_load(&input->generation) ||
                 event.keyboardEpoch!=atomic_load(&input->keyboardEpoch))){
        finishKey(input);
        return;
    }
    int code=step==2?flushInput(input):sendReportBounded(input,keyboardReport(&event.keyboardUsage,step==0?1:0));
    if(code || step==2){
        if(code==IPB_BOUNDED_TIMEOUT && step==2) LOGE("shortcut flush timed out");
        else if(code) inputError(input,@"shortcut sender failed");
        finishKey(input);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(step==0?MirrorPressMS:MirrorReleaseMS)*NSEC_PER_MSEC),input->queue,^{
        keyStep(input,event,step+1);
    });
}

static void sendGesture(MirrorInputState *input,GestureState *state,Event event){
    BOOL scrolling=isScroll(event.kind);
    BOOL starts=scrolling?event.scroll.starts:event.kind==Down;
    BOOL ends=isEnd(event);
    if(starts){
        if(state->pressed){ inputError(input,@"gesture already active"); return; }
        *state=(GestureState){.pressed=YES,.gesture=event.gesture,.generation=event.generation,.mode=event.mode};
    }else if(!state->pressed || state->gesture!=event.gesture || state->mode!=event.mode){
        inputError(input,@"gesture continuation without matching start");
        return;
    }
    double received=nowSec();
    // Moving the absolute pointer selects the scroll target. Never scroll
    // when placement failed, even if a previous pointer position is valid.
    if(scrolling && event.pointerValid &&
       (starts || fabs(event.pointerX-state->pointerX)>.001 || fabs(event.pointerY-state->pointerY)>.001)){
        if(sendReportBounded(input,pointerReport(event.pointerX,event.pointerY))){
            inputError(input,@"scroll target unavailable");
            return;
        }
        state->pointerX=event.pointerX;
        state->pointerY=event.pointerY;
    }
    ScrollReport s=event.scroll;
    MirrorInputReport report=scrolling?scrollReport(s.rawX,s.rawY,s.phase,s.momentum,s.accelX,s.accelY)
        :touchReport(event.x,event.y,!ends,state->mode==BottomEdge?event.edgeQuarter:-1);
    int code=sendReportBounded(input,report);
    double sent=nowSec(),flushed=0;
    if(code) inputError(input,@"HID report sender failed");
    else if(ends && event.generation==atomic_load(&input->generation)){
        state->pressed=NO;
        code=flushInput(input);
        flushed=nowSec();
        // A slow flush alone cannot strand a contact or prove disconnect.
        if(code==IPB_BOUNDED_TIMEOUT) LOGE("UHID flush timed out");
        else if(code) inputError(input,@"UHID barrier failed");
    }
    if((input->services.tracing && atomic_load(input->services.tracing))){
        pthread_mutex_lock(&input->lock);
        measure(&input->queued,received-event.submit);
        measure(&input->send,sent-received);
        if(flushed) measure(&input->barrier,flushed-sent);
        pthread_mutex_unlock(&input->lock);
    }
}

static void drainInput(MirrorInputState *input){
    GestureState *active=&input->sending;
    for(;;){ @autoreleasepool {
        InputJob job={0};
        pthread_mutex_lock(&input->lock);
        bool next=inputAdvance(&input->events,&job);
        pthread_mutex_unlock(&input->lock);
        if(!next) return;
        Event event=job.event;
        uint64_t generation=atomic_load(&input->generation);
        if(active->generation!=generation) active->pressed=NO;
        if((event.generation!=generation || atomic_load(input->services.failure)) && !isEnd(event)) continue;
        if(event.kind<KeyHome){ sendGesture(input,active,event); continue; }
        if(active->pressed){ inputError(input,@"shortcut reached active touch"); continue; }
        if(event.kind<KeyKeyboard){
            if(event.generation==atomic_load(&input->generation) && tapDeviceButton(input,event.kind))
                inputError(input,@"device button sender failed");
            continue;
        }
        dispatch_group_enter(input->group);
        if(event.kind>=KeyboardState) beginKeyboard(input,event,job.text);
        else keyStep(input,event,0);
        return;
    }}
}

BOOL mirrorEnqueueInput(MirrorInputState *input,Event event,NSData *text){
    NSCAssert(NSThread.isMainThread,@"producer must run on main thread");
    pthread_mutex_lock(&input->lock);
    if(!input->services.failure || input->stopping || ((event.generation!=atomic_load(&input->generation) || atomic_load(input->services.failure)) && !isEnd(event))){
        pthread_mutex_unlock(&input->lock);
        return NO;
    }
    Admission status=inputPush(&input->events,event,text,MirrorDevicePayloadLimit);
    if(status==InputAccepted && !input->events.running){
        input->events.running=true;
        dispatch_group_async(input->group,input->queue,^{ drainInput(input); });
    }
    pthread_mutex_unlock(&input->lock);
    if(status==InputFull){
        NSLog(@"Mirror input queue full");
        inputError(input,@"pending input queue overloaded");
    }
    if(status==InputTextFull) NSBeep();
    return status==InputAccepted;
}


BOOL mirrorInputBusy(MirrorInputState *input){
    pthread_mutex_lock(&input->lock);
    BOOL busy=input->events.running;
    pthread_mutex_unlock(&input->lock);
    return busy;
}

BOOL mirrorInputWithdrawMacro(MirrorInputState *input){
    pthread_mutex_lock(&input->lock);
    BOOL withdrawn=inputWithdrawMacro(&input->events);
    pthread_mutex_unlock(&input->lock);
    return withdrawn;
}
