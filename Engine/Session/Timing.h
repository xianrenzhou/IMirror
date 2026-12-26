#pragma once
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdatomic.h>

typedef struct { unsigned bins[201],count,peak; } Timing;
typedef struct {
    Timing decoded,pts,wait,shown,render,tick,queued,send,barrier;
    unsigned busy;
} MirrorTimingSamples;
typedef struct {
    MirrorTimingSamples samples;
    _Atomic bool enabled;
    double start,last,tick,shown;
    uint64_t frames,submitted,replaced,rejected;
} MirrorTimingState;

static inline void measure(Timing *h,double seconds){
    if(!isfinite(seconds) || seconds<0) return;
    unsigned ms=(unsigned)llround(fmin(seconds,60)*1000);
    h->bins[MIN(ms,200)]++;
    h->count++;
    h->peak=MAX(h->peak,ms);
}
