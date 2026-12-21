// Adapted from ipb 0.6.0. See LICENSE-ipb.
#include "WindowGeometry.h"

static int inputRotation(void){
    return ipbInterfaceQuarter(mirror.display.info,mirror.device.capabilities.interfaceRotation);
}
static int displayRotation(void){
    return (inputRotation() + mirror.display.info.nativeQuarter) & 3;
}

// Before the first frame use a screen-fitting placeholder; afterwards lock to
// presentation dimensions. Reapply on format/screen changes, never per frame.
static void fitWindow(CGSize ratio){
    // Rotation must update the video layer even when AppKit keeps the window
    // the same size (full screen, or a 180-degree turn).
    [mirror.window.contentView setNeedsLayout:YES];
    NSScreen *screen=mirror.window.screen ?: NSScreen.mainScreen;
    if(!screen || (mirror.window.styleMask & NSWindowStyleMaskFullScreen)){
        [mirror.window.contentView layoutSubtreeIfNeeded];
        return;
    }
    NSRect visible=mirrorWorkArea(screen.visibleFrame);
    NSSize available=[mirror.window contentRectForFrameRect:visible].size;
    NSSize current=mirror.window.contentView.bounds.size;
    double height=MIN(current.height,available.height);
    height=MIN(height,available.width*ratio.height/ratio.width);
    if(height<=0) return;
    NSSize content=mirrorAspectSize(NSMakeSize(MIN(current.width,available.width),height),ratio);
    mirror.window.contentAspectRatio=ratio;
    if(!NSEqualSizes(current,content)) [mirror.window setContentSize:content];
    NSRect frame=mirror.window.frame;
    frame.origin.x=MAX(NSMinX(visible),MIN(frame.origin.x,NSMaxX(visible)-frame.size.width));
    frame.origin.y=MAX(NSMinY(visible),MIN(frame.origin.y,NSMaxY(visible)-frame.size.height));
    [mirror.window setFrame:frame display:YES];
    [mirror.window.contentView layoutSubtreeIfNeeded];
}

// Local shortcuts retain the existing aspect-ratio policy; only the requested size changes.
static void resizeMirror(BOOL actualSize){
    if(mirror.display.videoSize.width<=0 || mirror.display.videoSize.height<=0){ LOGE("resize: no video frame yet"); return; }
    NSScreen *screen=mirror.window.screen ?: NSScreen.mainScreen;
    if(!screen || (mirror.window.styleMask & NSWindowStyleMaskFullScreen)) return;
    NSRect visible=mirrorWorkArea(screen.visibleFrame);
    NSSize available=[mirror.window contentRectForFrameRect:visible].size;
    double scale=MIN(available.width/mirror.display.videoSize.width,available.height/mirror.display.videoSize.height);
    if(scale<=0) return;
    if(actualSize){
        double oneToOne=1.0/mirror.window.backingScaleFactor;
        if(oneToOne<=scale) scale=oneToOne;
        else LOGE("Actual Size exceeds the visible screen; using Zoom to Fit.");
    }
    [mirror.window setContentSize:NSMakeSize(mirror.display.videoSize.width*scale,mirror.display.videoSize.height*scale)];
    fitWindow(mirror.display.videoSize);
}

