// Adapted from ipb 0.6.0. See LICENSE-ipb.
static void receiveFrame(CMSampleBufferRef sb){
    if(!sb) return;
    double t=nowSec(); CMTime pts=CMSampleBufferGetOutputPresentationTimeStamp(sb);
    pthread_mutex_lock(&mirror.frames.lock);
    if(mirror.frames.collecting){
        if(!CMTIME_IS_NUMERIC(pts) || !CMSampleBufferGetImageBuffer(sb) ||
           (CMTIME_IS_NUMERIC(mirror.frames.newestPTS) && CMTimeCompare(pts,mirror.frames.newestPTS)<=0)) mirror.frames.rejected++;
        else {
            mirrorCropObserve(&mirror.frames.crop,mirror.display.info.nativeSize,CMSampleBufferGetImageBuffer(sb),t);
            if(mirror.frames.received && t-mirror.frames.lastArrival>=.120) mirror.frames.longGaps++;
            if(atomic_load(&mirror.trace.enabled) && mirror.frames.received){
                measure(&mirror.trace.samples.decoded,t-mirror.frames.lastArrival);
                measure(&mirror.trace.samples.pts,CMTimeGetSeconds(CMTimeSubtract(pts,mirror.frames.newestPTS)));
            }
            mirror.frames.newestPTS=pts; mirror.frames.received++;
            if(mirror.frames.received==1) NSLog(@"Mirror video first frame (%@)",mirror.device.family);

            mirror.frames.lastArrival=t;
            if(mirror.frames.latest){ CFRelease(mirror.frames.latest); mirror.frames.replaced++; }
            mirror.frames.latest=(CMSampleBufferRef)CFRetain(sb);
            dispatch_source_merge_data(mirror.frames.pulse,1);
            if(mirror.frames.screenshot) CVPixelBufferRelease(mirror.frames.screenshot);
            mirror.frames.screenshot=CVPixelBufferRetain(CMSampleBufferGetImageBuffer(sb));
        }
    }
    pthread_mutex_unlock(&mirror.frames.lock);
}

