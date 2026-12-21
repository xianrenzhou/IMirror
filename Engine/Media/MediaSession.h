#pragma once
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>
#include "../Session/SessionResult.h"
#import "../Connection/Transport.h"

// One negotiated pair of streams per process. Configuration pointers are
// borrowed only during open. Call close even if setup fails partway through.
typedef struct {
    const char *device,*interface,*host,*peer;
    MirrorTransport transport;
    BOOL standardVideo;
    int volume;
    int32_t videoMbps;
} MediaConfiguration;
typedef void (*MirrorFrameHandler)(CMSampleBufferRef);
typedef void (*MirrorStreamError)(NSString *);

int mirrorMediaOpen(MediaConfiguration options,MirrorFrameHandler frame,MirrorStreamError error);
int mirrorVideoSocket(void); // Borrowed, for throughput sampling only.
bool mirrorDesktopProfile(void);
int32_t mirrorNegotiatedMbps(void);
void mirrorMediaClose(void);
