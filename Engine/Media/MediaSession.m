// CoreDevice media transport adapted from ipb 0.6.0. See LICENSE-ipb.
#import "MediaSession.h"
#import "AudioPlayer.h"
#import <objc/runtime.h>
#include <xpc/xpc.h>
#include <uuid/uuid.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <unistd.h>
#include <dlfcn.h>
#include <os/log.h>

extern void _coredevice_xpc_add_bundle(NSBundle*);
extern void _coredevice_xpc_init_services(void);
typedef void *xrc_t;
extern xrc_t xpc_remote_connection_create_with_connected_fd(int,dispatch_queue_t,uint64_t,uint64_t);
extern void xpc_remote_connection_set_event_handler(xrc_t,xpc_handler_t);
extern void xpc_remote_connection_activate(xrc_t);
extern xpc_object_t xpc_remote_connection_send_message_with_reply_sync(xrc_t,xpc_object_t);

@interface AVCMediaStreamNegotiator : NSObject
- (instancetype)initWithMode:(long)mode options:(NSDictionary*)o error:(NSError**)e;
- (BOOL)createOffer; - (NSData*)offer;
- (BOOL)setAnswer:(NSData*)a withError:(NSError**)e;
- (id)generateMediaStreamConfigurationWithError:(NSError**)e;
- (id)generateMediaStreamInitOptionsWithError:(NSError**)e;
@end
@interface AVCVideoStream : NSObject
- (instancetype)initWithNetworkSockets:(id)socks options:(id)opts error:(NSError**)e;
- (BOOL)configure:(id)cfg error:(NSError**)e;
- (void)setDelegate:(id)d;
- (void)start;
- (void)stop;
@end
@interface VCImageQueue : NSObject
- (long long)streamToken;
- (id)streamOutput;
- (void)setStreamOutput:(id)o;
@end
@interface VCStreamOutput : NSObject
- (instancetype)initWithStreamToken:(long long)t clientProcessID:(int)pid delegate:(id)d delegateQueue:(dispatch_queue_t)q;
@end

extern void xpc_remote_connection_cancel(xrc_t);
#include "VideoProfile.h"

@class FrameSink, InProcSink;
// Retain both delegates through shutdown, even if the framework uses weak
// references. The image-queue hook lasts for the lifetime of this process.
static struct {
    MirrorFrameHandler frame;
    MirrorStreamError error;
    MirrorVideoOffer offer;
    int32_t negotiatedMbps;
    xrc_t remote;
    xpc_connection_t service;
    int serviceFD,rtp;
    AVCVideoStream *stream;
    FrameSink *delegate;
    InProcSink *sink;
    dispatch_queue_t delegateQueue;
    id imageQueue;
    IMP originalStart;
} videoEngine={.serviceFD=-1,.rtp=-1};

@interface InProcSink : NSObject @end
@implementation InProcSink
- (void)didReceiveSampleBuffer:(CMSampleBufferRef)sb {
    videoEngine.frame(sb);
}
- (void)streamOutput:(id)o didReceiveSampleBuffer:(CMSampleBufferRef)sb { [self didReceiveSampleBuffer:sb]; }
@end
static void swz_iq_start(id self, SEL _cmd){
    videoEngine.imageQueue = self;
    if(![(VCImageQueue*)self streamOutput]){
        Class SO=objc_getClass("VCStreamOutput");
        if(SO){ if(!videoEngine.sink) videoEngine.sink=[InProcSink new];
            id so=[[SO alloc] initWithStreamToken:[(VCImageQueue*)self streamToken] clientProcessID:getpid()
                                          delegate:videoEngine.sink delegateQueue:videoEngine.delegateQueue];
            if(so) [(VCImageQueue*)self setStreamOutput:so]; }
    }
    ((void(*)(id,SEL))videoEngine.originalStart)(self,_cmd);
}
static BOOL installInProcessSink(void){
    Class C=objc_getClass("VCImageQueue"); if(!C) return NO;
    Method m=class_getInstanceMethod(C,sel_registerName("start"));
    if(m){ videoEngine.originalStart=method_getImplementation(m); method_setImplementation(m,(IMP)swz_iq_start); }
    return m!=NULL;
}

@interface FrameSink : NSObject @end
@implementation FrameSink
- (void)stream:(id)s didStart:(BOOL)ok error:(NSError*)e { if(!ok) videoEngine.error([NSString stringWithFormat:@"stream did not start: %@",e]); }
- (void)streamDidStop:(id)s { videoEngine.error(@"unexpected stream stop"); }
- (void)vcMediaStreamDidStop:(id)s { videoEngine.error(@"unexpected media stream stop"); }
- (void)streamDidServerDie:(id)s { videoEngine.error(@"media server died"); }
@end
static xpc_object_t action_env(const char*action,const char*dev,xpc_object_t input){
    uuid_t u; uuid_generate(u); char us[37]; uuid_unparse_upper(u,us);
    xpc_object_t m=xpc_dictionary_create_empty();
    xpc_dictionary_set_string(m,"CoreDevice.actionIdentifier",action);
    xpc_dictionary_set_string(m,"CoreDevice.deviceIdentifier",dev);
    xpc_dictionary_set_string(m,"CoreDevice.invocationIdentifier",us);
    xpc_object_t ver=xpc_dictionary_create_empty(); xpc_object_t comps=xpc_array_create_empty();
    xpc_array_append_value(comps,xpc_uint64_create(642)); xpc_array_append_value(comps,xpc_uint64_create(15));
    xpc_dictionary_set_value(ver,"components",comps); xpc_dictionary_set_int64(ver,"originalComponentsCount",2);
    xpc_dictionary_set_string(ver,"stringValue","642.15");
    xpc_dictionary_set_value(m,"CoreDevice.coreDeviceVersion",ver);
    xpc_dictionary_set_int64(m,"CoreDevice.CoreDeviceDDIProtocolVersion",1);
    xpc_dictionary_set_value(m,"CoreDevice.input",input);
    return m;
}