static void saveScreenshot(void){
    if(atomic_exchange(&mirror.display.saving,true)){ LOGE("screenshot: save already in progress; ignored"); return; }
    pthread_mutex_lock(&mirror.frames.lock);
    CVPixelBufferRef frame=mirror.frames.screenshot?CVPixelBufferRetain(mirror.frames.screenshot):NULL;
    CGRect crop=mirror.frames.crop.rect; // retain image and matching geometry in the same critical section
    pthread_mutex_unlock(&mirror.frames.lock);
    int quarter=mirror.display.quarter;
    if(!frame || quarter<0){ if(frame) CVPixelBufferRelease(frame); atomic_store(&mirror.display.saving,false); LOGE("screenshot: no video frame yet"); return; }
    if(!mirror.display.saves) mirror.display.saves=dispatch_group_create();
    dispatch_group_async(mirror.display.saves,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ @autoreleasepool {
        @try {
            CIImage *image=[CIImage imageWithCVPixelBuffer:frame];
            CIContext *context=[CIContext contextWithOptions:nil];
            // Core Image uses a bottom-left origin; this conversion only affects
            // pixel extraction, never the existing flipped-view HID mapping.
            CGRect region=CGRectMake(image.extent.origin.x+crop.origin.x,
                CGRectGetMaxY(image.extent)-CGRectGetMaxY(crop),crop.size.width,crop.size.height);
            const int directions[]={1,8,3,6};
            image=[[image imageByCroppingToRect:region] imageByApplyingOrientation:directions[quarter&3]];
            CGImageRef rendered=[context createCGImage:image fromRect:image.extent];
            NSBitmapImageRep *bitmap=rendered?[[NSBitmapImageRep alloc] initWithCGImage:rendered]:nil;
            if(rendered) CGImageRelease(rendered);
            NSData *png=[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            NSString *name=[NSString stringWithFormat:@"%@-%@.png",mirror.device.family,NSUUID.UUID.UUIDString];
            NSURL *directory=[[NSFileManager defaultManager] URLsForDirectory:NSPicturesDirectory inDomains:NSUserDomainMask].firstObject;
            NSError *error=nil;
            NSURL *destination=[directory URLByAppendingPathComponent:name];
            BOOL saved=png && destination &&
                [[NSFileManager defaultManager] createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:&error] &&
                [png writeToURL:destination options:NSDataWritingAtomic error:&error];
            dispatch_async(dispatch_get_main_queue(),^{
                mirrorNotice(saved?@"camera.fill":@"exclamationmark.triangle",saved?MirrorText(@"Screenshot saved to Pictures"):MirrorText(@"Couldn’t save screenshot"));
            });
        } @catch(NSException *exception){ LOGE("screenshot failed"); }
        @finally { CVPixelBufferRelease(frame); atomic_store(&mirror.display.saving,false); }
    }});
}

#include "Rotation.inc"

// Geometry changes end an old gesture on its original coordinates before a new
// transform is published. No queued event is reinterpreted or replayed.
static void publishDisplayInfo(IPBDisplayInfo info){
    if(info.displayID!=mirror.input.displayID){ fail(MirrorControlFailed,@"Primary display changed"); return; }
    BOOL changed=
        !CGSizeEqualToSize(info.nativeSize,mirror.display.info.nativeSize) ||
        ipbInterfaceQuarter(info,mirror.device.capabilities.interfaceRotation)!=inputRotation() ||
        info.nativeQuarter!=mirror.display.info.nativeQuarter;
    if(!changed){
        // Picking up a phone while its player stays in landscape must not
        // cancel an ongoing drag. Still remember the latest sensor state.
        pthread_mutex_lock(&mirror.frames.lock);
        mirror.display.info=info;
        pthread_mutex_unlock(&mirror.frames.lock);
        mirror.display.updating=NO;
        rotateDisplay(0);
        return;
    }
    mirror.display.updating=YES;
    releaseAllInput();
    dispatch_group_notify(mirror.input.group,dispatch_get_main_queue(),^{
        if(mirror.closing || atomic_load(&mirror.failure)) return;
        pthread_mutex_lock(&mirror.frames.lock);
        mirror.display.info=info;
        if(mirror.frames.crop.size.width>0) mirrorCropUseDisplay(&mirror.frames.crop,mirror.display.info.nativeSize);
        CGSize size=mirror.frames.crop.size; CGRect crop=mirror.frames.crop.rect;
        pthread_mutex_unlock(&mirror.frames.lock);
        if(size.width>0) applyContentGeometry(size,crop);
        LOGE("display: id=%llu native=%.0fx%.0f deviceQuarter=%d contentQuarter=%d",
            (unsigned long long)info.displayID,info.nativeSize.width,info.nativeSize.height,info.deviceQuarter,info.contentQuarter);
        mirror.display.updating=NO;
        rotateDisplay(0);
    });
}
static void suspendDirectInput(void){
    mirror.display.control.liveInput=false;
    releaseAllInput();
    pauseSessionControls();
}
static void checkLiveInput(double now,double lastVideo){
    if(!mirrorLiveInputAllowed(mirror.display.control,now,lastVideo))
        suspendDirectInput();
}

