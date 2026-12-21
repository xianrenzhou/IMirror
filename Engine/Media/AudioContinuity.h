#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <string.h>

// One AAC-ELD access unit is 10 ms of 48 kHz stereo. Capacity absorbs
// bursts, while prefill alone determines how long we wait before starting.
enum { FramesPerPacket=480, PCMBytes=FramesPerPacket*4, AudioSlotCount=40 };
typedef struct {
    unsigned capacity, prefill, target;
    double depth;
    bool discontinuity;
    int16_t last[2];
} AudioContinuity;

static inline AudioContinuity mirrorAudioPlan(bool wireless){
    return (AudioContinuity){.capacity=wireless?AudioSlotCount:28, .prefill=wireless?12:6,
                             .target=wireless?18:12, .discontinuity=true};
}

static inline void mirrorRetuneAudio(AudioContinuity *state,bool wireless){
    AudioContinuity limits=mirrorAudioPlan(wireless);
    state->capacity=limits.capacity;
    state->prefill=limits.prefill;
    state->target=limits.target;
}

// The queue may stay deep after a stall when the sender and playback clocks
// run at slightly different rates. Shorten only sustained backlogs, at most
// four frames per packet. Preserve both endpoints and stereo alignment.
static inline unsigned mirrorWritePCM(AudioContinuity *state, int16_t *out, const int16_t *in, unsigned pending){
    if(!pending) state->depth=0;
    state->depth+=(pending-state->depth)/32;
    double excess=state->depth-state->target;
    unsigned trim=excess>5 ? 4 : excess>2 ? 2 : 0;
    unsigned count=FramesPerPacket-trim;
    if(!trim) memcpy(out,in,PCMBytes);
    else {
        unsigned span=count-1;
        for(unsigned i=0;i<span;i++){
            unsigned offset=i*(FramesPerPacket-1),index=offset/span;
            int part=(int)(offset%span);
            for(unsigned ch=0;ch<2;ch++){
                int a=in[index*2+ch], b=in[(index+1)*2+ch];
                out[i*2+ch]=(int16_t)(a+(b-a)*part/(int)span);
            }
        }
        memcpy(out+2*span,in+2*(FramesPerPacket-1),4);
    }
    // Ramp over 3 ms from silence after an empty queue, or from the last
    // submitted stereo pair when a packet was skipped during playback.
    if(!pending || state->discontinuity){
        const int ramp=144;
        for(int ch=0;ch<2;ch++){
            int from=pending?state->last[ch]:0;
            for(int i=0;i<ramp;i++){
                int index=2*i+ch;
                out[index]=(int16_t)(from+(out[index]-from)*i/ramp);
            }
        }
        state->discontinuity=false;
    }
    memcpy(state->last,out+2*(count-1),sizeof state->last);
    return count;
}
