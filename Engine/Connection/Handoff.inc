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
// While the same tunnel migrates, a media gap can leave input faster than
// the remote HID service. Never accumulate new gestures against a frozen
// frame. A static screen alone (no audio clock) does not establish a gap.
static void updateHandoffInput(double now,double video,double audio){
    if(!mirror.route.observeUntil) return;
    if(now>=mirror.route.observeUntil) mirror.route.observeUntil=0;
    BOOL pause=mirror.route.observeUntil && video>0 && audio>0 && now-MAX(video,audio)>.25;
    if(mirror.route.inputPaused==pause) return;
    mirror.route.inputPaused=pause;
    if(pause){
        atomic_store(&mirror.sound.deadline,0);
        releaseAllInput();
        pauseSessionControls();
    }else refreshSoundControls();
    NSLog(@"Mirror handoff input paused=%d",pause);
}
void MirrorUpdateTransport(NSString *identifier, MirrorTransport transport, BOOL sameTunnel){
    NSCAssert(NSThread.isMainThread,@"Transport updates require the main thread");
    if(!activeRouteOwner(identifier)) return;
    // The negotiated video profile belongs to the session. A change of
    // physical link alone doesn't invalidate its bound sockets or HID service.
    if(mirrorNeedsNewStream(transport,sameTunnel)) mirror.route.pending=YES;
    NSLog(@"Mirror transport changed usb=%d keep=%d",transport==MirrorTransportWired,!mirror.route.pending);
    if(!mirror.route.pending){
        mirrorAudioChangeRoute(transport==MirrorTransportNetwork);
        pthread_mutex_lock(&mirror.frames.lock);
        uint64_t before=mirror.frames.received;
        double lastVideo=before ? mirror.frames.lastArrival : 0;
        pthread_mutex_unlock(&mirror.frames.lock);
        AudioSnapshot snapshot=mirrorAudioSnapshot();
        uint64_t packets=snapshot.decoded;
        double now=nowSec();
        mirror.route.observeUntil=now+4.5;
        if(mirror.input.sendersInitialized)
            atomic_store(&mirror.input.reports.handoffUntil,ipb_bounded_now_ns()+4500ull*NSEC_PER_MSEC);
        updateHandoffInput(now,lastVideo,snapshot.lastDecoded);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            if(mirror.closing || mirror.route.pending) return;
            pthread_mutex_lock(&mirror.frames.lock);
            uint64_t frames=mirror.frames.received-before;
            pthread_mutex_unlock(&mirror.frames.lock);
            NSLog(@"Mirror continued stream frames=%llu audio=%llu",frames,mirrorAudioSnapshot().decoded-packets);
        });
    }
    if(mirror.input.scroll.timer) releaseScroll(nowSec());
    if(mirror.input.pointer.wheelDragging) releaseMouse(nowSec());
    mirror.route.transport=transport;
    refreshTransportControls();
}
