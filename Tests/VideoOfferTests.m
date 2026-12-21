#include "../Engine/Session/SessionResult.h"
// Exercise the real local Apple negotiator with a second local instance.
// No device connection, no screen capture and no network sockets.
#import <Foundation/Foundation.h>
#include <objc/runtime.h>
#include <assert.h>
#include <dlfcn.h>
#include "../Engine/Media/VideoProfile.h"

@protocol OfferPeer
- (instancetype)initWithMode:(long)mode options:(NSDictionary *)options error:(NSError **)error;
- (instancetype)initWithOffer:(NSData *)offer options:(NSDictionary *)options error:(NSError **)error;
- (BOOL)createOffer;
- (NSData *)offer;
- (BOOL)createAnswer;
- (NSData *)answer;
- (BOOL)setAnswer:(NSData *)answer withError:(NSError **)error;
- (id)generateMediaStreamConfigurationWithError:(NSError **)error;
@end
int main(void){ @autoreleasepool {
    assert(!mirrorCheckDesktopProfile([NSObject new]));
    assert(mirrorMediaMode(YES,MirrorTransportWired,NO)==MirrorSystemAudio);
    assert(mirrorMediaMode(YES,MirrorTransportNetwork,NO)==MirrorSystemAudio);
    assert(mirrorMediaMode(NO,MirrorTransportWired,YES)==MirrorStandardVideo);
    assert(mirrorMediaMode(NO,MirrorTransportUnknown,NO)==MirrorStandardVideo);
    assert(mirrorMediaMode(NO,MirrorTransportNetwork,YES)==MirrorStandardVideo);
    assert(mirrorMediaMode(NO,MirrorTransportNetwork,NO)==MirrorDesktopVideo);
    assert(mirrorMediaMode(NO,MirrorTransportWired,NO)==MirrorDesktopVideo);
    assert(!mirrorNeedsNewStream(MirrorTransportNetwork,YES) && !mirrorNeedsNewStream(MirrorTransportWired,YES));
    assert(mirrorNeedsNewStream(MirrorTransportWired,NO) && mirrorNeedsNewStream(MirrorTransportNetwork,NO));
    assert(!mirrorNeedsNewStream(MirrorTransportUnknown,NO));
    assert(mirrorSessionResult(0,true,false,true,false)==MirrorReconnectTransport);
    for(int err=0;err<=9;err++){
        int startup=err==2 || err==5 || err==6 || err==7 ? MirrorReconnectStandard : err;
        int active=err==1 || err==6 ? MirrorConnectionLost : err;
        assert(mirrorSessionResult(err,false,false,false,false)==err);
        assert(mirrorSessionResult(err,false,true,false,false)==startup);
        assert(mirrorSessionResult(err,false,true,true,false)==active);
        assert(mirrorSessionResult(err,false,false,true,false)==active);
        assert(mirrorSessionResult(err,false,true,false,true)==err);
        assert(mirrorSessionResult(err,false,true,true,true)==err);
    }
    void *lib=dlopen("/System/Library/PrivateFrameworks/AVConference.framework/AVConference",RTLD_NOW);
    Class cls=objc_getClass("AVCMediaStreamNegotiator");
    assert(lib && cls);
    NSString *const *width=(NSString *const *)dlsym(lib,"AVCMediaStreamNegotiatorVideoWidth");
    NSString *const *height=(NSString *const *)dlsym(lib,"AVCMediaStreamNegotiatorVideoHeight");
    assert(width && height);
    for(int scenario=0;scenario<4;scenario++){
        BOOL usb=scenario%2, compatible=scenario>=2;
        MirrorTransport route=usb?MirrorTransportWired:MirrorTransportNetwork;
        MirrorMediaMode mode=mirrorMediaMode(NO,route,compatible);
        NSError *error=nil;
        id rx=[(id<OfferPeer>)[cls alloc] initWithMode:mode options:@{} error:&error];
        assert(mirrorCheckDesktopProfile(rx)==!compatible);
        assert([rx createOffer]);
        id tx=[(id<OfferPeer>)[cls alloc] initWithOffer:[rx offer] options:@{*width:@2272,*height:@1488} error:&error];
        assert([tx createAnswer] && [rx setAnswer:[tx answer] withError:&error]);
        id sender=[[tx generateMediaStreamConfigurationWithError:&error] valueForKey:@"video"];
        NSNumber *sent=[sender valueForKey:@"txMaxBitrate"];
        assert([[sender valueForKey:@"framerate"] intValue]==60);
        id cfg=[rx generateMediaStreamConfigurationWithError:&error];
        id video=[cfg valueForKey:@"video"];
        assert([[video valueForKey:@"framerate"] intValue]==60);
        NSNumber *accepted=[video valueForKey:@"rxMaxBitrate"];
        assert([sent isEqual:accepted]);
        assert(compatible ? accepted.integerValue==6000000 : accepted.integerValue>=60000000);
        BOOL lowDelay=[[video valueForKey:@"isLatencySensitiveModeEnabled"] boolValue];
        configureMirrorVideo(cfg,route,mode==MirrorDesktopVideo);
        assert([[video valueForKey:@"isLatencySensitiveModeEnabled"] boolValue]==(usb || !compatible || lowDelay));
        assert([[video valueForKey:@"rxMaxBitrate"] isEqual:accepted]);
        printf("本地%s视频协商通过，模式 %ld，发送和接收上限 %d，目标 60 帧\n",mirrorTransportLabel(route).UTF8String,(long)mode,accepted.intValue);
    }
}}
