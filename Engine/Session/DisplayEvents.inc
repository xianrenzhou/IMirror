// Adapted from ipb 0.6.0. See LICENSE-ipb.
#include "../UI/WindowGeometry.h"

static int inputRotation(void){
    return ipbInterfaceQuarter(mirror.display.info,mirror.device.capabilities.interfaceRotation);
}
static int displayRotation(void){
    // Screen Mirroring publishes already-oriented video. Touch still uses
    // the physical digitizer orientation from CoreDevice.
    if(mirror.source.direct) return 0;
    return (inputRotation() + mirror.display.info.nativeQuarter) & 3;
}

#import "../UI/MirrorWindow.h"
static void fitWindow(CGSize ratio){ mirrorFitWindow(mirror.window,ratio); }
static void resizeMirror(BOOL actualSize){ mirrorResizeWindow(mirror.window,mirror.display.videoSize,actualSize); }

#import "../Media/FrameImage.h"

static void saveScreenshot(void){
    if(atomic_exchange(&mirror.display.saving,true)){ LOGE("screenshot: save already in progress; ignored"); return; }
    CGRect crop;
    CVPixelBufferRef frame=mirrorFrameCopyImage(&mirror.frames,&crop);
    int quarter=mirror.display.quarter;
    if(!frame || quarter<0){ if(frame) CVPixelBufferRelease(frame); atomic_store(&mirror.display.saving,false); LOGE("screenshot: no video frame yet"); return; }
    if(!mirror.display.saves) mirror.display.saves=dispatch_group_create();
    dispatch_group_async(mirror.display.saves,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ @autoreleasepool {
        @try {
            CGImageRef rendered=renderMirrorFrame(frame,crop,quarter);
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
        mirror.display.info=info;
        mirror.display.updating=NO;
        rotateDisplay(0);
        return;
    }
    mirror.display.updating=YES;
    releaseAllInput();
    dispatch_group_notify(mirror.input.group,dispatch_get_main_queue(),^{
        if(mirror.closing || atomic_load(&mirror.failure)) return;
        mirror.display.info=info;
        MirrorFrameGeometry geometry=mirrorFrameUpdateDisplay(&mirror.frames,info.nativeSize);
        if(geometry.size.width>0) applyContentGeometry(geometry.size,geometry.crop);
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
    MirrorFrameMetrics frames=mirrorFrameMetrics(&mirror.frames,nowSec());
    double video=frames.received ? frames.lastArrival : 0;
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
        mirrorSoundCancelRequest(&mirror.sound);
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
