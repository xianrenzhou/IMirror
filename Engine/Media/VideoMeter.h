#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <netinet/in.h>
#include <unistd.h>
#include <math.h>

// Take differences of cumulative counters using actual elapsed time. Don't
// show a spike after wake, an unavailable sample or a source reset.
typedef struct { uint64_t count; double time; BOOL valid; } MirrorRateSample;
static double mirrorRate(MirrorRateSample *last,uint64_t count,double time,BOOL valid){
    double elapsed=time-last->time;
    double result=valid && last->valid && elapsed>0 && elapsed<4 && count>=last->count ?
        (double)(count-last->count)/elapsed : NAN;
    *last=(MirrorRateSample){count,time,valid};
    return result;
}
static NSString *mirrorVideoRateText(double bytesPerSecond){
    if(!isfinite(bytesPerSecond) || bytesPerSecond<0) return @"— Mbps";
    if(!bytesPerSecond) return @"0 Mbps";
    double kbps=bytesPerSecond*0.008;
    if(kbps<1) return @"<1 kbps";
    if(kbps<999.5) return [NSString stringWithFormat:@"%.0f kbps",kbps];
    return [NSString stringWithFormat:@"%.2f Mbps",kbps*0.001];
}

// NetworkStatistics publishes per-socket counts asynchronously. Request only
// this process's BSD UDP data. Match both endpoints of the connected video
// socket, never the audio socket or the device's entire tunnel.
@protocol MirrorStatsAPI <NSObject>
- (instancetype)initWithQueue:(dispatch_queue_t)queue;
- (BOOL)addAllForProvider:(int)provider filter:(uint64_t)filter events:(uint64_t)events
                      pid:(pid_t)pid uuid:(const unsigned char *)uuid;
- (BOOL)queryAll:(void (^)(void))completion;
- (NSSet *)sources;
- (void)invalidate;
- (id<MirrorStatsAPI>)currentSnapshot;
- (pid_t)processID;
- (NSData *)localAddress;
- (NSData *)remoteAddress;
- (uint64_t)rxBytes;
@end

static BOOL mirrorSocketMatches(NSData *data,struct sockaddr_in6 endpoint){
    if(![data isKindOfClass:NSData.class] || data.length<sizeof(endpoint)) return NO;
    struct sockaddr_in6 value;
    [data getBytes:&value length:sizeof(value)];
    return value.sin6_family==AF_INET6 && value.sin6_port==endpoint.sin6_port &&
           IN6_ARE_ADDR_EQUAL(&value.sin6_addr,&endpoint.sin6_addr);
}

@interface MirrorVideoCounter : NSObject
- (instancetype)initWithSocket:(int)fd;
- (void)sample:(void (^)(BOOL valid,uint64_t bytes))reply;
- (void)invalidate;
@end

@implementation MirrorVideoCounter {
    id<MirrorStatsAPI> _manager;
    struct sockaddr_in6 _local,_peer;
}
- (instancetype)initWithSocket:(int)fd {
    if(!(self=[super init])) return nil;
    socklen_t a=sizeof(_local),b=sizeof(_peer);
    if(getsockname(fd,(struct sockaddr*)&_local,&a) || getpeername(fd,(struct sockaddr*)&_peer,&b) ||
       a!=sizeof(_local) || b!=sizeof(_peer) || _local.sin6_family!=AF_INET6 || _peer.sin6_family!=AF_INET6) return nil;
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        if(dlopen("/System/Library/PrivateFrameworks/NetworkStatistics.framework/NetworkStatistics",RTLD_LAZY|RTLD_LOCAL))
            cls=objc_getClass("NWStatisticsManager");
    });
    if(![cls instancesRespondToSelector:@selector(initWithQueue:)] ||
       ![cls instancesRespondToSelector:@selector(addAllForProvider:filter:events:pid:uuid:)] ||
       ![cls instancesRespondToSelector:@selector(queryAll:)] ||
       ![cls instancesRespondToSelector:@selector(sources)] ||
       ![cls instancesRespondToSelector:@selector(invalidate)]) return nil;
    @try {
        dispatch_queue_t queue=dispatch_queue_create("local.mirror.video.stats",DISPATCH_QUEUE_SERIAL);
        _manager=[(id<MirrorStatsAPI>)[cls alloc] initWithQueue:queue];
        // XNU ntstat.h: NSTAT_PROVIDER_UDP_KERNEL and NSTAT_FILTER_SPECIFIC_USER_BY_PID.
        if(![_manager addAllForProvider:4 filter:1ull<<32 events:0 pid:getpid() uuid:NULL]){
            [self invalidate]; return nil;
        }
    } @catch(NSException *exception){ [self invalidate]; return nil; }
    return self;
}
- (void)sample:(void (^)(BOOL,uint64_t))reply {
    __weak id<MirrorStatsAPI> manager=_manager;
    struct sockaddr_in6 local=_local,peer=_peer;
    @try {
        if([_manager queryAll:^{
            @autoreleasepool {
                BOOL valid=NO;
                uint64_t bytes=0;
                @try {
                    for(id<MirrorStatsAPI> source in [manager sources]){
                        id<MirrorStatsAPI> item=[source currentSnapshot];
                        if([item processID]!=getpid() || !mirrorSocketMatches([item localAddress],local) ||
                            !mirrorSocketMatches([item remoteAddress],peer)) continue;
                        bytes=[item rxBytes]; valid=YES; break;
                    }
                } @catch(NSException *exception){ valid=NO; }
                dispatch_async(dispatch_get_main_queue(),^{reply(valid,bytes);});
            }
        }]) return;
    } @catch(NSException *exception){}
    reply(NO,0);
}
- (void)invalidate {
    @try { [_manager invalidate]; } @catch(NSException *exception){}
    _manager=nil;
}
- (void)dealloc { [self invalidate]; }
@end