#include "MediaNegotiation.inc"

static bool startAudio(xrc_t rc,const char *dev,NSString *session,const char *utun,const char *host,const char *peer,int volume){
    uint16_t port=0;
    int fd=bindMedia(utun,host,&port);
    if(fd<0) return false;
    if(!mirrorAudioPrepare(fd,peer,videoEngine.offer.transport==MirrorTransportNetwork,volume)) return false;
    AVCMediaStreamNegotiator *neg=startMedia(&videoEngine.offer,rc,dev,session,host,peer,port,YES);
    return neg && mirrorAudioStart(neg.offer);
}

int mirrorVideoSocket(void){ return videoEngine.rtp; }
bool mirrorDesktopProfile(void){ return videoEngine.offer.desktop; }
int32_t mirrorNegotiatedMbps(void){ return videoEngine.negotiatedMbps; }

#define DIE(code, ...) do { \
    os_log_error(OS_LOG_DEFAULT,"Mirror media setup %d: %{private}@",code,[NSString stringWithFormat:@"" __VA_ARGS__]); \
    return code; \
} while(0)

int mirrorMediaOpen(MediaConfiguration options,MirrorFrameHandler frame,MirrorStreamError error){
    const char *dev=options.device,*utun=options.interface,*rxip=options.host,*txip=options.peer;
    videoEngine.offer=mirrorVideoOffer(options.transport,options.standardVideo,options.videoMbps);
    videoEngine.frame=frame;
    videoEngine.error=error;
    if(!dlopen("/Library/Developer/PrivateFrameworks/CoreDevice.framework/Versions/A/CoreDevice",RTLD_NOW)) DIE(MirrorRuntimeFailed,"CoreDevice dlopen: %s",dlerror());
    if(!dlopen("/System/Library/PrivateFrameworks/AVConference.framework/Versions/A/AVConference",RTLD_NOW)) DIE(MirrorRuntimeFailed,"AVConference dlopen: %s",dlerror());
    _coredevice_xpc_add_bundle([NSBundle bundleWithPath:@"/Library/Developer/PrivateFrameworks/CoreDevice.framework"]);
    _coredevice_xpc_init_services();

    NSString *sessID = [[NSUUID UUID] UUIDString];
    if(!objc_getClass("AVCMediaStreamNegotiator")) DIE(MirrorRuntimeFailed,"no AVCMediaStreamNegotiator");

    dispatch_queue_t q=dispatch_queue_create("ipb.video.cds",0);
    xpc_connection_t c=xpc_connection_create("com.apple.CoreDevice.CoreDeviceService",q);
    if(!c) DIE(MirrorServiceFailed,"no media service");
    videoEngine.service=c;
    xpc_connection_set_event_handler(c,^(xpc_object_t x){});
    xpc_connection_resume(c);
    xpc_object_t in0=xpc_dictionary_create_empty();
    xpc_dictionary_set_string(in0,"featureIdentifier","com.apple.coredevice.feature.startmediastream");
    xpc_object_t rep=xpc_connection_send_message_with_reply_sync(c,action_env("com.apple.coredevice.action.createservicesocket",dev,in0));
    xpc_object_t out=rep && xpc_get_type(rep)==XPC_TYPE_DICTIONARY ? xpc_dictionary_get_dictionary(rep,"CoreDevice.output") : NULL;
    if(!out) DIE(MirrorServiceFailed,"createservicesocket: no output (device/service unavailable)");
    int sfd=xpc_dictionary_dup_fd(out,"fileDescriptor");
    uint64_t flags=xpc_dictionary_get_uint64(out,"remoteXPCVersionFlags");
    if(sfd<0) DIE(MirrorServiceFailed,"no service fd");
    xrc_t rc=xpc_remote_connection_create_with_connected_fd(sfd,dispatch_queue_create("ipb.video.rc",0),flags,0);
    videoEngine.remote=rc; videoEngine.serviceFD=sfd;
    if(!rc) DIE(MirrorServiceFailed,"media RemoteXPC create failed");
    xpc_remote_connection_set_event_handler(rc,^(xpc_object_t ev){
        if(ev && xpc_get_type(ev)==XPC_TYPE_ERROR){
            const char *desc=xpc_dictionary_get_string(ev,XPC_ERROR_KEY_DESCRIPTION);
            videoEngine.error([NSString stringWithFormat:@"media RemoteXPC: %s",desc?desc:"unknown"]);
        }
    });
    xpc_remote_connection_activate(rc);

    uint16_t rxport=0;
    int rtp=videoEngine.rtp=bindMedia(utun,rxip,&rxport);
    if(rtp<0) DIE(MirrorSocketFailed,"No video tunnel socket");
    BOOL audioReady=NO;
    @try { audioReady=startAudio(rc,dev,sessID,utun,rxip,txip,options.volume); }
    @catch(NSException *exception){ NSLog(@"Mirror audio unavailable on this OS"); }
    if(!audioReady){ mirrorAudioStop(); NSLog(@"Mirror audio unavailable, continuing with video"); }
    AVCMediaStreamNegotiator *neg=startMedia(&videoEngine.offer,rc,dev,sessID,rxip,txip,rxport,NO);
    if(!neg) DIE(MirrorNegotiationFailed,"video negotiation failed");
    NSError *ae=nil;
    id cfg=[neg generateMediaStreamConfigurationWithError:&ae]; if(!cfg) DIE(MirrorNegotiationFailed,"generateConfiguration: %s",ae?ae.description.UTF8String:"?");
    id initOpts=[neg generateMediaStreamInitOptionsWithError:&ae]; if(!initOpts) DIE(MirrorNegotiationFailed,"generateInitOptions: %s",ae?ae.description.UTF8String:"?");
    videoEngine.negotiatedMbps=configureMirrorVideo(cfg,videoEngine.offer.transport,videoEngine.offer.desktop);

    // learn the device's RTP source (MSG_PEEK, do not consume) and connect the socket to it
    struct timeval ptv={8,0}; setsockopt(rtp,SOL_SOCKET,SO_RCVTIMEO,&ptv,sizeof ptv);
    uint8_t pk[4]; struct sockaddr_in6 peer; socklen_t pl=sizeof peer;
    ssize_t pn=recvfrom(rtp,pk,sizeof pk,MSG_PEEK,(struct sockaddr*)&peer,&pl);
    if(pn<=0) DIE(MirrorStreamFailed,"no RTP from device within 8s (peek: %s)",strerror(errno));
    struct in6_addr expectedPeer;
    if(inet_pton(AF_INET6,txip,&expectedPeer)!=1 || !IN6_ARE_ADDR_EQUAL(&peer.sin6_addr,&expectedPeer))
        DIE(MirrorStreamFailed,"unexpected media peer");
    if(connect(rtp,(struct sockaddr*)&peer,sizeof peer)!=0) DIE(MirrorStreamFailed,"connect to RTP peer: %s",strerror(errno));

    NSMutableDictionary *o2=[NSMutableDictionary dictionary];
    if([initOpts isKindOfClass:[NSDictionary class]]) [o2 addEntriesFromDictionary:initOpts];
    o2[@"avcMediaStreamOptionRunInProcess"]=@(YES);   // default: decode in-process (no entitlement)
    o2[@"avcMediaStreamOptionClientName"]=@"CoreDeviceScreenSharing";
    o2[@"avcMediaStreamOptionClientSessionID"]=[[NSUUID alloc] initWithUUIDString:sessID];

    xpc_object_t socks=xpc_dictionary_create_empty();
    xpc_dictionary_set_fd(socks,"avcKeySharedSocket",rtp);
    videoEngine.delegateQueue=dispatch_queue_create("ipb.mirror.media.delegate",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INTERACTIVE,0));
    if(!installInProcessSink()) DIE(MirrorStreamFailed,"video frame callback unavailable");
    Class VS=objc_getClass("AVCVideoStream"); if(!VS) DIE(MirrorStreamFailed,"no AVCVideoStream class");
    NSError *se=nil;
    AVCVideoStream *vs=[[VS alloc] initWithNetworkSockets:(id)socks options:o2 error:&se];
    if(!vs) DIE(MirrorStreamFailed,"AVCVideoStream init: %s",se?se.description.UTF8String:"?");
    videoEngine.delegate=[FrameSink new];
    [vs setDelegate:videoEngine.delegate];
    NSError *ce=nil; if(![vs configure:cfg error:&ce]) DIE(MirrorStreamFailed,"configure: %s",ce?ce.description.UTF8String:"?");
    videoEngine.stream=vs;
    [vs start];

    return 0;
}

void mirrorMediaClose(void){
    mirrorAudioStop();
    [videoEngine.stream stop];
    videoEngine.stream=nil;
    videoEngine.delegate=nil;
    if(videoEngine.remote) xpc_remote_connection_cancel(videoEngine.remote);
    if(videoEngine.service) xpc_connection_cancel(videoEngine.service);
    if(videoEngine.serviceFD>=0) close(videoEngine.serviceFD);
    if(videoEngine.rtp>=0) close(videoEngine.rtp);
    videoEngine.remote=NULL;
    videoEngine.service=nil;
    videoEngine.serviceFD=videoEngine.rtp=-1;
}
