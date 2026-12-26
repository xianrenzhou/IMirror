#pragma once
#import "Transport.h"

// Owner: main-thread session coordinator. The reducer never touches AppKit,
// HID, transports or AV queues. A link transition describes effects to apply.
typedef struct {
    MirrorTransport transport;
    BOOL compatible,pending,reconnect,inputPaused;
    double observeUntil;
    int32_t mbps,requestedMbps;
} MirrorRouteState;

typedef struct {
    BOOL keepStream;
    double graceSeconds;
} MirrorLinkChange;

typedef enum {
    MirrorKeepInput, MirrorPauseInput, MirrorResumeInput
} MirrorInputTransition;

MirrorLinkChange mirrorChangeLink(MirrorRouteState *route,MirrorTransport next,
                                  BOOL sameTunnel,BOOL direct,double now);
MirrorInputTransition mirrorObserveLink(MirrorRouteState *route,double now,double video,double audio);
BOOL mirrorSelectRate(MirrorRouteState *route,int32_t rate,int32_t current);
