// Only an observation for this session may replace its active transport.
static BOOL activeRouteOwner(NSString *identifier){
    return !mirror.closing && !atomic_load(&mirror.failure) && [mirror.device.identifier isEqual:identifier];
}
void MirrorTunnelRemoved(NSString *identifier){
    NSCAssert(NSThread.isMainThread,@"Tunnel updates require the main thread");
    if(!activeRouteOwner(identifier)) return;
    NSLog(@"Mirror active tunnel removed");
    mirror.route.pending=YES;
}
// Apply a policy transition once, on the main thread. Neither input nor
// audio needs to know how tunnel migration or media liveness is detected.
static void updateHandoffInput(double now,double video,double audio){
    MirrorInputTransition change=mirrorObserveLink(&mirror.route,now,video,audio);
    if(change==MirrorKeepInput) return;
    if(change==MirrorPauseInput){
        mirrorSoundCancelRequest(&mirror.sound);
        mirrorReleaseAll(&mirror.input);
        pauseSessionControls();
    }else refreshSoundControls();
    NSLog(@"Mirror handoff input paused=%d",change==MirrorPauseInput);
}

static void continueMedia(MirrorLinkChange change){
    retuneFrameDelivery(mirror.route.transport);
    mirrorAudioChangeRoute(mirror.route.transport==MirrorTransportNetwork);
    mirrorInputExtendDeadline(&mirror.input,(uint64_t)(change.graceSeconds*NSEC_PER_SEC));
    double now=nowSec();
    MirrorFrameMetrics video=mirrorFrameMetrics(&mirror.frames,now);
    AudioSnapshot audio=mirrorAudioSnapshot();
    updateHandoffInput(now,video.received?video.lastArrival:0,audio.lastDecoded);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if(mirror.closing || mirror.route.pending) return;
        uint64_t frames=mirrorFrameMetrics(&mirror.frames,nowSec()).received-video.received;
        NSLog(@"Mirror continued stream frames=%llu audio=%llu",frames,mirrorAudioSnapshot().decoded-audio.decoded);
    });
}

void MirrorUpdateTransport(NSString *identifier,MirrorTransport transport,BOOL sameTunnel){
    NSCAssert(NSThread.isMainThread,@"Transport updates require the main thread");
    if(!activeRouteOwner(identifier)) return;
    MirrorLinkChange change=mirrorChangeLink(&mirror.route,transport,sameTunnel,mirror.source.direct!=nil,nowSec());
    NSLog(@"Mirror transport changed usb=%d keep=%d",transport==MirrorTransportWired,change.keepStream);
    if(change.keepStream) continueMedia(change);
    mirrorReleaseTransitionGestures(&mirror.input);
    refreshTransportControls();
}
