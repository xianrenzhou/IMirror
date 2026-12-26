#pragma once
#import <AVFoundation/AVFoundation.h>
#import "DisplayGeometry.h"
#import "../Connection/ControlHealth.h"
#include <stdatomic.h>

typedef struct {
    CGSize videoSize,frameSize;
    CGRect contentRect;
    CALayer *contentClip,*nativeClip;
    AVSampleBufferDisplayLayer *layer;
    IPBDisplayInfo info;
    int quarter;
    BOOL updating,rotationLocked;
    MirrorControlHealth control;
    int pendingRotation;
    double rotationCheck;
    _Atomic bool saving;
    dispatch_group_t saves;
} MirrorDisplayState;
