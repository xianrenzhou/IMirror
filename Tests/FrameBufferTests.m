#import "../Engine/Media/FrameBuffer.h"
#include <assert.h>
#include <stdio.h>

// All fixtures are synthetic. No session, display, decoder or hardware needed.
static CMSampleBufferRef makeSample(size_t w,size_t h,int index) CF_RETURNS_RETAINED;
static CMSampleBufferRef makeSample(size_t w,size_t h,int index){
    CVPixelBufferRef image=NULL;
    CMVideoFormatDescriptionRef format=NULL;
    CMSampleBufferRef sample=NULL;
    CMSampleTimingInfo timing={CMTimeMake(1,60),CMTimeMake(index,60),kCMTimeInvalid};
    assert(!CVPixelBufferCreate(NULL,w,h,kCVPixelFormatType_32BGRA,NULL,&image));
    assert(!CVPixelBufferLockBaseAddress(image,0));
    uint8_t *bytes=CVPixelBufferGetBaseAddress(image);
    size_t stride=CVPixelBufferGetBytesPerRow(image);
    memset(bytes,0,stride*h);
    for(size_t y=2;y<h-2;y++) memset(bytes+stride*y+8,255,(w-4)*4);
    CVPixelBufferUnlockBaseAddress(image,0);
    assert(!CMVideoFormatDescriptionCreateForImageBuffer(NULL,image,&format));
    assert(!CMSampleBufferCreateReadyWithImageBuffer(NULL,image,format,&timing,&sample));
    CFRelease(format);
    CVPixelBufferRelease(image);
    return sample;
}

static void checkRenderCopy(CMSampleBufferRef sample){
    CFArrayRef source=CMSampleBufferGetSampleAttachmentsArray(sample,true);
    CFMutableDictionaryRef src=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(source,0);
    CFDictionarySetValue(src,kCMSampleAttachmentKey_DisplayImmediately,kCFBooleanFalse);
    CFDictionarySetValue(src,kCMSampleAttachmentKey_NotSync,kCFBooleanTrue);
    OSStatus status;
    CMSampleBufferRef copy=mirrorFrameCopyForDisplay(sample,&status);
    assert(!status && copy && sample!=copy);
    assert(CMSampleBufferGetImageBuffer(sample)==CMSampleBufferGetImageBuffer(copy));
    assert(!CMTimeCompare(CMSampleBufferGetOutputPresentationTimeStamp(sample),CMSampleBufferGetOutputPresentationTimeStamp(copy)));
    CFArrayRef target=CMSampleBufferGetSampleAttachmentsArray(copy,false);
    CFDictionaryRef dest=CFArrayGetValueAtIndex(target,0);
    assert(dest!=src && CFDictionaryGetValue(dest,kCMSampleAttachmentKey_NotSync)==kCFBooleanTrue);
    assert(CFDictionaryGetValue(dest,kCMSampleAttachmentKey_DisplayImmediately)==kCFBooleanTrue);
    assert(CFDictionaryGetValue(src,kCMSampleAttachmentKey_DisplayImmediately)==kCFBooleanFalse);
    CFRelease(copy);
}

