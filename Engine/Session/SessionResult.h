#pragma once
#include <stdbool.h>
#include <stdint.h>

// Stable values used by the engine, Swift launcher and diagnostic logs.
// Zero is a normal close. Values from MirrorConnectionLost can request a restart.
enum {
    MirrorControlFailed=1, MirrorRuntimeFailed=2, MirrorServiceFailed=3,
    MirrorSocketFailed=4, MirrorNegotiationFailed=5, MirrorStreamFailed=6,
    MirrorFirstFrameTimeout=7, MirrorScreenshotTimeout=8, MirrorShutdownTimeout=9,
    MirrorConnectionLost=10, MirrorReconnectTransport=11, MirrorReconnectStandard=12,
    MirrorReconnectRate=13
};

// Native code decides whether the old stream is safe to retry. The Swift
// launcher then decides which device to open and limits consecutive retries.
static inline int mirrorSessionResult(int failure,bool routeChanged,bool desktop,
                                      bool receivedFrame,bool abandonedSend){
    if(!failure) return routeChanged ? MirrorReconnectTransport : 0;
    if(abandonedSend) return failure;
    if(receivedFrame){
        if(failure==MirrorControlFailed || failure==MirrorStreamFailed) return MirrorConnectionLost;
    }else if(desktop){
        switch(failure){
            case MirrorRuntimeFailed: case MirrorNegotiationFailed:
            case MirrorStreamFailed: case MirrorFirstFrameTimeout: return MirrorReconnectStandard;
        }
    }
    return failure;
}
