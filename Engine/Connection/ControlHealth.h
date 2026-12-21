#pragma once
#include <stdbool.h>

// A CoreDevice read can time out for several clients together. Only media
// received by this session counts. A silent decoded audio packet is activity.
typedef struct {
    double firstRead;
    unsigned misses;
    bool liveInput;
} MirrorControlHealth;

// Called on the main thread after a failed display query, never on a timer
// alone. A static or locked device can legitimately stop sending video.
static inline bool mirrorControlLost(MirrorControlHealth *health, double started,
                                     double now, double video, double audio){
    if(!health->misses) health->firstRead=started;
    health->misses++;
    if(health->misses<2) return false;
    double last=video>audio ? video : audio;
    double grace=audio>0 ? 8.0 : 20.0;
    return now-health->firstRead>=grace && now-last>=grace;
}

// Preserve ordinary gestures only while the already-unlocked device keeps
// supplying current frames. Audio alone can keep a session alive but cannot
// validate touch coordinates. Clipboard and automation require fresh status.
static inline bool mirrorLiveInputAllowed(MirrorControlHealth health,double now,double lastVideo){
    return health.liveInput && lastVideo>0 && now-lastVideo<1.0 && now-health.firstRead<25;
}

static inline unsigned mirrorControlRetryMS(MirrorControlHealth health){
    if(health.misses<=1) return 350;
    if(health.misses==2) return 1000;
    return 2000;
}