// A failed status read is not a failed HID action. Leave the current frame
// and audio running. Never submit a second rotation, key, or pointer gesture.
static void displayReadMissed(double started,BOOL missing){
    pthread_mutex_lock(&mirror.frames.lock);
    double video=mirror.frames.received ? mirror.frames.lastArrival : 0;
    pthread_mutex_unlock(&mirror.frames.lock);
    double audio=mirrorAudioSnapshot().lastDecoded;
    double now=nowSec();
    MirrorControlHealth *health=&mirror.display.control;
    BOOL lost=mirrorControlLost(health,started,now,video,audio);
    BOOL unchanged=missing && !mirror.display.updating && !mirror.display.pendingRotation &&
                   !mirror.display.rotationCheck && !deviceNeedsAttention();
    mirror.display.updating=NO;
    mirror.display.pendingRotation=0;
    mirror.display.rotationCheck=0;
    if(health->misses==1){
        health->liveInput=unchanged && mirror.device.lastUnlocked>0 && started-mirror.device.lastUnlocked<3;
        mirror.device.lastUnlocked=0;
        atomic_store(&mirror.sound.deadline,0);
        if(!mirrorLiveInputAllowed(*health,now,video)) suspendDirectInput();
        else refreshSoundControls();
    }else if(health->liveInput && (!unchanged || !mirrorLiveInputAllowed(*health,now,video))){
        suspendDirectInput();
    }
    if(health->misses<=2 || lost || health->misses%10==0)
        NSLog(@"Mirror display read missed count=%u elapsed=%.2f videoAge=%.2f audioAge=%.2f lost=%d liveInput=%d",
              health->misses,now-started,video?now-video:-1,audio?now-audio:-1,lost,health->liveInput);
    if(lost){
        fail(MirrorControlFailed,@"display service unavailable and media stalled");
        return;
    }
    if(health->misses==2 && !health->liveInput && !deviceNeedsAttention())
        mirrorNotice(@"arrow.triangle.2.circlepath",MirrorText(@"Restoring device control…"));
    mirror.device.metadataBusy=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,mirrorControlRetryMS(*health)*NSEC_PER_MSEC),
                   dispatch_get_main_queue(),^{
        mirror.device.metadataBusy=NO;
        refreshDisplay(nil);
    });
}

static void refreshDisplay(NSString *orientation){
    if(mirror.closing || atomic_load(&mirror.failure) || (orientation && controlPaused())) return;
    if(mirror.device.metadataBusy || mirror.display.updating){
        if(orientation) LOGE("rotation not submitted: display update in progress");
        return;
    }
    mirror.device.metadataBusy=YES;
    if(orientation){ mirror.display.updating=YES; releaseAllInput(); }
    // Only explicit rotation waits for releases, with the same bounded input
    // deadline. Read-only refreshes never depend on the HID queue becoming idle.
    dispatch_block_t query=^{ @autoreleasepool {
            NSString *error=nil,*rotationError=nil;
            if(orientation) [mirror.device.commands control:@[@"device",@"orientation",@"set",orientation] failure:&rotationError];
            double started=nowSec();
            NSDictionary *result=[mirror.device.commands displayInfo:&error];
            NSString *lockError=nil;
            NSDictionary *lock=result?[mirror.device.commands control:@[@"device",@"info",@"lockState"] failure:&lockError]:nil;
            IPBDisplayInfo info={0};
            if(result && !ipbParseDisplayInfo(result,&info)) error=@"invalid/unsupported primary display geometry";
            dispatch_async(dispatch_get_main_queue(),^{
                mirror.device.metadataBusy=NO;
                if(mirror.closing || atomic_load(&mirror.failure)) return;
                // CoreDevice may publish an incomplete screen snapshot during
                // migration. Never apply its geometry or repeat the request
                // that initiated a rotation. Re-read only the status.
                if(!result || (error && started<mirror.route.observeUntil)){
                    displayReadMissed(started,result==nil);
                    return;
                }
                if(error){ mirror.display.updating=NO; fail(MirrorControlFailed,error); return; }
                if(mirror.display.control.misses){
                    NSLog(@"Mirror display read recovered after %u misses",mirror.display.control.misses);
                    mirror.display.control=(MirrorControlHealth){0};
                }
                updateRotation(result,info.deviceQuarter,orientation!=nil,rotationError!=nil);
                refreshSessionControls(result,lock);
                publishDisplayInfo(info);
            });
    }};
    if(!orientation) dispatch_group_async(mirror.device.group,mirror.device.queue,query);
    else dispatch_group_async(mirror.device.group,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        // Input clipboard operations need the device command queue. Waiting on that queue
        // would form a cycle; only this bounded waiter waits for old releases.
        if(dispatch_group_wait(mirror.input.group,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC))){
            dispatch_async(dispatch_get_main_queue(),^{
                mirror.device.metadataBusy=NO; mirror.display.updating=NO;
                if(!mirror.closing) fail(MirrorControlFailed,@"rotation not sent: input release did not finish within 2s");
            });
        }else dispatch_group_async(mirror.device.group,mirror.device.queue,query);
    });
}
