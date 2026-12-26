// Adapted from ipb 0.6.0. See LICENSE-ipb.
#import "FrameBuffer.h"

void mirrorFrameStart(MirrorFrameBuffer *b,CGSize native,MirrorFrameSource source,double now,dispatch_block_t notify){
    dispatch_source_t pulse=nil;
    if(notify){
        pulse=dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR,0,0,dispatch_get_main_queue());
        dispatch_source_set_event_handler(pulse,notify);
        dispatch_activate(pulse);
    }
    pthread_mutex_lock(&b->lock);
    b->pulse=pulse;
    b->native=native;
    b->source=source;
    b->newestPTS=kCMTimeInvalid;
    b->lastArrival=now;
    b->collecting=YES;
    pthread_mutex_unlock(&b->lock);
}

void mirrorFrameStop(MirrorFrameBuffer *b){
    pthread_mutex_lock(&b->lock);
    b->collecting=NO;
    dispatch_source_t pulse=b->pulse;
    b->pulse=nil;
    mirrorResetPacer(&b->pacer,false,false);
    if(b->screenshot){ CVPixelBufferRelease(b->screenshot); b->screenshot=NULL; }
    pthread_mutex_unlock(&b->lock);
    if(pulse) dispatch_source_cancel(pulse);
}

bool mirrorFrameSubmit(MirrorFrameBuffer *b,CMSampleBufferRef sample,double now,bool trace){
    if(!sample) return false;
    CMTime pts=CMSampleBufferGetOutputPresentationTimeStamp(sample);
    CVPixelBufferRef image=CMSampleBufferGetImageBuffer(sample);
    bool first=false;
    pthread_mutex_lock(&b->lock);
    if(b->collecting){
        if(!CMTIME_IS_NUMERIC(pts) || !image ||
           (CMTIME_IS_NUMERIC(b->newestPTS) && CMTimeCompare(pts,b->newestPTS)<=0)) b->rejected++;
        else {
            CGSize oldSize=b->crop.size;
            mirrorCropObserve(&b->crop,b->native,image,now,b->source);
            if(!CGSizeEqualToSize(oldSize,b->crop.size))
                b->replaced+=mirrorResetPacer(&b->pacer,b->pacer.adaptive,false);
            first=!b->received;
            double step=first ? 0 : CMTimeGetSeconds(CMTimeSubtract(pts,b->newestPTS));
            if(!first){
                if(now-b->lastArrival>=.120) b->longGaps++;
                if(trace){
                    measure(&b->decoded,now-b->lastArrival);
                    measure(&b->pts,step);
                }
            }
            b->newestPTS=pts;
            b->received++;
            b->lastArrival=now;
            b->replaced+=mirrorQueueFrame(&b->pacer,sample,now,step);
            if(b->screenshot) CVPixelBufferRelease(b->screenshot);
            b->screenshot=CVPixelBufferRetain(image);
            if(b->pulse) dispatch_source_merge_data(b->pulse,1);
        }
    }
    pthread_mutex_unlock(&b->lock);
    return first;
}

void mirrorFrameRetune(MirrorFrameBuffer *b,bool adaptive){
    pthread_mutex_lock(&b->lock);
    if(adaptive!=b->pacer.adaptive) b->replaced+=mirrorResetPacer(&b->pacer,adaptive,true);
    pthread_mutex_unlock(&b->lock);
}

static MirrorFrameGeometry geometryLocked(const MirrorFrameBuffer *b){
    return (MirrorFrameGeometry){.size=b->crop.size,.crop=b->crop.rect};
}

MirrorFrameGeometry mirrorFrameUpdateDisplay(MirrorFrameBuffer *b,CGSize native){
    pthread_mutex_lock(&b->lock);
    b->native=native;
    b->replaced+=mirrorResetPacer(&b->pacer,b->pacer.adaptive,true);
    if(b->crop.size.width>0) mirrorCropUseDisplay(&b->crop,native);
    MirrorFrameGeometry geometry=geometryLocked(b);
    pthread_mutex_unlock(&b->lock);
    return geometry;
}

