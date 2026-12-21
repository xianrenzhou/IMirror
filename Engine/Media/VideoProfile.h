#ifndef MIRROR_VIDEO_PROFILE_H
#define MIRROR_VIDEO_PROFILE_H
#import <Foundation/Foundation.h>

// Keep the native profile intact. Both endpoints select a rate, and the
// active stream may use far less on a static screen.
typedef NS_ENUM(long, MirrorMediaMode) {
    MirrorStandardVideo = 5, MirrorSystemAudio = 6, MirrorDesktopVideo = 7
};

#import "../Connection/Transport.h"
#include "QualityPolicy.h"

// Negotiation is local to one stream pair. A live USB/Wi-Fi handoff must
// not change its negotiated profile or its one-shot compatibility fallback.
typedef struct {
    MirrorTransport transport;
    MirrorQuality quality;
    BOOL compatible,desktop;
} MirrorVideoOffer;

static inline MirrorVideoOffer mirrorVideoOffer(MirrorTransport transport,BOOL compatible,int32_t mbps){
    return (MirrorVideoOffer){
        .transport=transport, .compatible=compatible,
        .quality=mirrorQuality(mirrorKnownTransport(transport) && !compatible ? mbps : 0)
    };
}

static inline MirrorMediaMode mirrorMediaMode(BOOL audio,MirrorTransport transport,BOOL compatible) {
    if(audio) return MirrorSystemAudio;
    return mirrorKnownTransport(transport) && !compatible ? MirrorDesktopVideo : MirrorStandardVideo;
}

static inline BOOL mirrorCheckDesktopProfile(id negotiator) {
    @try {
        id settings=[negotiator valueForKey:@"negotiatorSettings"];
        return [NSStringFromClass([settings class]) isEqual:@"AVCMediaStreamNegotiatorSettingsRemoteDesktopScreenSharing"] &&
            [[settings valueForKey:@"mediaStreamDirection"] integerValue]==2 &&
            [[settings valueForKey:@"captureSource"] integerValue]==1 &&
            [[settings valueForKey:@"maxBandwidth"] unsignedLongLongValue]>=MirrorHDMbps*1000000;
    } @catch(NSException *exception) { return NO; }
}

static inline int32_t configureMirrorVideo(id configuration,MirrorTransport transport,BOOL desktop) {
    BOOL usb=transport==MirrorTransportWired;
    @try {
        id video=[configuration valueForKey:@"video"];
        NSNumber *fps=[video valueForKey:@"framerate"];
        NSNumber *rate=[video valueForKey:@"rxMaxBitrate"];
        if((usb || desktop) && fps.integerValue>=60 && [video respondsToSelector:@selector(setLatencySensitiveModeEnabled:)])
            [video setValue:@YES forKey:@"latencySensitiveModeEnabled"];
        BOOL lowDelay=[video respondsToSelector:@selector(isLatencySensitiveModeEnabled)] &&
            [[video valueForKey:@"isLatencySensitiveModeEnabled"] boolValue];
        NSLog(@"Mirror video negotiated usb=%d profile=%ld fps=%ld rx=%ld lowDelay=%d",
            usb,(long)(desktop?MirrorDesktopVideo:MirrorStandardVideo),(long)fps.integerValue,(long)rate.integerValue,lowDelay);
        return rate.integerValue>0 && rate.integerValue%1000000==0 ? (int32_t)(rate.integerValue/1000000) : 0;
    } @catch(NSException *exception){ NSLog(@"Mirror using default video settings"); }
    return 0;
}
#endif
