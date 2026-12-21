// Includes code adapted from ipb 0.6.0 (MIT). See Engine/LICENSE-ipb.
#include "VideoProfile.h"
#include "VideoOfferRate.h"
// The two offers share the same authorized service and client session, but
// bind distinct ephemeral ports on the specific CoreDevice tunnel.
static int bindMedia(const char *utun,const char *host,uint16_t *port) {
    struct sockaddr_in6 local={.sin6_len=sizeof local,.sin6_family=AF_INET6,
        .sin6_scope_id=if_nametoindex(utun)};
    if(!local.sin6_scope_id || inet_pton(AF_INET6,host,&local.sin6_addr)!=1) return -1;
    int fd=socket(AF_INET6,SOCK_DGRAM,0);
    if(fd<0) return -1;
    socklen_t length=sizeof local;
    if(setsockopt(fd,IPPROTO_IPV6,IPV6_BOUND_IF,&local.sin6_scope_id,sizeof local.sin6_scope_id) ||
       bind(fd,(struct sockaddr*)&local,length) || getsockname(fd,(struct sockaddr*)&local,&length) ||
       !local.sin6_port){
        close(fd);
        return -1;
    }
    *port=ntohs(local.sin6_port);
    return fd;
}

static AVCMediaStreamNegotiator *offerMedia(MirrorVideoOffer *video,xrc_t rc,const char *dev,NSString *session,
        const char *host,const char *peer,uint16_t port,MirrorMediaMode mode){
    BOOL audio=mode==MirrorSystemAudio;
    Class negotiator=objc_getClass("AVCMediaStreamNegotiator");
    NSError *error=nil;
    AVCMediaStreamNegotiator *neg=nil;
    @try {
        neg=[[negotiator alloc] initWithMode:mode options:@{} error:&error];
        if(!audio && mirrorCustomRate(video->quality,mode==MirrorDesktopVideo) &&
           !mirrorSetOfferRate(neg,video->quality.mbps)){
            NSLog(@"Mirror video rate offer unavailable");
            // Keep the standard profile available on OS versions without
            // configurable limits. Never reuse the partially modified offer.
            neg=mode==MirrorStandardVideo ? [[negotiator alloc] initWithMode:mode options:@{} error:&error] : nil;
        }
        if((mode==MirrorDesktopVideo && !mirrorCheckDesktopProfile(neg)) ||
           ![neg createOffer] || ![neg offer].length) neg=nil;
    } @catch(NSException *exception){ neg=nil; }
    if(!neg){
        if(mode!=MirrorDesktopVideo) return nil;
        NSLog(@"Mirror desktop profile unavailable, using standard video");
        return offerMedia(video,rc,dev,session,host,peer,port,MirrorStandardVideo);
    }
    if(!audio){
        video->desktop=mode==MirrorDesktopVideo;
        NSLog(@"Mirror video profile=%ld",(long)mode);
    }
    NSData *offer=[neg offer];
    if(!offer.length) return nil;
    xpc_object_t in=xpc_dictionary_create_empty();
    xpc_dictionary_set_string(in,"receiverIP",host);
    xpc_dictionary_set_uint64(in,"receiverPort",port);
    xpc_dictionary_set_string(in,"senderIP",peer);
    xpc_dictionary_set_uint64(in,"senderPort",audio?50000:51000);
    xpc_dictionary_set_uint64(in,"timeout",30);
    xpc_dictionary_set_string(in,"type",audio?"audio":"video");
    xpc_dictionary_set_string(in,"direction","output");
    xpc_dictionary_set_data(in,"negotiatorOffer",offer.bytes,offer.length);
    xpc_dictionary_set_uint64(in,"clientSupportedFeatures",972);
    xpc_object_t options=xpc_dictionary_create_empty();
    uuid_t uuid;
    if(uuid_parse(session.UTF8String,uuid)) return nil;
    xpc_object_t client=xpc_dictionary_create_empty();
    xpc_dictionary_set_uuid(client,"uuid",uuid);
    xpc_dictionary_set_value(options,"avcMediaStreamOptionClientSessionID",client);
    xpc_dictionary_set_value(in,"options",options);
    xpc_object_t response=xpc_remote_connection_send_message_with_reply_sync(rc,
        action_env("com.apple.coredevice.action.mediastreamstart",dev,in));
    if(!response || xpc_get_type(response)!=XPC_TYPE_DICTIONARY) return nil;
    xpc_object_t failure=xpc_dictionary_get_dictionary(response,"CoreDevice.error");
    if(failure){
        NSLog(@"Mirror %@ negotiation error %lld",audio?@"audio":@"video",
            (long long)xpc_dictionary_get_int64(failure,"code"));
        // Retry only an explicit rejection, never an ambiguous stream start.
        if(mode==MirrorDesktopVideo){
            video->desktop=NO;
            return offerMedia(video,rc,dev,session,host,peer,port,MirrorStandardVideo);
        }
        return nil;
    }
    xpc_object_t output=xpc_dictionary_get_dictionary(response,"CoreDevice.output");
    if(!output) return nil;
    size_t size=0;
    const void *answer=xpc_dictionary_get_data(output,"negotiatorAnswer",&size);
    if(!answer) answer=xpc_dictionary_get_data(output,"answer",&size);
    if(!answer || !size || ![neg setAnswer:[NSData dataWithBytes:answer length:size] withError:&error])
        return nil;
    return neg;
}
static AVCMediaStreamNegotiator *startMedia(MirrorVideoOffer *video,xrc_t rc,const char *dev,NSString *session,
        const char *host,const char *peer,uint16_t port,BOOL audio){
    BOOL standard=video->compatible || (video->quality.mbps && !video->quality.desktop);
    return offerMedia(video,rc,dev,session,host,peer,port,mirrorMediaMode(audio,video->transport,standard));
}