MirrorFramePlan mirrorFramePlan(MirrorFrameBuffer *b,double now){
    pthread_mutex_lock(&b->lock);
    bool expired=mirrorCropExpired(&b->crop,now);
    if(expired) mirrorCropFinish(&b->crop);
    bool paced=b->pacer.reserve && (b->pacer.count || now-b->lastArrival<.12);
    pthread_mutex_unlock(&b->lock);
    return (MirrorFramePlan){.paced=paced,.expired=expired};
}

MirrorFramePresentation mirrorFrameTake(MirrorFrameBuffer *b,double deadline){
    pthread_mutex_lock(&b->lock);
    MirrorPendingFrame frame=mirrorTakeFrame(&b->pacer,deadline,&b->replaced);
    MirrorFrameGeometry geometry=geometryLocked(b);
    pthread_mutex_unlock(&b->lock);
    return (MirrorFramePresentation){.geometry=geometry,.sample=frame.sample,.arrival=frame.arrival};
}

CMSampleBufferRef mirrorFrameCopyForDisplay(CMSampleBufferRef sample,OSStatus *status){
    // CMSampleBufferCreateCopy is shallow. Wrap the same image in a new
    // container so adding DisplayImmediately cannot change source metadata.
    CMSampleBufferRef copy=NULL;
    CMSampleTimingInfo timing;
    *status=CMSampleBufferGetSampleTimingInfo(sample,0,&timing);
    if(!*status) *status=CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault,
        CMSampleBufferGetImageBuffer(sample),CMSampleBufferGetFormatDescription(sample),&timing,&copy);
    if(*status || !copy) return NULL;
    CMPropagateAttachments(sample,copy);
    CMSampleBufferSetOutputPresentationTimeStamp(copy,CMSampleBufferGetOutputPresentationTimeStamp(sample));
    CFArrayRef source=CMSampleBufferGetSampleAttachmentsArray(sample,false);
    CFArrayRef target=CMSampleBufferGetSampleAttachmentsArray(copy,true);
    if(source && target && CFArrayGetCount(source) && CFArrayGetCount(target)){
        NSDictionary *values=(__bridge NSDictionary*)CFArrayGetValueAtIndex(source,0);
        CFMutableDictionaryRef dest=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(target,0);
        for(id key in values) CFDictionarySetValue(dest,(__bridge const void*)key,(__bridge const void*)values[key]);
    }
    for(CFIndex i=0;target && i<CFArrayGetCount(target);i++){
        CFMutableDictionaryRef d=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(target,i);
        CFDictionarySetValue(d,kCMSampleAttachmentKey_DisplayImmediately,kCFBooleanTrue);
    }
    return copy;
}

void mirrorFrameDidDisplay(MirrorFrameBuffer *b){
    pthread_mutex_lock(&b->lock);
    b->displayed++;
    pthread_mutex_unlock(&b->lock);
}

CVPixelBufferRef mirrorFrameCopyImage(MirrorFrameBuffer *b,CGRect *crop){
    pthread_mutex_lock(&b->lock);
    CVPixelBufferRef frame=b->screenshot?CVPixelBufferRetain(b->screenshot):NULL;
    *crop=b->crop.rect;
    pthread_mutex_unlock(&b->lock);
    return frame;
}

static MirrorFrameMetrics metricsLocked(const MirrorFrameBuffer *b,double now){
    return (MirrorFrameMetrics){
        .received=b->received,.displayed=b->displayed,.rejected=b->rejected,.replaced=b->replaced,
        .longGaps=b->longGaps,.lastArrival=b->lastArrival,.pending=b->pacer.count,.reserve=b->pacer.reserve,
        .needsPresentation=b->pacer.count || mirrorCropExpired(&b->crop,now)
    };
}

MirrorFrameMetrics mirrorFrameMetrics(MirrorFrameBuffer *b,double now){
    pthread_mutex_lock(&b->lock);
    MirrorFrameMetrics metrics=metricsLocked(b,now);
    pthread_mutex_unlock(&b->lock);
    return metrics;
}

MirrorFrameMetrics mirrorFrameCollectMetrics(MirrorFrameBuffer *b,Timing *decoded,Timing *pts){
    pthread_mutex_lock(&b->lock);
    *decoded=b->decoded;
    *pts=b->pts;
    b->decoded=(Timing){0};
    b->pts=(Timing){0};
    MirrorFrameMetrics metrics=metricsLocked(b,b->lastArrival);
    pthread_mutex_unlock(&b->lock);
    return metrics;
}
