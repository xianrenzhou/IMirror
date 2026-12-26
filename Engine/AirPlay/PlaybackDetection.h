#pragma once
#include <CoreGraphics/CGGeometry.h>
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

// The decoder reports frame sizes, not which app owns the display. Treat a
// wide external canvas as evidence only when distinguishable from the device.
typedef enum {
    IMPlaybackUnknown,
    IMPlaybackScreen,
    IMPlaybackWide
} IMPlaybackShape;

typedef struct {
    bool active;  // One notice per sustained external playback interval.
    IMPlaybackShape candidate;
    double since;
    uint64_t firstFrame;
} IMPlaybackDetection;

static inline IMPlaybackShape IMPlaybackClassify(CGSize native, CGSize frame) {
    if(!(native.width>0 && native.height>0 && frame.width>0 && frame.height>0) ||
       !isfinite(native.width) || !isfinite(native.height) ||
       !isfinite(frame.width) || !isfinite(frame.height)) return IMPlaybackUnknown;
    double device=fmax(native.width,native.height)/fmin(native.width,native.height);
    double aspect=fmax(frame.width,frame.height)/fmin(frame.width,frame.height);
    const double wide=16.0/9.0;
    // Native wins, even for a 16:9 phone. Allow rounding and codec padding.
    if(fabs(aspect/device-1)<.025) return IMPlaybackScreen;
    if(frame.width>frame.height && fabs(aspect/wide-1)<.015 &&
       fabs(device/wide-1)>.04) return IMPlaybackWide;
    return IMPlaybackUnknown;
}

// Main thread, once per tick including static screens. Use one frame counter
// for the whole session. A repeated tick is not another decoded frame.
static inline void IMPlaybackUpdate(IMPlaybackDetection *d, CGSize native, CGSize frame,
                                    uint64_t frameCount, double now) {
    if(!frameCount || !isfinite(now)){ *d=(IMPlaybackDetection){0}; return; }
    IMPlaybackShape shape=IMPlaybackClassify(native,frame);
    if(shape!=d->candidate || frameCount<d->firstFrame || now<d->since) {
        d->candidate=shape;
        d->firstFrame=frameCount;
        d->since=now;
    }
    double elapsed=now-d->since;
    uint64_t additional=frameCount-d->firstFrame;
    if(shape==IMPlaybackWide) {
        // Ignore a brief resize.
        // A player paused on its first frame may stop publishing entirely.
        if((elapsed>=.20 && additional>=2) || elapsed>=.85) d->active=true;
    }else if(d->active) {
        // A single screen frame can appear during a video format switch.
        // A stable home screen resets the notice even if no more frames arrive.
        bool screen=shape==IMPlaybackScreen;
        if((screen && ((elapsed>=.16 && additional>=1) || elapsed>=.45)) ||
           (!screen && elapsed>=.75)) d->active=false;
    }
}
