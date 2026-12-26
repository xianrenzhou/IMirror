// Adapted from ipb 0.6.0. See LICENSE-ipb.
#import "../MirrorBridge.h"
#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreImage/CoreImage.h>
#import "../Media/MediaSession.h"
#include "../Media/VideoProfile.h"
#include <os/log.h>
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#include <uuid/uuid.h>
#include <string.h>
#include <errno.h>

#include <pthread.h>
#include <signal.h>
#include <math.h>
#include <unistd.h>
#include "Clock.h"
#import "../Media/AudioPlayer.h"

#define LOGE(...) do{ fprintf(stderr, "ipb-mirror: " __VA_ARGS__); fprintf(stderr,"\n"); }while(0)
#define DIE(code, ...) do{ fail((code), [NSString stringWithFormat:@"" __VA_ARGS__]); return (code); }while(0)

#include <stdatomic.h>
#include <fcntl.h>
#include "../Input/Reports.h"

#include "MirrorSessionState.h"
static MirrorSessionState mirror={
    .input={.lock=PTHREAD_MUTEX_INITIALIZER,.generation=1,.keyboardEpoch=1},
    .frames={.lock=PTHREAD_MUTEX_INITIALIZER},
    .display={.quarter=-1}, .sound={.percent=100}
};

static void mirrorNotice(NSString *symbol,NSString *message);
static void mirrorVolumeNotice(int percent);
static BOOL directKeyboard(void){ return mirror.device.capabilities.deviceKeyboard; }
static void pauseSessionControls(void);
static void refreshSessionControls(NSDictionary *screen,NSDictionary *lock);
static BOOL controlPaused(void){
    return mirror.route.inputPaused || (mirror.display.control.misses && !mirror.display.control.liveInput);
}
static BOOL deviceNeedsAttention(void){ return mirror.device.passcodeRequired || mirror.device.screenOff; }
int32_t MirrorRequestedVideoMbps(void){ return mirror.route.requestedMbps; }
static void applyContentGeometry(CGSize frameSize,CGRect crop);
static void refreshDisplay(NSString *orientation);

// Only the source location and code are public. Device errors can contain
// device identifiers or other private metadata.
#define fail(code,...) failAt((code),__FILE_NAME__,__LINE__,(__VA_ARGS__))
static void failAt(int code,const char *source,int line,NSString *reason){
    int none=0;
    if(atomic_compare_exchange_strong(&mirror.failure,&none,code))
        os_log_error(OS_LOG_DEFAULT,"Mirror failure %d at %{public}s:%d: %{private}@",code,source,line,reason);
}
static void mediaError(NSString *reason){
    pthread_mutex_lock(&mirror.input.lock); BOOL active=!mirror.input.stopping; pthread_mutex_unlock(&mirror.input.lock);
    if(active) fail(MirrorStreamFailed,reason);
}
#include "Timing.inc"
#include "../Input/InputLifecycle.inc"
#include "../Media/DeviceSound.inc"

static void armWatchdog(dispatch_source_t timer,double seconds){
    if(atomic_load(&mirror.watchdogExpired) && seconds>5) return;
    dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),DISPATCH_TIME_FOREVER,0);
}
static void requestClose(void){
    atomic_store(&mirror.sound.deadline,0);
    [mirror.device.commands cancel];
    if(mirror.closing) return;
    releaseAllInput();
    mirror.ready=NO; mirror.closing=YES;
    armWatchdog(mirror.watchdog,10);
}

void MirrorFinishSwitch(void){
    if(mirror.ready && !mirror.closing) requestClose();
}

// AppKit and its callbacks share this single session. The media, audio and
// crop implementations are independent translation units.
#include "../UI/Display.inc"
#include "../Media/FramePipeline.inc"
#include "../Input/MacroController.inc"
#include "../UI/MirrorView.inc"
#include "../UI/MirrorWindow.inc"
#include "../Connection/Handoff.inc"

