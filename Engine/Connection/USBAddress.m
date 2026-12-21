// One short, read-only Instruments query, isolated from playback. Only the
// local IPv4 from the Wi-Fi interface is passed to the mirror process.
#import "../MirrorBridge.h"
#import <objc/runtime.h>
#include <dlfcn.h>
#include <arpa/inet.h>
#include <unistd.h>
#import <IOKit/IOKitLib.h>
#include <stdatomic.h>

// A USB arrival/removal wakes CoreDevice discovery. Do not read properties
// or assume that a particular USB device belongs to this window.
static atomic_uint_fast64_t usbGeneration;
static void usbChanged(void *context,io_iterator_t iterator){
    io_object_t object;
    BOOL changed=NO;
    while((object=IOIteratorNext(iterator))){
        IOObjectRelease(object);
        changed=YES;
    }
    if(changed) atomic_fetch_add(&usbGeneration,1);
}
uint64_t MirrorUSBGeneration(void){
    static dispatch_once_t once;
    static IONotificationPortRef port;
    static io_iterator_t added,removed;
    dispatch_once(&once,^{
        port=IONotificationPortCreate(kIOMainPortDefault);
        if(!port) return;
        if(IOServiceAddMatchingNotification(port,kIOFirstMatchNotification,IOServiceMatching("IOUSBHostDevice"),
                                            usbChanged,NULL,&added)==KERN_SUCCESS) usbChanged(NULL,added);
        if(IOServiceAddMatchingNotification(port,kIOTerminatedNotification,IOServiceMatching("IOUSBHostDevice"),
                                            usbChanged,NULL,&removed)==KERN_SUCCESS) usbChanged(NULL,removed);
        // One monitor for the lifetime of this device process.
        IONotificationPortSetDispatchQueue(port,dispatch_get_global_queue(QOS_CLASS_UTILITY,0));
    });
    return atomic_load(&usbGeneration);
}

@interface PadDTXMessage : NSObject
+ (instancetype)messageWithSelector:(SEL)selector objectArguments:(id)first, ...;
- (id)objectWithAllowedClasses:(NSSet *)classes;
@end
@interface PadDTXChannel : NSObject
- (void)cancel;
- (void)setMessageHandler:(void(^)(PadDTXMessage *))handler;
- (BOOL)sendMessageAsync:(PadDTXMessage *)message replyHandler:(void(^)(PadDTXMessage *))handler;
@end
@interface PadDTXTransport : NSObject
- (instancetype)initWithIncomingFileDescriptor:(int)r outgoingFileDescriptor:(int)w disconnectBlock:(dispatch_block_t)block;
@end
@interface PadDTXConnection : NSObject
- (instancetype)initWithTransport:(PadDTXTransport *)transport;
- (PadDTXChannel *)makeChannelWithIdentifier:(NSString *)name;
- (void)resume;
- (void)cancel;
@end

static PadDTXMessage *queryMessage(NSString *name) {
    return [objc_getClass("DTXMessage") messageWithSelector:NSSelectorFromString(name) objectArguments:nil];
}
static id queryObject(PadDTXMessage *message) {
    static NSSet *classes;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        classes=[NSSet setWithObjects:NSDictionary.class,NSArray.class,NSNumber.class,
                                      NSString.class,NSData.class,NSNull.class,nil];
    });
    return [message objectWithAllowedClasses:classes];
}

