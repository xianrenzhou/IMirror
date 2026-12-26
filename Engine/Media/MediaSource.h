#pragma once
#import "MediaSession.h"
@class IMDirectStream;

// The source is selected once per session. The standard backend owns both
// CoreDevice transports; AirPlay uses the same frame and audio sinks.
// Keep negotiated properties after close for the launcher's retry policy.
typedef struct {
    IMDirectStream *direct;
    int socket;
    int32_t negotiatedMbps;
    BOOL desktop;
} MirrorMediaSource;

void mirrorSourceSelect(MirrorMediaSource *source,MirrorTransport transport,BOOL preferDirect,
                        NSString *family,NSString *name,NSString *identifier,MirrorFrameHandler frame);
int mirrorSourceOpen(MirrorMediaSource *source,MediaConfiguration options,
                     MirrorFrameHandler frame,MirrorStreamError error);
void mirrorSourceClose(MirrorMediaSource *source);
uint64_t mirrorSourceBytes(const MirrorMediaSource *source);
