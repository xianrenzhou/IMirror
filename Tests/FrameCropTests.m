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
    for(int i=0;i<30;i++) mirrorCropObserve(&crop,CGSizeZero,pixels,i*.01);
    assert(crop.frozen && CGRectEqualToRect(crop.rect,CGRectMake(4,3,192,95)));
    crop=(FrameCrop){0};
    mirrorCropObserve(&crop,CGSizeZero,pixels,1);
    assert(!mirrorCropExpired(&crop,2.9) && mirrorCropExpired(&crop,3));
    mirrorCropFinish(&crop);
    assert(crop.frozen && CGRectEqualToRect(crop.rect,CGRectMake(4,3,192,95)));
    crop.seen=CGRectMake(40,15,120,70);
    mirrorCropFinish(&crop);
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,200,100)));
    crop.seen=CGRectNull;
    mirrorCropFinish(&crop);
    assert(CGRectEqualToRect(crop.rect,CGRectMake(0,0,200,100)));
    CVPixelBufferRelease(pixels);
    puts("显示尺寸转置、30 帧黑边检测、超时与暗场回退通过");
}
