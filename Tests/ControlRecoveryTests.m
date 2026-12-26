// Replay two five-second CoreDevice timeouts through the production queues.
// No CoreDevice calls, HID events, media capture or wall-clock network waits.
#import <stdatomic.h>
#import <assert.h>
#include "../Engine/Media/AudioPlayer.m"
static _Atomic double clockValue=100;
#define nowSec() atomic_load(&clockValue)
#include "../Engine/Session/MirrorSession.m"

int MirrorSendReport(const void *p,const uint8_t *d,uint32_t s){abort();}
int MirrorBarrier(const void *p){abort();}
int MirrorTapButton(const void *p,NSInteger a,NSInteger b){abort();}
int32_t MirrorSetDeviceMediaMute(const void *p,int32_t v,double t,int32_t (*allowed)(double)){abort();}

static NSDictionary *screen;
static atomic_int reads,turns;
static bool stalled,videoLive;
@interface SimulatedDevice : MirrorDeviceCommand @end
@implementation SimulatedDevice
- (NSDictionary *)control:(NSArray<NSString *> *)args failure:(NSString **)failure {
    if([args containsObject:@"orientation"]){ ++turns; return @{}; }
    if([args.lastObject isEqual:@"lockState"]) return @{@"passcodeRequired":@NO};
    assert([args.lastObject isEqual:@"displays"]);
    int attempt=++reads;
    if(attempt<=2){
        atomic_store(&clockValue,attempt==1?105:110.35);
        if(videoLive){
            pthread_mutex_lock(&mirror.frames.lock);
            mirror.frames.lastArrival=nowSec()-.02;
            pthread_mutex_unlock(&mirror.frames.lock);
        }
        if(!stalled) atomic_store(&audio.lastDecoded,nowSec()-.01);
        *failure=@"simulated CoreDevice timeout";
        return nil;
    }
    return screen;
}
@end

static void pumpUntil(BOOL (^done)(void)){
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:4];
    while(!done() && end.timeIntervalSinceNow>0)
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    assert(done());
}

int main(int argc,char **argv){ @autoreleasepool {
    mirror.input.services=inputServices();
    // A static screen, a silent audio track and no audio track are distinct.
    MirrorControlHealth live={0},quiet={0},lost={0};
    for(unsigned n=0;n<24;n++){
        double t=105+n*5;
        assert(!mirrorControlLost(&live,t-5,t,t-.01,0));
    }
    assert(!mirrorControlLost(&quiet,100,105,60,0));
    assert(!mirrorControlLost(&quiet,105,110,60,0));
    assert(mirrorControlLost(&quiet,115,120,60,0));
    assert(!mirrorControlLost(&lost,100,100.1,70,80));
    assert(!mirrorControlLost(&lost,100.4,100.5,70,80));
    assert(mirrorControlLost(&lost,104,109,70,80));
    MirrorControlHealth active={.firstRead=100,.misses=3,.liveInput=true};
    assert(mirrorLiveInputAllowed(active,120,119.95));
    assert(!mirrorLiveInputAllowed(active,120,118));
    assert(!mirrorLiveInputAllowed(active,125,124.95));
    active.liveInput=false;
    assert(!mirrorLiveInputAllowed(active,120,119.95));
    assert(![[MirrorInitialDisplay alloc] initWithIdentifier:@"invalid"]);
    stalled=argc>1 && !strcmp(argv[1],"stalled");
    videoLive=argc>1 && !strcmp(argv[1],"live");
    mirrorSetFamily(&mirror.device,stalled?@"iPhone":@"iPad");
    mirror.device.commands=[SimulatedDevice new];
    mirror.device.queue=dispatch_queue_create("test.control",DISPATCH_QUEUE_SERIAL);
    mirror.device.group=dispatch_group_create();
    mirror.input.group=dispatch_group_create();
    mirror.device.lastUnlocked=99;
    mirror.ready=YES;
    mirror.input.displayID=1;
    mirror.frames.received=5;
    mirror.frames.lastArrival=99;
    atomic_store(&audio.lastDecoded,99);
    screen=@{@"backlightState":@"activeOn",
             @"orientation":@{@"currentDeviceOrientation":@"portrait"},
             @"displays":@[@{@"primary":@YES,@"displayId":@1,@"nativeSize":@[@1170,@2532],
                             @"pointScale":@3,@"currentOrientation":@"rot0",@"nativeOrientation":@"rot0"}]};
    assert(ipbParseDisplayInfo(screen,&mirror.display.info));
    mirror.device.identifier=@"test";
    mirror.route.transport=MirrorTransportWired;
    MirrorUpdateTransport(@"test",MirrorTransportNetwork,YES);
    assert(controlPaused() && !mirror.route.pending);
    updateHandoffInput(103,99,99);
    assert(controlPaused());
    updateHandoffInput(103.2,99,103.2);
    assert(!controlPaused() && !mirror.closing);
    updateHandoffInput(105,99,99);
    assert(!controlPaused() && !mirror.route.observeUntil);
    refreshDisplay(stalled || videoLive?nil:@"landscapeLeft");
    pumpUntil(^BOOL{ return mirror.display.control.misses>0; });
    assert(controlPaused()==!videoLive);
    assert(!atomic_load(&mirror.failure) && !mirror.device.lastUnlocked && !mirror.display.updating);
    refreshDisplay(@"landscapeRight");
    if(stalled){
        pumpUntil(^BOOL{ return atomic_load(&mirror.failure)!=0; });
        assert(reads==2 && turns==0 && atomic_load(&mirror.failure)==MirrorControlFailed);
        assert(mirrorSessionResult(atomic_load(&mirror.failure),false,true,true,false)==MirrorConnectionLost);
        assert(mirrorSessionResult(atomic_load(&mirror.failure),false,true,true,true)==MirrorControlFailed);
        puts("模拟手机同时停流与控制超时，仅该会话请求重连，未重发操作");
    }else if(videoLive){
        pumpUntil(^BOOL{ return mirror.display.control.misses==2; });
        assert(!controlPaused() && !mirror.device.lastUnlocked && !turns);
        pumpUntil(^BOOL{ return !mirror.display.control.misses; });
        assert(!controlPaused() && reads==3 && !turns && !atomic_load(&mirror.failure));
        puts("已解锁设备仍在出画面时，连续查询超时不暂停直接输入，自动音量控制等待状态恢复");
    }else{
        pumpUntil(^BOOL{ return !controlPaused(); });
        assert(reads==3 && turns==1 && mirror.device.lastUnlocked>0);
        assert(!mirror.display.pendingRotation && !mirror.display.rotationCheck);
        assert(!atomic_load(&mirror.failure) && mirror.ready && !mirror.closing);
        puts("模拟平板连续两次查询超时，静音音频仍传输，原会话保留并恢复控制，旋转只发一次");
    }
}}