// The interface index can arrive after the local address. Retain at most one
// IPv4 per interface until the Wi-Fi index is known. Do not read peer details,
// process identifiers, ports or traffic statistics.
@interface PadWiFiSample : NSObject {
    NSMutableDictionary<NSNumber *,NSNumber *> *_addresses;
    NSNumber *_wifi;
    uint32_t _answer;
}
- (uint32_t)accept:(id)event;
@end
@implementation PadWiFiSample
- (uint32_t)accept:(id)event {
    @synchronized(self) {
        if(_answer) return _answer;
        if(![event isKindOfClass:NSArray.class] || [event count]<2) return 0;
        NSArray *fields=event[1];
        if(![fields isKindOfClass:NSArray.class] || fields.count<2) return 0;
        if([event[0] isEqual:@0] && [fields[1] isEqual:@"en0"] && [fields[0] isKindOfClass:NSNumber.class]){
            _wifi=fields[0];
        } else if([event[0] isEqual:@1] && fields.count>2 && [fields[2] isKindOfClass:NSNumber.class]){
            NSData *local=fields[0];
            if(![local isKindOfClass:NSData.class] || local.length<sizeof(struct sockaddr_in)) return 0;
            struct sockaddr_in address;
            memcpy(&address,local.bytes,sizeof address);
            if(address.sin_family!=AF_INET || address.sin_len!=sizeof address || !address.sin_addr.s_addr) return 0;
            if(!_addresses) _addresses=[NSMutableDictionary dictionary];
            if(_addresses.count<32) _addresses[fields[2]]=@(ntohl(address.sin_addr.s_addr));
        }
        if(_wifi) _answer=_addresses[_wifi].unsignedIntValue;
        if(_answer) _addresses=nil;
        return _answer;
    }
}
@end

uint32_t MirrorReadWiFiIPv4(int fd) {
    @autoreleasepool {
        if(!dlopen("/System/Library/PrivateFrameworks/DTXConnectionServices.framework/DTXConnectionServices",RTLD_NOW))
            return 0;
        Class T=objc_getClass("DTXFileDescriptorTransport"), C=objc_getClass("DTXConnection");
        if(!T || !C || !objc_getClass("DTXMessage")) return 0;
        int input=dup(fd), output=dup(fd);
        if(input<0 || output<0){
            if(input>=0) close(input);
            if(output>=0) close(output);
            return 0;
        }
        PadDTXConnection *connection=nil;
        PadDTXChannel *network=nil;
        @try {
            PadDTXTransport *transport=[(PadDTXTransport *)[T alloc] initWithIncomingFileDescriptor:input
                outgoingFileDescriptor:output disconnectBlock:nil];
            connection=[(PadDTXConnection *)[C alloc] initWithTransport:transport];
            [connection resume];
            PadDTXChannel *info=[connection makeChannelWithIdentifier:@"com.apple.instruments.server.services.deviceinfo"];
            dispatch_semaphore_t gate=dispatch_semaphore_create(0);
            __block BOOL wifi=NO;
            [info sendMessageAsync:queryMessage(@"networkInformation") replyHandler:^(PadDTXMessage *reply){
                @try {
                    id interfaces=queryObject(reply);
                    wifi=[interfaces isKindOfClass:NSDictionary.class] && [interfaces[@"en0"] isEqual:@"Wi-Fi"];
                } @catch(NSException *exception) {}
                dispatch_semaphore_signal(gate);
            }];
            if(dispatch_semaphore_wait(gate,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC)) || !wifi) return 0;
            [info cancel];

            network=[connection makeChannelWithIdentifier:@"com.apple.instruments.server.services.networking"];
            dispatch_semaphore_t ready=dispatch_semaphore_create(0);
            PadWiFiSample *sample=[PadWiFiSample new];
            [network setMessageHandler:^(PadDTXMessage *message){
                @autoreleasepool {
                    @try {
                        if([sample accept:queryObject(message)]) dispatch_semaphore_signal(ready);
                    } @catch(NSException *exception) {}
                }
            }];
            [network sendMessageAsync:queryMessage(@"startMonitoring") replyHandler:nil];
            if(dispatch_semaphore_wait(ready,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC))) return 0;
            return [sample accept:nil];
        } @catch(NSException *exception) {
            return 0;
        } @finally {
            [network sendMessageAsync:queryMessage(@"stopMonitoring") replyHandler:nil];
            [network cancel];
            [connection cancel];
        }
    }
}