static void applyContentGeometry(CGSize frameSize,CGRect crop){
    if(!CGSizeEqualToSize(mirror.display.frameSize,frameSize) || !CGRectEqualToRect(mirror.display.contentRect,crop) || mirror.display.quarter!=displayRotation()){
        mirror.display.frameSize=frameSize; mirror.display.contentRect=crop; mirror.display.quarter=displayRotation();
        mirror.display.videoSize=(mirror.display.quarter&1)?CGSizeMake(crop.size.height,crop.size.width):crop.size;
        fitWindow(mirror.display.videoSize);
    }
}
static void presentLatest(void){
    // A coalescing main-queue source consumes the newest frame. Even when a
    // window resize stalls AppKit there is no FIFO of old frames to replay.
    if(mirror.display.layer.status==AVQueuedSampleBufferRenderingStatusFailed){
        fail(MirrorStreamFailed,[NSString stringWithFormat:@"display layer failed: %@",mirror.display.layer.error]); return;
    }
    pthread_mutex_lock(&mirror.frames.lock);
    if(mirrorCropExpired(&mirror.frames.crop,nowSec())) mirrorCropFinish(&mirror.frames.crop);
    pthread_mutex_unlock(&mirror.frames.lock);
    if(!mirror.display.layer.readyForMoreMediaData){
        if(atomic_load(&mirror.trace.enabled)) mirror.trace.samples.busy++;
        return;
    }
    pthread_mutex_lock(&mirror.frames.lock);
    CMSampleBufferRef sb=mirror.frames.latest; mirror.frames.latest=NULL;
    double picked=0;
    if(sb && atomic_load(&mirror.trace.enabled)){
        picked=nowSec();
        measure(&mirror.trace.samples.wait,picked-mirror.frames.lastArrival);
    }
    CGSize frameSize=mirror.frames.crop.size; CGRect crop=mirror.frames.crop.rect;
    pthread_mutex_unlock(&mirror.frames.lock);
    if(!sb){
        // A static stream may stop sending before the 2s deadline. Apply the
        // frozen crop to its already displayed frame without waiting for motion.
        if(frameSize.width>0 && CGSizeEqualToSize(mirror.display.frameSize,frameSize)) applyContentGeometry(frameSize,crop);
        return;
    }
    CMSampleBufferRef copy=NULL;
    // Make an independent sample container around the retained decoded image.
    // CMSampleBuffer.h documents CreateCopy as shallow; constructing a new image
    // sample gives us private sample-attachment dictionaries even if the source
    // already has presentation keys. Pixel storage itself is never modified.
    CMSampleTimingInfo sampleTiming;
    OSStatus status=CMSampleBufferGetSampleTimingInfo(sb,0,&sampleTiming);
    if(!status) status=CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault,
        CMSampleBufferGetImageBuffer(sb),CMSampleBufferGetFormatDescription(sb),&sampleTiming,&copy);
    if(!status){
        CMPropagateAttachments(sb,copy);
        CMSampleBufferSetOutputPresentationTimeStamp(copy,CMSampleBufferGetOutputPresentationTimeStamp(sb));
        CFArrayRef source=CMSampleBufferGetSampleAttachmentsArray(sb,false);
        CFArrayRef target=CMSampleBufferGetSampleAttachmentsArray(copy,true);
        if(source && target && CFArrayGetCount(source) && CFArrayGetCount(target)){
            NSDictionary *values=(__bridge NSDictionary*)CFArrayGetValueAtIndex(source,0);
            CFMutableDictionaryRef dest=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(target,0);
            for(id key in values) CFDictionarySetValue(dest,(__bridge const void*)key,(__bridge const void*)values[key]);
        }
    }
    CFRelease(sb);
    if(status || !copy){ fail(MirrorStreamFailed,[NSString stringWithFormat:@"sample copy failed: %d",(int)status]); return; }
    if(frameSize.width<=0 || frameSize.height<=0 || CGRectIsEmpty(crop)){
        CFRelease(copy); fail(MirrorStreamFailed,@"invalid video/content dimensions"); return;
    }
    applyContentGeometry(frameSize,crop);
    // Only our new sample container's dictionaries are changed (never Apple's sb).
    CFArrayRef attachments=CMSampleBufferGetSampleAttachmentsArray(copy,true);
    for(CFIndex i=0;attachments && i<CFArrayGetCount(attachments);i++){
        CFMutableDictionaryRef d=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(attachments,i);
        CFDictionarySetValue(d,kCMSampleAttachmentKey_DisplayImmediately,kCFBooleanTrue);
    }
    [mirror.display.layer enqueueSampleBuffer:copy]; CFRelease(copy);
    pthread_mutex_lock(&mirror.frames.lock);
    if(picked){
        double sent=nowSec();
        if(mirror.trace.shown) measure(&mirror.trace.samples.shown,sent-mirror.trace.shown);
        measure(&mirror.trace.samples.render,sent-picked);
        mirror.trace.shown=sent;
    }
    mirror.frames.displayed++;
    pthread_mutex_unlock(&mirror.frames.lock);
}

static void startFrameDelivery(void){
    mirror.frames.pulse=dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR,0,0,dispatch_get_main_queue());
    dispatch_source_set_event_handler(mirror.frames.pulse,^{
        if(!mirror.ready || mirror.closing || atomic_load(&mirror.failure)) return;
        @try { presentLatest(); }
        @catch(NSException *e){ fail(MirrorRuntimeFailed,@"Video presentation failed"); }
    });
    dispatch_activate(mirror.frames.pulse);
    pthread_mutex_lock(&mirror.frames.lock);
    mirror.frames.collecting=YES;
    mirror.frames.lastArrival=nowSec();
    pthread_mutex_unlock(&mirror.frames.lock);
}

static void stopFrameDelivery(void){
    pthread_mutex_lock(&mirror.frames.lock);
    mirror.frames.collecting=NO;
    pthread_mutex_unlock(&mirror.frames.lock);
    if(mirror.frames.pulse){ dispatch_source_cancel(mirror.frames.pulse); mirror.frames.pulse=nil; }
    pthread_mutex_lock(&mirror.frames.lock);
    if(mirror.frames.latest){ CFRelease(mirror.frames.latest); mirror.frames.latest=NULL; }
    if(mirror.frames.screenshot){ CVPixelBufferRelease(mirror.frames.screenshot); mirror.frames.screenshot=NULL; }
    pthread_mutex_unlock(&mirror.frames.lock);
}
