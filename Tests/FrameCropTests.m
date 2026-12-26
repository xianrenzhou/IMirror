#include "../Engine/Media/FrameCrop.h"
#include <assert.h>
#include <stdio.h>

int main(void){
    FrameCrop crop={.size={200,100}};
    assert(mirrorCropUseDisplay(&crop,CGSizeMake(98,198)));
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,198,98)));
    assert(!mirrorCropUseDisplay(&crop,CGSizeMake(128,98)));
    assert(!mirrorCropUseDisplay(&crop,CGSizeMake(NAN,98)));

    CVPixelBufferRef pixels=NULL;
    assert(CVPixelBufferCreate(NULL,200,100,kCVPixelFormatType_32BGRA,NULL,&pixels)==kCVReturnSuccess);
    assert(!CVPixelBufferLockBaseAddress(pixels,0));
    uint8_t *data=CVPixelBufferGetBaseAddress(pixels);
    size_t stride=CVPixelBufferGetBytesPerRow(pixels);
    memset(data,0,stride*100);
    for(int y=3;y<98;y++) memset(data+stride*y+4*4,255,192*4);
    CVPixelBufferUnlockBaseAddress(pixels,0);
    crop=(FrameCrop){0};
    for(int i=0;i<30;i++) mirrorCropObserve(&crop,CGSizeZero,pixels,i*.01,MirrorDeviceFrame);
    assert(crop.frozen && CGRectEqualToRect(crop.rect,CGRectMake(4,3,192,95)));
    crop=(FrameCrop){0};
    mirrorCropObserve(&crop,CGSizeZero,pixels,1,MirrorDeviceFrame);
    assert(!mirrorCropExpired(&crop,2.9) && mirrorCropExpired(&crop,3));
    mirrorCropFinish(&crop);
    assert(crop.frozen && CGRectEqualToRect(crop.rect,CGRectMake(4,3,192,95)));
    crop.seen=CGRectMake(40,15,120,70);
    mirrorCropFinish(&crop);
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,200,100)));
    crop.seen=CGRectNull;
    mirrorCropFinish(&crop);
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,200,100)));
    // Dark edges on a video intro must not permanently crop its subtitles.
    for(int i=0;i<32;i++) mirrorCropObserve(&crop,CGSizeZero,pixels,i*.1,MirrorAirPlayFrame);
    assert(crop.frozen && !crop.frames && !mirrorCropExpired(&crop,20));
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,200,100)));
    assert(!mirrorCropUseDisplay(&crop,CGSizeMake(98,198)));
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,200,100)));
    mirrorCropObserve(&crop,CGSizeMake(98,198),pixels,4,MirrorDeviceFrame);
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,198,98)));
    CVPixelBufferRelease(pixels);

    // Actual AirPlay screen / video / screen transition, portrait and a
    // near-native frame that the CoreDevice padding rule would otherwise trim.
    const CGSize sizes[]={{2194,1440},{2560,1440},{2194,1440},{1440,2194},{2272,1504}};
    const CGSize tablet={2266,1488};
    for(unsigned i=0;i<sizeof sizes/sizeof *sizes;i++){
        assert(CVPixelBufferCreate(NULL,sizes[i].width,sizes[i].height,kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                                   NULL,&pixels)==kCVReturnSuccess);
        mirrorCropObserve(&crop,tablet,pixels,5+i,MirrorAirPlayFrame);
        assert(crop.frozen && CGRectEqualToRect(crop.rect,(CGRect){CGPointZero,sizes[i]}));
        assert(!mirrorCropUseDisplay(&crop,tablet));
        if(i==4){
            mirrorCropObserve(&crop,tablet,pixels,11,MirrorDeviceFrame);
            assert(CGRectEqualToRect(crop.rect,(CGRect){CGPointZero,tablet}));
        }
        CVPixelBufferRelease(pixels);
    }
    puts("AirPlay full-frame playback, rotation and return to screen mirroring passed");
    puts("显示尺寸转置、30 帧黑边检测、超时与暗场回退通过");
}
