// Run the real asynchronous pipeline against a fake HID endpoint.
#import "../Engine/Input/InputLifecycle.h"
#import "../Engine/Session/Clock.h"
#include <unistd.h>
static MirrorInputState input={.lock=PTHREAD_MUTEX_INITIALIZER,.generation=1,.keyboardEpoch=1};
static atomic_int failure;
static void onFailure(NSString *reason){ atomic_store(&failure,1); }
static void submitEvent(Event event,NSData *text){ assert(mirrorEnqueueInput(&input,event,text)); }
static void submit(Kind kind,uint64_t gesture,uint64_t generation,double x,double y,double time){
    submitEvent((Event){.generation=generation,.gesture=gesture,.kind=kind,.x=x,.y=y,.submit=time},nil);
}
#include <assert.h>

static char trace[80];
static unsigned count;
static bool rejectPointer;
static void mark(char c){
    assert(count+1<sizeof trace);
    trace[count++]=c;
    trace[count]=0;
}
int MirrorSendReport(const void *p,const uint8_t *d,uint32_t display){
    switch(d[0]){
        case 9: mark(d[3]?'T':'U'); break;
        case 19: mark('P'); return rejectPointer?-1:0;
        case 7: mark(d[1]==4?'E':'S'); break;
        case 1: mark(d[1]?'K':'R'); break;
        default: abort();
    }
    return 0;
}
int MirrorBarrier(const void *p){ mark('|'); return 0; }
int MirrorTapButton(const void *p,NSInteger page,NSInteger usage){
    assert(page==0xc && usage==0x40);
    mark('H');
    return 0;
}
int32_t MirrorSetDeviceMediaMute(const void *p,int32_t v,double t,int32_t (*allowed)(double)){abort();}
static void checkTrace(const char *expected){
    assert(!dispatch_group_wait(input.group,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC)));
    if(strcmp(trace,expected)) fprintf(stderr,"expected %s, got %s\n",expected,trace);
    assert(!strcmp(trace,expected));
    count=0;
}
int main(void){ @autoreleasepool {
    // Early negotiation failures run teardown before sender initialization.
    MirrorInputState unbound={.lock=PTHREAD_MUTEX_INITIALIZER};
    assert(mirrorInputNow(&unbound)>0);
    mirrorReleaseAll(&unbound);
    assert(!mirrorEnqueueInput(&unbound,(Event){.kind=KeyHome},nil));
    assert(mirrorDrainInput(&unbound,0) && mirrorCloseInput(&unbound,0));
    assert(!count && !failure);
    static atomic_bool tracing=true;
    mirrorStartInput(&input,(MirrorInputServices){.failure=&failure,.reportError=onFailure,.tracing=&tracing});
    uint64_t generation=atomic_load(&input.generation);
    submit(Down,1,generation,.1,.2,nowSec());
    submit(Move,1,generation,.2,.3,nowSec());
    submit(Up,1,generation,.2,.3,nowSec());
    submit(KeyHome,0,generation,0,0,nowSec());
    Event key={.kind=KeyboardState,.generation=generation,.keyboardEpoch=atomic_load(&input.keyboardEpoch)};
    ipbKeyboardSet(&key.keyboardState,4,true);
    submitEvent(key,nil);
    key.keyboardUsage=4;
    submitEvent(key,nil);
    key.keyboardUsage=0;
    ipbKeyboardSet(&key.keyboardState,4,false);
    submitEvent(key,nil);
    checkTrace("TTU|HK|RK|R|");
    MirrorTimingSamples samples={.busy=12};
    mirrorInputCollectTiming(&input,&samples);
    assert(samples.send.count && samples.queued.count && samples.barrier.count && samples.busy==12);
    mirrorInputCollectTiming(&input,&samples);
    assert(!samples.send.count && !samples.queued.count && !samples.barrier.count && samples.busy==12);
    Event wheel={.kind=ScrollPrecise,.mode=Scroll,.generation=generation,.gesture=2,
        .pointerValid=YES,.pointerX=.3,.pointerY=.2,.scroll={.starts=YES,.phase=1}};
    submitEvent(wheel,nil);
    wheel.scroll=(ScrollReport){.phase=2};
    submitEvent(wheel,nil);
    wheel.pointerX=.5;
    submitEvent(wheel,nil);
    wheel.scroll=(ScrollReport){.phase=4,.ends=YES};
    submitEvent(wheel,nil);
    checkTrace("PSSPSE|");
    assert(!failure);
    dispatch_suspend(input.queue);
    submit(Down,3,generation,.1,.2,nowSec());
    for(int i=0;i<2000;i++) submit(Move,3,generation,i/2000.,.2,nowSec());
    submit(Up,3,generation,1,.2,nowSec());
    dispatch_resume(input.queue);
    checkTrace("TTTTTTTTU|");
    assert(!failure && !input.sending.pressed);
    // Reproduce a link change in the middle of an uncancellable send.
    ipb_bounded_sender *reports=&input.reports;
    __block int calls=0;
    bool started=false;
    int code=ipb_bounded_call(reports,ipb_bounded_now_ns()+100*NSEC_PER_MSEC,^{
        calls++;
        atomic_store(&reports->handoffUntil,ipb_bounded_now_ns()+NSEC_PER_SEC);
        usleep(160000);
        return 17;
    },&started);
    assert(started && calls==1 && code==17);
    atomic_store(&reports->handoffUntil,0);
    assert(!atomic_load(&input.buttons.handoffUntil));
    puts("发送途中切换线路，仅等待原调用一次，未重发或影响实体按键");
    // An invalidated key must release instead of pressing. A rejected
    // pointer must never be followed by a scroll on the old target.
    atomic_fetch_add(&input.keyboardEpoch,1);
    ipbKeyboardSet(&key.keyboardState,4,true);
    submitEvent(key,nil);
    checkTrace("R|");
    rejectPointer=true;
    wheel.scroll=(ScrollReport){.starts=YES,.phase=1};
    submitEvent(wheel,nil);
    checkTrace("P");
    assert(failure && input.generation!=generation);
    puts("真实输入队列与模拟 HID 的触控、快捷键、连发、滚动、取消与失败时序通过");
}}