static void handoffAndShutdown(void){
    MirrorFrameBuffer b={.lock=PTHREAD_MUTEX_INITIALIZER};
    CMSampleBufferRef a=makeSample(200,100,0),second=makeSample(200,100,1);
    CMSampleBufferRef third=makeSample(200,100,2),fourth=makeSample(100,200,3);
    assert(!mirrorFrameSubmit(&b,a,0,true));
    mirrorFrameRetune(&b,true);
    mirrorFrameStart(&b,CGSizeMake(198,98),MirrorDeviceFrame,.5,nil);
    assert(mirrorFrameSubmit(&b,a,1,true));
    assert(!mirrorFrameSubmit(&b,a,1.01,true));
    MirrorFramePresentation frame=mirrorFrameTake(&b,1);
    assert(frame.sample==a && frame.arrival==1 && CGRectEqualToRect(frame.geometry.crop,CGRectMake(0,0,198,98)));
    checkRenderCopy(frame.sample);
    CFRelease(frame.sample);
    mirrorFrameDidDisplay(&b);
    assert(mirrorFrameDisplayed(&b)==1);
    mirrorFrameSubmit(&b,second,1.06,true);
    mirrorFrameSubmit(&b,third,1.061,true);
    mirrorFrameSubmit(&b,second,1.062,true);
    MirrorFrameMetrics m=mirrorFrameMetrics(&b,1.063);
    assert(m.received==3 && m.rejected==2 && m.displayed==1 && !m.replaced);
    assert(m.reserve==3 && m.pending==2 && m.needsPresentation && mirrorFramePlan(&b,1.063).paced);
    assert(!mirrorFrameTake(&b,1.063).sample);
    mirrorFrameRetune(&b,false);
    m=mirrorFrameMetrics(&b,1.064);
    assert(!m.reserve && m.pending==1 && m.replaced==1);
    MirrorFrameGeometry g=mirrorFrameUpdateDisplay(&b,CGSizeMake(96,196));
    assert(CGRectEqualToRect(g.crop,CGRectMake(0,0,196,96)));
    frame=mirrorFrameTake(&b,1.064);
    assert(frame.sample==third && CGRectEqualToRect(frame.geometry.crop,g.crop));
    CFRelease(frame.sample);
    mirrorFrameSubmit(&b,fourth,1.24,true);
    Timing decoded,pts;
    m=mirrorFrameCollectMetrics(&b,&decoded,&pts);
    assert(m.longGaps==1 && m.received==4 && m.rejected==2 && m.lastArrival==1.24);
    assert(decoded.count==3 && pts.count==3 && pts.peak==17);
    mirrorFrameCollectMetrics(&b,&decoded,&pts);
    assert(!decoded.count && !pts.count);
    CGRect crop;
    CVPixelBufferRef snapshot=mirrorFrameCopyImage(&b,&crop);
    assert(snapshot==CMSampleBufferGetImageBuffer(fourth) && CGRectEqualToRect(crop,CGRectMake(0,0,96,196)));
    mirrorFrameStop(&b);
    assert(!mirrorFrameSubmit(&b,a,2,true));
    assert(!mirrorFrameTake(&b,2).sample && !mirrorFrameCopyImage(&b,&crop));
    assert(mirrorFrameMetrics(&b,2).received==4);
    mirrorFrameStop(&b);
    CFRelease(a); CFRelease(second); CFRelease(third); CFRelease(fourth);
    assert(CVPixelBufferGetHeight(snapshot)==200);
    CVPixelBufferRelease(snapshot);
    pthread_mutex_destroy(&b.lock);
}

static void staticScreen(void){
    MirrorFrameBuffer b={.lock=PTHREAD_MUTEX_INITIALIZER};
    mirrorFrameStart(&b,CGSizeZero,MirrorDeviceFrame,0,nil);
    CMSampleBufferRef a=makeSample(200,100,0);
    mirrorFrameSubmit(&b,a,.25,false);
    MirrorFramePresentation frame=mirrorFrameTake(&b,.25);
    assert(frame.sample && CGRectEqualToRect(frame.geometry.crop,CGRectMake(0,0,200,100)));
    CFRelease(frame.sample);
    assert(!mirrorFrameMetrics(&b,2).needsPresentation && mirrorFrameMetrics(&b,2.25).needsPresentation);
    assert(mirrorFramePlan(&b,2.25).expired && !mirrorFrameMetrics(&b,2.25).needsPresentation);
    frame=mirrorFrameTake(&b,2.25);
    assert(!frame.sample && CGRectEqualToRect(frame.geometry.crop,CGRectMake(2,2,196,96)));
    mirrorFrameStop(&b);
    CFRelease(a);
    pthread_mutex_destroy(&b.lock);
}

static void simultaneousAirPlaySnapshots(void){
    MirrorFrameBuffer storage={.lock=PTHREAD_MUTEX_INITIALIZER};
    MirrorFrameBuffer *b=&storage;
    mirrorFrameStart(b,CGSizeMake(98,98),MirrorAirPlayFrame,0,nil);
    CMSampleBufferRef first=makeSample(120,100,0);
    mirrorFrameSubmit(b,first,0,false);
    CFRelease(first);
    dispatch_group_t group=dispatch_group_create();
    dispatch_queue_t queue=dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0);
    dispatch_group_async(group,queue,^{
        for(int i=1;i<=100;i++){
            CMSampleBufferRef sample=makeSample(i%2?160:120,100,i);
            mirrorFrameSubmit(b,sample,i/60.,false);
            CFRelease(sample);
        }
    });
    for(int i=0;i<100;i++){
        CGRect crop;
        CVPixelBufferRef snapshot=mirrorFrameCopyImage(b,&crop);
        assert(snapshot && CGRectEqualToRect(crop,CGRectMake(0,0,CVPixelBufferGetWidth(snapshot),100)));
        CVPixelBufferRelease(snapshot);
        MirrorFrameGeometry g=mirrorFrameUpdateDisplay(b,CGSizeMake(100,100));
        assert(CGSizeEqualToSize(g.size,g.crop.size));
    }
    assert(!dispatch_group_wait(group,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)));
    MirrorFrameMetrics m=mirrorFrameMetrics(b,2);
    assert(m.received==101 && m.replaced==100 && m.pending==1 && !m.rejected);
    mirrorFrameStop(b);
    pthread_mutex_destroy(&b->lock);
}

int main(void){
    @autoreleasepool {
        handoffAndShutdown();
        staticScreen();
        simultaneousAirPlaySnapshots();
    }
    puts("Frame queue, timing, display copy, snapshots, rotation, handoff and late callbacks passed");
}
