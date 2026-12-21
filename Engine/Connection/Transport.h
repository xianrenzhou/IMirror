#pragma once
#import <Foundation/Foundation.h>

// UI labels are not routing keys.
typedef NS_ENUM(int32_t, MirrorTransport) {
    MirrorTransportUnknown, MirrorTransportWired, MirrorTransportNetwork
};
static inline NSString * _Nonnull mirrorTransportLabel(MirrorTransport route){
    switch(route){
        case MirrorTransportWired: return @"USB";
        case MirrorTransportNetwork: return @"无线";
        default: return @"等待连接";
    }
}
static inline BOOL mirrorKnownTransport(MirrorTransport route){
    return route==MirrorTransportWired || route==MirrorTransportNetwork;
}
static inline BOOL mirrorNeedsNewStream(MirrorTransport route,BOOL sameTunnel){
    return !sameTunnel && mirrorKnownTransport(route);
}
