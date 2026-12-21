#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>

// One sample per second. An inactive screen can legitimately send no frames.
// Only count a stall when video bytes are still arriving and the decoded
// stream has a long gap. Slow but evenly paced content is not a stall.
typedef struct {
    uint64_t frames, gaps;
    double time;
    unsigned history, samples;
} WirelessHealth;

static inline bool mirrorSuggestSmooth(WirelessHealth *h, double time, double bytesPerSecond,
                                       uint64_t frames, uint64_t gaps) {
    double dt=time-h->time;
    bool valid=h->time>0 && dt>=.65 && dt<=1.6 && isfinite(bytesPerSecond) &&
        frames>=h->frames && gaps>=h->gaps;
    double fps=valid ? (frames-h->frames)/dt : 0;
    bool stalled=valid && bytesPerSecond>=500000 && fps<25 && (gaps>h->gaps || !fps);
    h->time=time; h->frames=frames; h->gaps=gaps;
    if(!valid || bytesPerSecond<500000) {
        h->history=h->samples=0;
        return false;
    }
    h->history=((h->history<<1) | (unsigned)stalled) & 0x3f;
    if(h->samples<6) h->samples++;
    return stalled && h->samples==6 && __builtin_popcount(h->history)>=4;
}
