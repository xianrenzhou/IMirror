#pragma once
#import "../Localization.h"

// UI labels are not routing keys.
typedef NS_ENUM(int32_t, MirrorTransport) {
    MirrorTransportUnknown, MirrorTransportWired, MirrorTransportNetwork
};
static inline NSString * _Nonnull mirrorTransportLabel(MirrorTransport route){
    switch(route){
        case MirrorTransportWired: return @"USB";
        case MirrorTransportNetwork: return MirrorText(@"Wi-Fi");
        default: return MirrorText(@"Connecting");
    }
}
static inline BOOL mirrorKnownTransport(MirrorTransport route){
    return route==MirrorTransportWired || route==MirrorTransportNetwork;
}
static inline BOOL mirrorNeedsNewStream(MirrorTransport route,BOOL sameTunnel){
    return !sameTunnel && mirrorKnownTransport(route);
}
