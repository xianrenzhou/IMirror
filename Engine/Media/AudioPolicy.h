#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

// Ignore isolated samples when reporting recent audio activity.
static inline bool mirrorAudioHasSignal(const int16_t *samples,size_t count){
    unsigned above=0;
    for(size_t i=0;i<count;i++){
        if((samples[i]>32 || samples[i]<-32) && ++above>=8) return true;
    }
    return false;
}