// Main-thread feedback belongs to this mirror only. No message text is logged.
static MirrorNoticeView *currentNotice(void){
    MirrorView *view=(MirrorView *)mirror.window.contentView;
    return !mirror.closing && [view isKindOfClass:MirrorView.class] ? view.notice : nil;
}
static void mirrorNotice(NSString *symbol,NSString *message){
    [currentNotice() showMessage:message symbol:symbol];
}
static void mirrorVolumeNotice(int percent){ [currentNotice() showVolume:percent]; }

static void tickSession(void){
    if(atomic_load(&mirror.failure)) requestClose();
    if(mirror.route.pending && !mirror.closing){
        mirror.route.reconnect=YES;
        requestClose();
    }

    pthread_mutex_lock(&mirror.frames.lock);
    double last=mirror.frames.lastArrival; BOOL received=mirror.frames.received>0;
    // Fallback when the layer wasn't ready, or AppKit is tracking events.
    BOOL retry=mirror.frames.latest || mirrorCropExpired(&mirror.frames.crop,nowSec());
    pthread_mutex_unlock(&mirror.frames.lock);
    // Device screens can stop publishing while static, then resume on input.
    // Explicit media/connection errors still fail; silence only bounds first frame.
    if(!received && !deviceNeedsAttention() && nowSec()-last>12){ fail(MirrorFirstFrameTimeout,@"no initial media frame within 12s"); requestClose(); }
    if(!mirror.closing){
        if(mirror.display.control.liveInput) checkLiveInput(nowSec(),received?last:0);
        if(mirror.route.observeUntil) updateHandoffInput(nowSec(),received?last:0,mirrorAudioSnapshot().lastDecoded);
        if(retry || mirror.display.layer.status==AVQueuedSampleBufferRenderingStatusFailed) presentLatest();
        [mirror.input.macros tickAt:nowSec()];
        timingReport();
    }
    if(mirror.closing){
        [NSApp stop:nil];
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined
            location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
            context:nil subtype:0 data1:0 data2:0] atStart:YES];
    }
}

