#pragma once
#import <CoreVideo/CoreVideo.h>
#import <CoreGraphics/CoreGraphics.h>
CGImageRef renderMirrorFrame(CVPixelBufferRef frame,CGRect crop,int quarter) CF_RETURNS_RETAINED;
