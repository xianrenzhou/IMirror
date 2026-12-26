// Adapted from ipb 0.6.0. See LICENSE-ipb.
// Adapt the session's display and timing callbacks to the frame queue.
static void receiveFrame(CMSampleBufferRef sb){
    if(mirrorFrameSubmit(&mirror.frames,sb,nowSec(),atomic_load(&mirror.trace.enabled)))
        NSLog(@"Mirror video first frame (%@)",mirror.device.family);
}

static void applyContentGeometry(CGSize frameSize,CGRect crop){
    if(!CGSizeEqualToSize(mirror.display.frameSize,frameSize) || !CGRectEqualToRect(mirror.display.contentRect,crop) || mirror.display.quarter!=displayRotation()){
        mirror.display.frameSize=frameSize; mirror.display.contentRect=crop; mirror.display.quarter=displayRotation();
        mirror.display.videoSize=(mirror.display.quarter&1)?CGSizeMake(crop.size.height,crop.size.width):crop.size;
        fitWindow(mirror.display.videoSize);
    }
}
static void presentLatest(BOOL refresh){
    // The display link is only needed to smooth jitter. Otherwise a
    // coalesced callback still presents USB and wireless frames immediately.
    if(mirror.display.layer.status==AVQueuedSampleBufferRenderingStatusFailed){
        fail(MirrorStreamFailed,[NSString stringWithFormat:@"display layer failed: %@",mirror.display.layer.error]); return;
    }
    double now=nowSec();
    MirrorFramePlan plan=mirrorFramePlan(&mirror.frames,now);
    CADisplayLink *link=mirror.frames.refresh;
    if(refresh || (plan.paced && link.paused)) mirror.frames.lastRefresh=now;
    if(link && link.paused==plan.paced) link.paused=!plan.paced;
    // AppKit can suspend refresh callbacks when the window is covered.
    // The session timer drains the queue in that case, including its last frame.
    if(plan.paced && link && !refresh && !plan.expired && now-mirror.frames.lastRefresh<.040) return;
    if(!mirror.display.layer.readyForMoreMediaData){
        if(atomic_load(&mirror.trace.enabled)) mirror.trace.samples.busy++;
        return;
    }
    // Allow a small phase tolerance between the source and the Mac display.
    MirrorFramePresentation frame=mirrorFrameTake(&mirror.frames,now+(refresh?.004:0));
    CGSize frameSize=frame.geometry.size;
    CGRect crop=frame.geometry.crop;
    if(!frame.sample){
        // A static stream may stop sending before the 2s deadline. Apply the
        // frozen crop to its already displayed frame without waiting for motion.
        if(frameSize.width>0 && CGSizeEqualToSize(mirror.display.frameSize,frameSize)) applyContentGeometry(frameSize,crop);
        return;
    }
    double picked=0;
    if(atomic_load(&mirror.trace.enabled)){
        picked=nowSec();
        measure(&mirror.trace.samples.wait,picked-frame.arrival);
    }
    OSStatus status;
    CMSampleBufferRef copy=mirrorFrameCopyForDisplay(frame.sample,&status);
    CFRelease(frame.sample);
    if(!copy){ fail(MirrorStreamFailed,[NSString stringWithFormat:@"sample copy failed: %d",(int)status]); return; }
    if(frameSize.width<=0 || frameSize.height<=0 || CGRectIsEmpty(crop)){
        CFRelease(copy); fail(MirrorStreamFailed,@"invalid video/content dimensions"); return;
    }
    applyContentGeometry(frameSize,crop);
    [mirror.display.layer enqueueSampleBuffer:copy]; CFRelease(copy);
    if(picked){
        double sent=nowSec();
        if(mirror.trace.shown) measure(&mirror.trace.samples.shown,sent-mirror.trace.shown);
        measure(&mirror.trace.samples.render,sent-picked);
        mirror.trace.shown=sent;
    }
    mirrorFrameDidDisplay(&mirror.frames);
}

@interface MirrorRefreshClock : NSObject
@end
@implementation MirrorRefreshClock
- (void)displayTick:(CADisplayLink *)link {
    if(!mirror.ready || mirror.closing || atomic_load(&mirror.failure)) return;
    @try { presentLatest(YES); }
    @catch(NSException *e){ fail(MirrorRuntimeFailed,@"Video refresh failed"); }
}
@end

static void attachFrameClock(void){
    mirror.frames.refresh=[mirror.window displayLinkWithTarget:[MirrorRefreshClock new] selector:@selector(displayTick:)];
    mirror.frames.refresh.paused=YES;
    [mirror.frames.refresh addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static void retuneFrameDelivery(MirrorTransport route){
    BOOL adaptive=mirrorFrameBuffering(&mirror.frames) && route==MirrorTransportNetwork;
    mirrorFrameRetune(&mirror.frames,adaptive);
    if(!adaptive) mirror.frames.refresh.paused=YES;
}

static BOOL toggleFrameBuffering(void){
    if(!mirror.frames.bufferKey) return NO;
    mirror.frames.buffering=!mirror.frames.buffering;
    [NSUserDefaults.standardUserDefaults setBool:!mirror.frames.buffering forKey:mirror.frames.bufferKey];
    retuneFrameDelivery(mirror.route.transport);
    NSLog(@"Mirror adaptive video buffering=%d",mirror.frames.buffering);
    return YES;
}

static void startFrameDelivery(void){
    mirror.frames.bufferKey=[@"DisableWirelessBuffering." stringByAppendingString:mirror.device.identifier];
    mirror.frames.buffering=![NSUserDefaults.standardUserDefaults boolForKey:mirror.frames.bufferKey];
    retuneFrameDelivery(mirror.route.transport);
    mirrorFrameStart(&mirror.frames,mirror.display.info.nativeSize,
        mirror.source.direct?MirrorAirPlayFrame:MirrorDeviceFrame,nowSec(),^{
            if(!mirror.ready || mirror.closing || atomic_load(&mirror.failure)) return;
            @try { presentLatest(NO); }
            @catch(NSException *e){ fail(MirrorRuntimeFailed,@"Video presentation failed"); }
        });
}

static void stopFrameDelivery(void){
    [mirror.frames.refresh invalidate];
    mirror.frames.refresh=nil;
    mirrorFrameStop(&mirror.frames);
}
