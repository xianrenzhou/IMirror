// Test the real offer/retry path with the Apple negotiator and an in-process
// reply provider. No device, open sockets or display stream required.
#import <Foundation/Foundation.h>
#include <objc/runtime.h>
#include <xpc/xpc.h>
#include <net/if.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <assert.h>
#include "../Engine/Media/VideoProfile.h"
#include "../Engine/Session/SessionResult.h"

@interface AVCMediaStreamNegotiator : NSObject
- (instancetype)initWithMode:(long)mode options:(NSDictionary *)options error:(NSError **)error;
- (instancetype)initWithOffer:(NSData *)offer options:(NSDictionary *)options error:(NSError **)error;
- (BOOL)createOffer;
- (NSData *)offer;
- (BOOL)createAnswer;
- (NSData *)answer;
- (BOOL)setAnswer:(NSData *)answer withError:(NSError **)error;
- (id)generateMediaStreamConfigurationWithError:(NSError **)error;
@end

static NSDictionary *screen;
typedef struct TestPeer {
    int attempts;
    int32_t tx;
    MirrorMediaMode profiles[2];
    enum { Accept, RejectFirst, RejectBoth, NoReply } behavior;
} *xrc_t;

static xpc_object_t action_env(const char *action,const char *device,xpc_object_t input){
    assert(!strcmp(action,"com.apple.coredevice.action.mediastreamstart"));
    return input;
}
static xpc_object_t xpc_remote_connection_send_message_with_reply_sync(xrc_t peer,xpc_object_t input){
    assert(peer->attempts<2);
    assert(!strcmp(xpc_dictionary_get_string(input,"type"),"video"));
    size_t n=0;
    const void *bytes=xpc_dictionary_get_data(input,"negotiatorOffer",&n);
    assert(bytes && n);
    Class cls=objc_getClass("AVCMediaStreamNegotiator");
    NSError *err=nil; AVCMediaStreamNegotiator *tx=[[cls alloc] initWithOffer:[NSData dataWithBytes:bytes length:n]
                                                   options:screen error:&err];
    assert(tx);
    id settings=[tx valueForKey:@"negotiatorSettings"];
    NSString *name=NSStringFromClass([settings class]);
    assert([name hasSuffix:@"RemoteDesktopScreenSharing"] || [name hasSuffix:@"CoreDeviceScreenSharing"]);
    peer->profiles[peer->attempts++]=[name hasSuffix:@"RemoteDesktopScreenSharing"]?MirrorDesktopVideo:MirrorStandardVideo;
    if(peer->behavior==NoReply) return nil;
    xpc_object_t reply=xpc_dictionary_create_empty(),out=xpc_dictionary_create_empty();
    if(peer->behavior==RejectBoth || (peer->behavior==RejectFirst && peer->attempts==1)){
        xpc_dictionary_set_int64(out,"code",1);
        xpc_dictionary_set_value(reply,"CoreDevice.error",out);
    }else{
        assert([tx createAnswer]);
        id video=[[tx generateMediaStreamConfigurationWithError:&err] valueForKey:@"video"];
        peer->tx=[[video valueForKey:@"txMaxBitrate"] intValue];
        assert(peer->tx>= [[video valueForKey:@"txMinBitrate"] intValue]);
        xpc_dictionary_set_data(out,"negotiatorAnswer",tx.answer.bytes,tx.answer.length);
        xpc_dictionary_set_value(reply,"CoreDevice.output",out);
    }
    return reply;
}
#include "../Engine/Media/MediaNegotiation.inc"
static MirrorVideoOffer video;

static BOOL run(xrc_t peer,MirrorTransport route,BOOL standard){
    video=mirrorVideoOffer(route,standard,0);
    return startMedia(&video,peer,"test",NSUUID.UUID.UUIDString,"::1","::1",51111,NO)!=nil;
}
int main(void){ @autoreleasepool {
    (void)bindMedia; (void)mirrorNeedsNewStream; (void)configureMirrorVideo;
    void *lib=dlopen("/System/Library/PrivateFrameworks/AVConference.framework/AVConference",RTLD_NOW);
    assert(lib);
    NSString *const *w=(NSString *const *)dlsym(lib,"AVCMediaStreamNegotiatorVideoWidth");
    NSString *const *h=(NSString *const *)dlsym(lib,"AVCMediaStreamNegotiatorVideoHeight");
    assert(w && h);
    screen=@{*w:@2266,*h:@1488};
    video=mirrorVideoOffer(MirrorTransportUnknown,NO,4);
    assert(!video.quality.mbps);
    assert(!mirrorSetOfferRate([NSObject new],30) && !mirrorSetOfferRate(nil,10));
    for(MirrorTransport route=MirrorTransportWired;route<=MirrorTransportNetwork;route++){
        for(unsigned i=0;i<MirrorQualityCount;i++){
            struct TestPeer peer={0};
            int32_t rate=mirrorQualities[i].mbps;
            video=mirrorVideoOffer(route,NO,rate);
            AVCMediaStreamNegotiator *rx=startMedia(&video,&peer,"test",NSUUID.UUID.UUIDString,"::1","::1",51111,NO);
            assert(rx && video.desktop==(rate>=20) && peer.attempts==1);
            NSError *error=nil;
            id cfg=[rx generateMediaStreamConfigurationWithError:&error];
            assert(cfg && !error);
            assert(configureMirrorVideo(cfg,video.transport,video.desktop)==rate);
            assert(peer.tx==rate*1000000);
            printf("%s 双端协商 %d Mbps 通过\n",mirrorTransportLabel(route).UTF8String,rate);
        }
        video=mirrorVideoOffer(route,YES,40);
        assert(!video.quality.mbps);
        video=mirrorVideoOffer(route,NO,10);
        assert(!video.quality.mbps);
        struct TestPeer normal={0},fallback={.behavior=RejectFirst},refuse={.behavior=RejectBoth},
                        missing={.behavior=NoReply},safe={0};
        assert(run(&normal,route,NO) && video.desktop && normal.attempts==1);
        assert(normal.profiles[0]==MirrorDesktopVideo);
        assert(run(&fallback,route,NO) && !video.desktop && fallback.attempts==2);
        assert(fallback.profiles[0]==MirrorDesktopVideo && fallback.profiles[1]==MirrorStandardVideo);
        assert(!run(&refuse,route,NO) && !video.desktop && refuse.attempts==2);
        assert(!run(&missing,route,NO) && missing.attempts==1 &&
               mirrorSessionResult(MirrorNegotiationFailed,false,video.desktop,false,false)==MirrorReconnectStandard);
        assert(run(&safe,route,YES) && !video.desktop && safe.attempts==1);
        assert(safe.profiles[0]==MirrorStandardVideo);
    }
    puts("USB 和无线首选高码率、显式拒绝只回退一次、无回复不重复启动、兼容模式通过");
}}
