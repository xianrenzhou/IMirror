#pragma once
#include <stdbool.h>
#include <stdint.h>

// The two negotiated profiles have disjoint ranges. A zero request chooses
// the default. A compatibility retry always uses the native smooth profile.
enum { MirrorHDMbps=60, MirrorSmoothMbps=6 };
typedef struct { int32_t mbps; bool desktop; } MirrorQuality;
static const MirrorQuality mirrorQualities[]={
    {MirrorHDMbps,true},{40,true},{30,true},{20,true},
    {MirrorSmoothMbps,false},{4,false},{2,false}
};
enum { MirrorQualityCount=sizeof(mirrorQualities)/sizeof(*mirrorQualities) };
static inline MirrorQuality mirrorQuality(int64_t mbps){
    for(int i=0;i<MirrorQualityCount;i++)
        if(mirrorQualities[i].mbps==mbps) return mirrorQualities[i];
    return (MirrorQuality){0};
}
static inline bool mirrorVideoRateSupported(int32_t mbps){ return mirrorQuality(mbps).mbps!=0; }
static inline int32_t mirrorDefaultRate(bool desktop){ return desktop?MirrorHDMbps:MirrorSmoothMbps; }
static inline bool mirrorCustomRate(MirrorQuality quality,bool desktop){
    return quality.mbps && quality.desktop==desktop && quality.mbps!=mirrorDefaultRate(desktop);
}
