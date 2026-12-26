// Adapted from ipb 0.6.0, see LICENSE-ipb.
#import <Foundation/Foundation.h>
#include "FrameCrop.h"

bool mirrorCropUseDisplay(FrameCrop *crop,CGSize native){
    // A rotation update describes the physical digitizer, not an AirPlay sink.
    if(crop->source==MirrorAirPlayFrame) return false;
    CGSize frame=crop->size;
    if((native.width>native.height)!=(frame.width>frame.height))
        native=CGSizeMake(native.height,native.width);
    if(!isfinite(native.width) || !isfinite(native.height) || native.width<=0 || native.height<=0 ||
       floor(native.width)!=native.width || floor(native.height)!=native.height ||
       native.width>frame.width || native.height>frame.height ||
       frame.width-native.width>64 || frame.height-native.height>64) return false;
    crop->rect=(CGRect){CGPointZero,native};
    crop->frozen=true;
    return true;
}

bool mirrorCropExpired(const FrameCrop *crop,double time){
    return !crop->frozen && crop->frames && time-crop->started>=2;
}

static void useFullFrame(FrameCrop *crop){
    crop->rect=(CGRect){CGPointZero,crop->size};
    crop->frozen=true;
}

void mirrorCropFinish(FrameCrop *crop){
    // A mostly dark scene is not evidence of large borders.
    CGRect r=crop->seen;
    if(CGRectIsEmpty(r) || CGRectIsNull(r) || r.size.width<crop->size.width*.92 ||
       r.size.height<crop->size.height*.92) useFullFrame(crop);
    else { crop->rect=r; crop->frozen=true; }
}

static BOOL nonBlack(const uint8_t *base,size_t stride,size_t x,size_t y,OSType format){
    const uint8_t *p=base+y*stride;
    if(format==kCVPixelFormatType_32BGRA){
        p+=4*x;
        return (54u*p[2]+183u*p[1]+19u*p[0])>10u*256u;
    }
    unsigned value=p[x];
    // Video-range black is 16, not 0. Compare in full-range luminance units.
    return format==kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ?
        value>16 && (value-16)*255u>10u*219u : value>10;
}

void mirrorCropObserve(FrameCrop *crop,CGSize native,CVPixelBufferRef frame,double time,MirrorFrameSource source){
    CGSize size=CGSizeMake(CVPixelBufferGetWidth(frame),CVPixelBufferGetHeight(frame));
    if(!CGSizeEqualToSize(size,crop->size) || crop->source!=source){
        *crop=(FrameCrop){.size=size,.seen=CGRectNull,.rect={CGPointZero,size},.started=time,.source=source};
        // AirPlay switches between screen and external-player aspect ratios.
        // The decoded frame is already the visible region. Preserve subtitles
        // and edges even if the first few frames happen to contain black bars.
        if(source==MirrorAirPlayFrame){ useFullFrame(crop); return; }
        if(mirrorCropUseDisplay(crop,native)) return;
    }
    if(crop->frozen) return;
    if(mirrorCropExpired(crop,time)){ mirrorCropFinish(crop); return; }
    // Scan every row and column with an 8-pixel stride on the other axis.
    OSType format=CVPixelBufferGetPixelFormatType(frame);
    BOOL planar=format==kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ||
                format==kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange;
    if(!planar && format!=kCVPixelFormatType_32BGRA){
        useFullFrame(crop); return;
    }
    if(CVPixelBufferLockBaseAddress(frame,kCVPixelBufferLock_ReadOnly)!=kCVReturnSuccess){
        useFullFrame(crop); return;
    }
    const uint8_t *base=planar?CVPixelBufferGetBaseAddressOfPlane(frame,0):CVPixelBufferGetBaseAddress(frame);
    size_t stride=planar?CVPixelBufferGetBytesPerRowOfPlane(frame,0):CVPixelBufferGetBytesPerRow(frame);
    size_t w=(size_t)size.width,h=(size_t)size.height;
    if(!base || !w || !h || stride<w*(planar?1:4)){
        CVPixelBufferUnlockBaseAddress(frame,kCVPixelBufferLock_ReadOnly);
        useFullFrame(crop); return;
    }
    size_t left=w,top=h,right=0,bottom=0;
    for(size_t x=0;x<w;x++){
        for(size_t y=0;;y=MIN(y+8,h-1)){
            if(nonBlack(base,stride,x,y,format)){ left=MIN(left,x); right=x+1; break; }
            if(y==h-1) break;
        }
    }
    for(size_t y=0;y<h;y++){
        for(size_t x=0;;x=MIN(x+8,w-1)){
            if(nonBlack(base,stride,x,y,format)){ top=MIN(top,y); bottom=y+1; break; }
            if(x==w-1) break;
        }
    }
    CVPixelBufferUnlockBaseAddress(frame,kCVPixelBufferLock_ReadOnly);
    if(right>left && bottom>top){
        CGRect found=CGRectMake(left,top,right-left,bottom-top);
        crop->seen=CGRectIsNull(crop->seen)?found:CGRectUnion(crop->seen,found);
    }
    if(++crop->frames>=30 || mirrorCropExpired(crop,time)) mirrorCropFinish(crop);
}
