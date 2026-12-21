#import "../Engine/Media/VideoMeter.h"
#include "../Engine/Media/WirelessHealth.h"
#include <assert.h>

static void testWirelessHealth(void) {
    WirelessHealth h={0};
    uint64_t frames=0,gaps=0;
    double t=1;
    for(int i=0;i<12;i++) assert(!mirrorSuggestSmooth(&h,t++,1000,frames,gaps));
    for(int i=0;i<12;i++){
        frames+=15;
        assert(!mirrorSuggestSmooth(&h,t++,2000000,frames,gaps));
    }
    for(int i=0;i<12;i++){
        frames+=i%4?48:13;
        assert(!mirrorSuggestSmooth(&h,t++,2000000,frames,++gaps));
    }
    for(int reset=0;reset<5;reset++){
        double rate=reset==0?NAN:reset==1?0:2000000;
        if(reset==2) t+=6;
        if(reset==3) frames=0;
        if(reset==4) gaps=0;
        assert(!mirrorSuggestSmooth(&h,t++,rate,frames,gaps));
        for(int i=0;i<6;i++){
            frames+=i%3==0 ? 45 : 12;
            assert(mirrorSuggestSmooth(&h,t++,1800000,frames,++gaps)==(i==5));
        }
    }
    puts("无线持续卡顿检测通过，静态、稳定低帧率、孤立停顿、休眠和计数重置均已覆盖");
}
static int makeSocket(void){
    int fd=socket(AF_INET6,SOCK_DGRAM,0);
    struct sockaddr_in6 addr={.sin6_len=sizeof(addr),.sin6_family=AF_INET6,.sin6_addr=in6addr_loopback};
    socklen_t len=sizeof(addr);
    assert(fd>=0 && !bind(fd,(void*)&addr,len) && !getsockname(fd,(void*)&addr,&len));
    assert(!connect(fd,(void*)&addr,len));
    return fd;
}
static void deliver(int fd,int n){
    char bytes[1200]={0};
    assert(send(fd,bytes,n,0)==n);
    assert(recv(fd,bytes,sizeof(bytes),0)==n);
}
static uint64_t readSample(MirrorVideoCounter *c){
    __block BOOL done=NO,valid=NO;
    __block uint64_t result=0;
    [c sample:^(BOOL ok,uint64_t v){ valid=ok;result=v;done=YES; }];
    NSDate *until=[NSDate dateWithTimeIntervalSinceNow:2];
    while(!done && [until timeIntervalSinceNow]>0)
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    return valid?result:UINT64_MAX;
}
int main(void){ @autoreleasepool {
    testWirelessHealth();
    MirrorRateSample m={0};
    assert(isnan(mirrorRate(&m,12,1,YES)));
    assert(mirrorRate(&m,102,2.5,YES)==60);
    assert(mirrorRate(&m,102,3.5,YES)==0);
    assert(isnan(mirrorRate(&m,0,4,YES)));
    assert(isnan(mirrorRate(&m,120,10,YES)));
    assert(isnan(mirrorRate(&m,120,11,NO)));
    assert(isnan(mirrorRate(&m,140,12,YES)));
    assert([mirrorVideoRateText(NAN) isEqual:@"— Mbps"]);
    assert([mirrorVideoRateText(0) isEqual:@"0 Mbps"]);
    assert([mirrorVideoRateText(7500000) isEqual:@"60.00 Mbps"]);
    assert([mirrorVideoRateText(25000) isEqual:@"200 kbps"]);
    assert(![[MirrorVideoCounter alloc] initWithSocket:-1]);
    int video=makeSocket(),audio=makeSocket();
    deliver(video,300);deliver(audio,600);
    for(int pass=0;pass<2;pass++){
        MirrorVideoCounter *c=[[MirrorVideoCounter alloc] initWithSocket:video];
        assert(c);
        uint64_t before=readSample(c);
        if(before==UINT64_MAX) before=readSample(c);
        assert(before!=UINT64_MAX);
        deliver(audio,1100);deliver(video,1000);deliver(video,50);
        uint64_t after=readSample(c);
        printf("video counter %llu -> %llu\n",before,after);fflush(stdout);
        assert(after==before+1050);
        assert(readSample(c)==after);
        [c invalidate];
        assert(readSample(c)==UINT64_MAX);
    }
    close(video);close(audio);
    puts("帧率计时、码率换算、重新采样与本地双 UDP 流隔离通过");
}}
