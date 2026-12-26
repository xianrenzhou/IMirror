#pragma once
#import <Foundation/Foundation.h>
#include <pthread.h>
#include "FrameCrop.h"
#include "FramePacer.h"
#include "../Session/Timing.h"

@class CADisplayLink;

// One zero-initialized queue with a PTHREAD_MUTEX_INITIALIZER per session.
// Keep the storage alive for late decoder callbacks, including after stop.
// Only FrameBuffer.m manipulates the protected fields. A producer never reads
// the window, display or transport; its format is supplied at start/rotation.
typedef struct {
    pthread_mutex_t lock;
    dispatch_source_t pulse;
    BOOL collecting;
    CGSize native;
    MirrorFrameSource source;
    uint64_t received,rejected,replaced,displayed,longGaps;
    double lastArrival;
    CMTime newestPTS;
    MirrorFramePacer pacer;
    CVPixelBufferRef screenshot;
    FrameCrop crop;
    Timing decoded,pts;

    // FramePipeline owns the display link and preferences on the main thread.
    CADisplayLink *refresh;
    double lastRefresh;
    NSString *bufferKey;
    BOOL buffering;
} MirrorFrameBuffer;

typedef struct {
    uint64_t received,rejected,replaced,displayed,longGaps;
    double lastArrival;
    unsigned reserve,pending;
    bool needsPresentation;
} MirrorFrameMetrics;

typedef struct { CGSize size; CGRect crop; } MirrorFrameGeometry;
typedef struct { bool paced,expired; } MirrorFramePlan;
typedef struct {
    MirrorFrameGeometry geometry;
    CMSampleBufferRef sample; // Ownership transfers to the caller, if non-NULL.
    double arrival;
} MirrorFramePresentation;

// The optional coalesced notification is dispatched on the main queue.
void mirrorFrameStart(MirrorFrameBuffer *buffer,CGSize native,MirrorFrameSource source,double now,dispatch_block_t notify);
void mirrorFrameStop(MirrorFrameBuffer *buffer);
// Returns true only for the first accepted image, for first-frame diagnostics.
bool mirrorFrameSubmit(MirrorFrameBuffer *buffer,CMSampleBufferRef sample,double now,bool trace);
void mirrorFrameRetune(MirrorFrameBuffer *buffer,bool adaptive);
MirrorFrameGeometry mirrorFrameUpdateDisplay(MirrorFrameBuffer *buffer,CGSize native);
MirrorFramePlan mirrorFramePlan(MirrorFrameBuffer *buffer,double now);
MirrorFramePresentation mirrorFrameTake(MirrorFrameBuffer *buffer,double deadline);
CMSampleBufferRef mirrorFrameCopyForDisplay(CMSampleBufferRef sample,OSStatus *status) CF_RETURNS_RETAINED;
void mirrorFrameDidDisplay(MirrorFrameBuffer *buffer);
CVPixelBufferRef mirrorFrameCopyImage(MirrorFrameBuffer *buffer,CGRect *crop) CF_RETURNS_RETAINED;
MirrorFrameMetrics mirrorFrameMetrics(MirrorFrameBuffer *buffer,double now);
// Returns counters and drains the producer's two histograms in one critical section.
MirrorFrameMetrics mirrorFrameCollectMetrics(MirrorFrameBuffer *buffer,Timing *decoded,Timing *pts);

// These two values are only updated on the main thread.
static inline uint64_t mirrorFrameDisplayed(const MirrorFrameBuffer *buffer){ return buffer->displayed; }
static inline BOOL mirrorFrameBuffering(const MirrorFrameBuffer *buffer){ return buffer->buffering; }
