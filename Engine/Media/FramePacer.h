#pragma once
#include <CoreMedia/CoreMedia.h>
#include <math.h>
#include <stdbool.h>

// All access (including route changes) is serialized by the frame lock.
// At 60 Hz allow three intervals of reserve plus the current and next frames.
enum { MirrorMaxReserve=3, MirrorFrameSlots=MirrorMaxReserve+2 };
typedef struct {
    CMSampleBufferRef sample;
    double arrival,due;
} MirrorPendingFrame;
typedef struct {
    MirrorPendingFrame frames[MirrorFrameSlots];
    unsigned count,reserve;
    bool adaptive,anchored;
    double ideal,previous,decayAt;
} MirrorFramePacer;

static inline void mirrorDiscardFrames(MirrorFramePacer *p,unsigned n){
    for(unsigned i=0;i<n;i++) if(p->frames[i].sample) CFRelease(p->frames[i].sample);
    p->count-=n;
    for(unsigned i=0;i<p->count;i++) p->frames[i]=p->frames[i+n];
}

// Keep the last image on seamless handoff or rotation, even on a static page.
// Never replay the waiting frames from the old route or display geometry.
static inline unsigned mirrorResetPacer(MirrorFramePacer *p,bool adaptive,bool keepLatest){
    unsigned drop=p->count-(keepLatest && p->count);
    mirrorDiscardFrames(p,drop);
    p->adaptive=adaptive;
    p->reserve=0;
    p->anchored=false;
    if(p->count) p->frames[0].due=p->frames[0].arrival;
    return drop;
}

static inline double mirrorFrameDeadline(MirrorFramePacer *p,double now,double step){
    if(!p->adaptive) return now;
    double elapsed=now-p->previous;
    p->previous=now;
    // Only time differences cross clock domains. Do not buffer the first
    // interaction after inactivity or count a low source frame rate as jitter.
    if(!p->anchored || elapsed<0 || elapsed>.150 || !(step>0 && step<=.050)){
        p->anchored=true;
        p->ideal=now;
        p->reserve=0;
        return now;
    }
    // Track the earliest arrival for this PTS, allowing slow clock drift.
    // A late burst keeps its original spacing rather than adding a fresh
    // delay to every late sample. Bound clock error after a discontinuity.
    p->ideal=fmin(now,fmax(now-.100,p->ideal+step+.000015));
    double late=elapsed-step;
    unsigned need=late>=.038 ? 3 : late>=.021 ? 2 : late>=.010 ? 1 : 0;
    if(need>=p->reserve && need){
        p->reserve=need;
        p->decayAt=now+1.25;
    }else if(p->reserve && now>=p->decayAt){
        p->reserve--;
        p->decayAt=now+.75;
    }
    return p->reserve ? p->ideal+p->reserve/60.0 : now;
}

// Retain only the newest frame when pacing is off. Return replacements for
// diagnostics. The producer never blocks on a display refresh.
static inline unsigned mirrorQueueFrame(MirrorFramePacer *p,CMSampleBufferRef sample,double now,double step){
    double due=mirrorFrameDeadline(p,now,step);
    unsigned drop=p->reserve ? (p->count==MirrorFrameSlots) : p->count;
    if(drop) mirrorDiscardFrames(p,drop);
    if(p->count) due=fmax(due,p->frames[p->count-1].due);
    p->frames[p->count++]=(MirrorPendingFrame){(CMSampleBufferRef)CFRetain(sample),now,due};
    return drop;
}

// Transfer ownership to the renderer. If AppKit was busy, skip straight
// to the newest due frame and retain only frames scheduled for the future.
static inline MirrorPendingFrame mirrorTakeFrame(MirrorFramePacer *p,double deadline,uint64_t *replaced){
    unsigned n=0;
    while(n<p->count && p->frames[n].due<=deadline) n++;
    if(!n) return (MirrorPendingFrame){0};
    MirrorPendingFrame result=p->frames[n-1];
    *replaced+=n-1;
    p->frames[n-1].sample=NULL;
    mirrorDiscardFrames(p,n);
    return result;
}
