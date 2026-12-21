// Standalone, local offer/answer experiment. No devices, sockets or audio I/O.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include "../Engine/Media/VideoProfile.h"

@protocol AudioPeer
- (instancetype)initWithMode:(long)mode options:(NSDictionary *)options error:(NSError **)error;
- (instancetype)initWithOffer:(NSData *)offer options:(NSDictionary *)options error:(NSError **)error;
- (id)negotiatorSettings;
- (BOOL)createOffer;
- (NSData *)offer;
- (BOOL)createAnswer;
- (NSData *)answer;
- (BOOL)setAnswer:(NSData *)answer withError:(NSError **)error;
- (id)generateMediaStreamConfigurationWithError:(NSError **)error;
@end

static NSString *const behavior=@"systemAudioCaptureMuteBehavior";

// Don't report a missing field or a failed negotiation as mute behavior 0.
static NSString *readBehavior(id<AudioPeer> peer, int direction) {
    NSError *error=nil;
    id config=[peer generateMediaStreamConfigurationWithError:&error];
    id audio=[config valueForKey:@"audio"];
    if(![[config valueForKey:@"direction"] isEqual:@(direction)]) return nil;
    NSNumber *valid=[audio valueForKey:@"isSystemAudioCaptureMuteBehaviorValid"];
    id value=[audio valueForKey:behavior];
    if(![valid isKindOfClass:NSNumber.class] || ![value isKindOfClass:NSNumber.class]) return nil;
    return valid.boolValue ? [value stringValue] : [[value stringValue] stringByAppendingString:@"!"];
}

static BOOL probe(Class cls, long mode, NSNumber *receiver, NSNumber *sender) {
    // Nearby defaults to sending. Use the app's original options for mode 6.
    NSDictionary *options=mode==10 ? @{@"AVCMediaStreamNegotiatorDirection":@2} : @{};
    NSError *error=nil;
    id<AudioPeer> rx=[(id<AudioPeer>)[cls alloc] initWithMode:mode options:options error:&error];
    NSString *name=NSStringFromClass([rx.negotiatorSettings class]);
    if(![name hasSuffix:@"SystemAudio"]) return NO;
    if(receiver) [rx.negotiatorSettings setValue:receiver forKey:behavior];
    if(![rx createOffer] || !rx.offer.length) return NO;
    id<AudioPeer> tx=[(id<AudioPeer>)[cls alloc] initWithOffer:rx.offer options:@{} error:&error];
    if(sender) [tx.negotiatorSettings setValue:sender forKey:behavior];
    if(![tx createAnswer] || !tx.answer.length || ![rx setAnswer:tx.answer withError:&error]) return NO;
    NSString *rxValue=readBehavior(rx,2), *txValue=readBehavior(tx,1);
    if(!rxValue || !txValue) return NO;
    printf("%2ld  %s  %s  ->  %-2s %-2s   %s\n",mode,
           (receiver.stringValue ?: @"-").UTF8String,(sender.stringValue ?: @"-").UTF8String,
           rxValue.UTF8String,txValue.UTF8String,name.UTF8String);
    return YES;
}

int main(void) { @autoreleasepool {
    if(!dlopen("/System/Library/PrivateFrameworks/AVConference.framework/AVConference",RTLD_NOW)) return 1;
    Class cls=objc_getClass("AVCMediaStreamNegotiator");
    if(!cls) return 1;
    puts("mode RX TX -> RX TX    settings class  (- = default, ! = invalid)");
    BOOL complete=YES;
    for(NSNumber *value in @[@(MirrorSystemAudio),@8,@10]) {
        long mode=value.longValue;
        @try {
            BOOL ok=probe(cls,mode,nil,nil);
            for(int i=1;i<=3 && ok;i++)
                ok=probe(cls,mode,@(i),nil) && probe(cls,mode,nil,@(i));
            if(ok) continue;
        } @catch(NSException *exception) {
            fprintf(stderr,"%s\n",exception.name.UTF8String);
        }
        fprintf(stderr,"Mode %ld incomplete. Check the framework version.\n",mode);
        complete=NO;
    }
    return complete ? 0 : 2;
}}
