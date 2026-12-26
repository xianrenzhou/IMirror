#pragma once
#include <CoreGraphics/CoreGraphics.h>
#include <CoreVideo/CoreVideo.h>
#include <stdbool.h>

typedef enum { MirrorDeviceFrame, MirrorAirPlayFrame } MirrorFrameSource;

// Top-left origin, source pixels. The owner serializes updates with the
// matching frame so display, screenshot and pointer mapping use one crop.
typedef struct {
    CGSize size;
    CGRect seen,rect;
    unsigned frames;
    double started;
    bool frozen;
    MirrorFrameSource source;
} FrameCrop;

bool mirrorCropUseDisplay(FrameCrop *crop,CGSize native);
void mirrorCropObserve(FrameCrop *crop,CGSize native,CVPixelBufferRef frame,double time,MirrorFrameSource source);
bool mirrorCropExpired(const FrameCrop *crop,double time);
void mirrorCropFinish(FrameCrop *crop);
