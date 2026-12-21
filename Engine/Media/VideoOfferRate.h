#pragma once
#import <Foundation/Foundation.h>
#include "QualityPolicy.h"

@protocol MirrorRateEntry
- (instancetype)initWithArbiterMode:(unsigned char)mode connectionType:(int)type maxBandwidth:(unsigned)rate;
@end

// Only lower the active bandwidth entry in an unsent, local video offer.
// Discard this negotiator on failure. Never patch an answer or a live stream.
static BOOL mirrorSetOfferRate(id negotiator, int32_t mbps) {
    if(!mirrorVideoRateSupported(mbps)) return NO;
    unsigned target=(unsigned)mbps*1000000;

    @try {
        id profile=[negotiator valueForKey:@"negotiatorSettings"];
        id media=[negotiator valueForKey:@"mediaNegotiator"];
        id local=[media valueForKey:@"localSettings"];
        NSSet *entries=[local valueForKey:@"bandwidthConfigurations"];
        NSNumber *mode=[profile valueForKey:@"bitrateArbiterMode"];
        NSNumber *type=[profile valueForKey:@"connectionType"];
        NSNumber *rate=[profile valueForKey:@"maxBandwidth"];
        NSNumber *minimum=[profile valueForKey:@"minBandwidth"];
        if(![minimum isKindOfClass:NSNumber.class] || minimum.unsignedLongLongValue>target ||
           ![rate isKindOfClass:NSNumber.class] || rate.unsignedLongLongValue<target ||
           ![[profile valueForKey:@"mediaStreamDirection"] isEqual:@2] ||
           ![[profile valueForKey:@"captureSource"] isEqual:@1]) return NO;
        if(rate.unsignedLongLongValue==target) return YES;
        NSData *original=[negotiator valueForKey:@"mediaBlobCompressed"];
        if(![entries isKindOfClass:NSSet.class] || ![original isKindOfClass:NSData.class] ||
           !original.length || !mode || !type ||
           ![original isEqual:[media valueForKey:@"negotiationData"]]) return NO;
        id match=nil;
        for(id item in entries){
            if(![[item valueForKey:@"mode"] isEqual:mode] ||
               ![[item valueForKey:@"connectionType"] isEqual:type]) continue;
            if(match || ![[item valueForKey:@"maxBandwidth"] isEqual:rate] ||
               [[item valueForKey:@"isDefaultMode"] boolValue]) return NO;
            match=item;
        }
        if(![match respondsToSelector:@selector(initWithArbiterMode:connectionType:maxBandwidth:)]) return NO;
        id newEntry=[(id<MirrorRateEntry>)[[match class] alloc] initWithArbiterMode:mode.unsignedCharValue
                                     connectionType:type.intValue maxBandwidth:target];
        if(!newEntry) return NO;
        NSMutableSet *updated=[entries mutableCopy];
        [updated removeObject:match];
        [updated addObject:newEntry];
        if(updated.count!=entries.count) return NO;
        [local setValue:updated forKey:@"bandwidthConfigurations"];
        // AVConference caches the serialized proposal during init. Have the
        // framework regenerate it using the same local settings and new limit.
        NSData *proposal=[media valueForKey:@"negotiationData"];
        if(![proposal isKindOfClass:NSData.class] || !proposal.length || [proposal isEqual:original]) return NO;
        [negotiator setValue:proposal forKey:@"mediaBlobCompressed"];
        return [[negotiator valueForKey:@"mediaBlobCompressed"] isEqual:proposal];
    } @catch(NSException *exception){ return NO; }
}