static void runSessionLoop(void){
    NSTimer *displayTimer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){ refreshDisplay(nil); }];
    [[NSRunLoop mainRunLoop] addTimer:displayTimer forMode:NSRunLoopCommonModes];
    NSTimer *soundTimer=nil;
    if(mirrorAudioAvailable() && mirror.sound.handoff.pending){
        soundTimer=[NSTimer timerWithTimeInterval:.2 repeats:YES block:^(NSTimer *t){
            if(mirror.frames.displayed && !mirror.route.pending && !mirror.closing) checkConnectionSound();
            if(!mirror.sound.handoff.pending || mirror.closing) [t invalidate];
        }];
        [NSRunLoop.mainRunLoop addTimer:soundTimer forMode:NSRunLoopCommonModes];
    }
    NSTimer *timer=[NSTimer timerWithTimeInterval:1.0/120 repeats:YES block:^(NSTimer *t){
        @try { tickSession(); }
        @catch(NSException *e){ fail(MirrorRuntimeFailed,[NSString stringWithFormat:@"GUI exception: %@",e]); requestClose(); [NSApp stop:nil]; }
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    @try { [NSApp run]; }
    @finally {
        [timer invalidate];
        [displayTimer invalidate];
        [soundTimer invalidate];
    }
}

static int runMirror(MirrorInitialDisplay *initial,const char *utun,const char *rxip,const char *txip){
    const char *dev=initial.identifier.UTF8String;
    uuid_t deviceUUID; if(!dev || uuid_parse(dev,deviceUUID)) DIE(MirrorRuntimeFailed,"invalid CoreDevice UUID");
    mirror.device.identifier=initial.identifier;
    mirror.device.commands=[[MirrorDeviceCommand alloc] initWithIdentifier:mirror.device.identifier];
    NSDictionary *displayResult=initial.metadata;
    if(!ipbParseDisplayInfo(displayResult,&mirror.display.info))
        DIE(MirrorControlFailed,"invalid/unsupported primary display geometry");
    mirror.device.queue=dispatch_queue_create("ipb.mirror.device-control",DISPATCH_QUEUE_SERIAL);
    mirror.device.group=dispatch_group_create();
    loadSoundPreferences();
    mirror.frames.newestPTS=kCMTimeInvalid;
    // Keep the lock check on the serial control queue, but let it overlap
    // audio/video setup. Never accept input until the check completes.
    __block NSDictionary *lock=nil;
    dispatch_group_async(mirror.device.group,mirror.device.queue,^{
        NSString *lockError=nil;
        lock=[mirror.device.commands control:@[@"device",@"info",@"lockState"] failure:&lockError];
    });
    MediaConfiguration options={
        .device=dev,.interface=utun,.host=rxip,.peer=txip,.transport=mirror.route.transport,
        .standardVideo=mirror.route.compatible,.volume=mirror.sound.muted?0:mirror.sound.percent,.videoMbps=mirror.route.mbps
    };
    int mediaStatus=mirrorMediaOpen(options,receiveFrame,mediaError);
    if(mediaStatus) return mediaStatus;

    mirror.input.queue=dispatch_queue_create("ipb.mirror.input",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    mirror.input.group=dispatch_group_create();
    ipb_bounded_sender_init(&mirror.input.reports);
    ipb_bounded_sender_init(&mirror.input.buttons);
    mirror.input.sendersInitialized=YES;
    if(mirror.display.info.displayID>UINT32_MAX) DIE(MirrorControlFailed,"Unsupported display id");
    mirror.input.displayID=(uint32_t)mirror.display.info.displayID;
    mirror.trace.start=mirror.trace.last=nowSec();
    atomic_store(&mirror.trace.enabled,[NSProcessInfo.processInfo.environment[@"IPADMIRROR_TIMING"] isEqual:@"1"]);
    startFrameDelivery();
    if(dispatch_group_wait(mirror.device.group,dispatch_time(DISPATCH_TIME_NOW,7*NSEC_PER_SEC)))
        DIE(MirrorControlFailed,"lock state check timed out");
    updateRotation(displayResult,mirror.display.info.deviceQuarter,NO,NO);
    createWindow(); mirror.ready=YES;
    refreshSessionControls(displayResult,lock);
    if(mirror.route.mbps && mirrorNegotiatedMbps()!=mirror.route.mbps && !deviceNeedsAttention()){
        NSString *note=mirrorNegotiatedMbps() ?
            [NSString stringWithFormat:MirrorText(@"Device selected %d Mbps"),mirrorNegotiatedMbps()] : MirrorText(@"The device didn’t confirm the bitrate");
        mirrorNotice(@"speedometer",note);
    }
    dispatch_source_set_timer(mirror.watchdog,DISPATCH_TIME_FOREVER,DISPATCH_TIME_FOREVER,0);
    runSessionLoop();
    requestClose();
    return atomic_load(&mirror.failure);
}

static void shutdownMirror(void){
    // Keep the watchdog active through the ordered input and media shutdown.
    armWatchdog(mirror.watchdog,10);
    if(mirror.device.group && dispatch_group_wait(mirror.device.group,dispatch_time(DISPATCH_TIME_NOW,7*NSEC_PER_SEC)))
        fail(MirrorShutdownTimeout,@"device-control drain exceeded shutdown deadline");
    uint64_t senderDeadline=ipb_bounded_now_ns()+5ull*NSEC_PER_SEC;
    // Clipboard completion publishes on main. Keep servicing that callback while
    // closing; producers already reject new input. A blocking group wait deadlocks it.
    while(mirror.input.group && dispatch_group_wait(mirror.input.group,DISPATCH_TIME_NOW) && ipb_bounded_now_ns()<senderDeadline)
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    if(mirror.input.group && dispatch_group_wait(mirror.input.group,DISPATCH_TIME_NOW))
        fail(MirrorShutdownTimeout,@"input drain exceeded 5s; device release is NOT guaranteed");
    // requestClose() has already queued the ordered UP. Do not close admission
    // until that worker has had its bounded chance to submit the release.
    pthread_mutex_lock(&mirror.input.lock);
    mirror.input.stopping=YES;
    pthread_mutex_unlock(&mirror.input.lock);
    stopFrameDelivery();
    bool inputIdle=true,buttonIdle=true;
    if(mirror.input.sendersInitialized){
        inputIdle=ipb_bounded_sender_close(&mirror.input.reports,senderDeadline);
        buttonIdle=ipb_bounded_sender_close(&mirror.input.buttons,senderDeadline);
    }
    if(!inputIdle || !buttonIdle)
        fail(MirrorShutdownTimeout,@"HID sender drain exceeded shutdown deadline; device release is NOT guaranteed");
    if(mirror.display.saves && dispatch_group_wait(mirror.display.saves,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)))
        fail(MirrorScreenshotTimeout,@"screenshot save exceeded 5s during shutdown");
    mirrorMediaClose();
    [mirror.display.layer flushAndRemoveImage];
}

int MirrorRun(MirrorInitialDisplay *initial, NSString *interface, NSString *host, NSString *peer, NSString *displayName, NSString *family, MirrorTransport transport, BOOL compatibleVideo, int32_t videoMbps, const void *input, void (^choose)(NSWindow *, BOOL)) {
    mirror.input.handle=input;
    mirror.device.name=[displayName copy];
    mirror.route.transport=transport;
    mirror.route.compatible=compatibleVideo;
    mirror.route.mbps=mirrorVideoRateSupported(videoMbps) ? videoMbps : 0;
    mirror.route.requestedMbps=0;
    mirrorSetFamily(&mirror.device,family);
    mirror.chooseDevice=[choose copy];
    signal(SIGPIPE,SIG_IGN);

    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    dispatch_queue_t watchdogQueue=dispatch_queue_create("ipb.mirror.watchdog",DISPATCH_QUEUE_SERIAL);
    dispatch_source_t watchdog=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,watchdogQueue);
    dispatch_source_set_event_handler(watchdog,^{
        if(atomic_exchange(&mirror.watchdogExpired,true))
            _Exit(MirrorShutdownTimeout);
        fail(MirrorShutdownTimeout,@"watchdog expired during setup/collection/shutdown; device release is NOT guaranteed");
        armWatchdog(watchdog,5);
        dispatch_async(dispatch_get_main_queue(),^{ requestClose(); });
    });
    mirror.watchdog=watchdog;
    armWatchdog(watchdog,45); dispatch_resume(watchdog);
    signal(SIGINT,SIG_IGN); signal(SIGTERM,SIG_IGN);
    dispatch_source_t interrupt=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,SIGINT,0,watchdogQueue);
    dispatch_source_t terminate=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,SIGTERM,0,watchdogQueue);
    dispatch_source_set_event_handler(interrupt,^{ fail(130,@"SIGINT"); dispatch_async(dispatch_get_main_queue(),^{ requestClose(); }); });
    dispatch_source_set_event_handler(terminate,^{ fail(143,@"SIGTERM"); dispatch_async(dispatch_get_main_queue(),^{ requestClose(); }); });
    dispatch_resume(interrupt); dispatch_resume(terminate);
    int result;
    @try {
        result=runMirror(initial,interface.UTF8String,host.UTF8String,peer.UTF8String);
    } @catch(NSException *exception) {
        fail(MirrorRuntimeFailed,exception.name); result=MirrorRuntimeFailed;
    }
    requestClose();
    [(MirrorDelegate *)mirror.window.delegate finishRemembering];
    shutdownMirror();
    mirror.chooseDevice=nil;
    [mirror.window orderOut:nil];
    dispatch_source_cancel(interrupt);
    dispatch_source_cancel(terminate);
    dispatch_source_cancel(watchdog);

    if(!result) result=atomic_load(&mirror.failure);
    if(result) NSLog(@"IMirror error %d",result);
    int outcome=mirrorSessionResult(result,mirror.route.reconnect,mirrorDesktopProfile(),
                                    mirror.frames.received!=0,atomic_load(&mirror.input.abandoned)!=0);
    if(outcome==MirrorReconnectTransport && mirror.route.requestedMbps) return MirrorReconnectRate;
    if(outcome==MirrorReconnectStandard)
        NSLog(@"Mirror desktop setup failed, reopening with standard video");
    return outcome;
}
