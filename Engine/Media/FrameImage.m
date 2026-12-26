#import "FrameImage.h"
#import <CoreImage/CoreImage.h>
CGImageRef renderMirrorFrame(CVPixelBufferRef frame,CGRect crop,int quarter){
    CIImage *image=[CIImage imageWithCVPixelBuffer:frame];
    CIContext *context=[CIContext contextWithOptions:nil];
    // Core Image uses a bottom-left origin; this conversion only affects
    // pixel extraction, never the existing flipped-view HID mapping.
    CGRect region=CGRectMake(image.extent.origin.x+crop.origin.x,
        CGRectGetMaxY(image.extent)-CGRectGetMaxY(crop),crop.size.width,crop.size.height);
    const int directions[]={1,8,3,6};
    image=[[image imageByCroppingToRect:region] imageByApplyingOrientation:directions[quarter&3]];
    return [context createCGImage:image fromRect:image.extent];
}
