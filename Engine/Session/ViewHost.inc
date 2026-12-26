// The application owns a single, process-lifetime session. Only this adapter
// translates its state into values and commands understood by MirrorView.
@interface IMViewHost : NSObject <MirrorViewHost> @end
@implementation IMViewHost
- (MirrorInputState *)input { return &mirror.input; }
- (const MirrorDisplayState *)display { return &mirror.display; }
- (NSString *)name { return mirror.device.name; }
- (NSString *)family { return mirror.device.family; }
- (MirrorDeviceCapabilities)capabilities { return mirror.device.capabilities; }
- (int)inputRotation { return inputRotation(); }
- (NSString *)rotationHint { return rotationHint(); }
- (MirrorViewStatus)status {
    return (MirrorViewStatus){
        .transport=mirror.route.transport,.ready=mirror.ready,.closing=mirror.closing,
        .failed=atomic_load(&mirror.failure)!=0,.pending=mirror.route.pending,
        .paused=controlPaused(),.attention=deviceNeedsAttention(),
        .direct=mirror.source.direct!=nil,.directReady=mirror.airplay.ready,
        .desktop=mirror.source.desktop,.buffering=mirrorFrameBuffering(&mirror.frames),
        .screenOff=mirror.device.screenOff,.passcodeRequired=mirror.device.passcodeRequired,
        .negotiatedMbps=mirror.source.negotiatedMbps
    };
}
- (MirrorSoundStatus)sound {
    return (MirrorSoundStatus){
        .linked=mirror.sound.linked,.canLink=mirror.sound.linkKey!=nil,
        .muted=mirror.sound.muted,.busy=mirror.sound.busy,
        .pending=mirror.sound.handoff.pending,.percent=mirror.sound.percent
    };
}
- (MirrorMeterSnapshot)meter {
    MirrorFrameMetrics frames=mirrorFrameMetrics(&mirror.frames,nowSec());
    return (MirrorMeterSnapshot){.closing=mirror.closing,.displayed=frames.displayed,
        .received=frames.received,.longGaps=frames.longGaps,.direct=mirror.source.direct!=nil,
        .bytes=mirrorSourceBytes(&mirror.source),.socket=mirror.source.socket};
}
- (BOOL)audioAvailable { return mirrorAudioAvailable(); }
- (BOOL)canChangeSound { return canChangeSound(); }
- (BOOL)recentSound { return recentMirrorSound(); }
- (BOOL)outputReady { return mirrorOutputReady(); }
- (double)lastDecoded { return mirrorAudioSnapshot().lastDecoded; }
- (double)lastPlayedSignal { return mirrorAudioSnapshot().lastPlayedSignal; }
- (BOOL)directInstalled { return IMDirectStream.installed; }
- (BOOL)directPreferred { return mirrorDirectPreferred(&mirror.airplay); }
- (BOOL)hasPairing { return [IMDirectIdentity forDevice:mirror.device.identifier].hasPairing; }
- (void)chooseIn:(NSWindow *)parent separate:(BOOL)separate { mirror.chooseDevice(parent,separate); }
- (void)cancelSoundRequest { mirrorSoundCancelRequest(&mirror.sound); }
- (void)togglePlayback { toggleMacPlayback(); }
- (void)adjustVolumeUp:(BOOL)up { adjustMirrorVolume(up); }
- (BOOL)toggleSoundLink { return mirrorSoundToggleLink(&mirror.sound); }
- (void)selectDirect:(BOOL)enabled { selectDirect(enabled); }
- (BOOL)forgetPairing {
    // Drain the private pipe before removing the registration. A late
    // client packet must never recreate a pairing the user just removed.
    if(mirror.source.direct){
        mirror.route.pending=YES;
        [mirror.source.direct stop];
    }
    return [[IMDirectIdentity forDevice:mirror.device.identifier] forget];
}
- (void)selectRate:(int32_t)rate {
    if(mirrorSelectRate(&mirror.route,rate,mirror.source.negotiatedMbps))
        NSLog(@"Mirror user selected video rate=%d usb=%d",rate,mirror.route.transport==MirrorTransportWired);
}
- (BOOL)toggleBuffering { return toggleFrameBuffering(); }
- (void)rotate:(int)delta { rotateDisplay(delta); }
- (void)saveScreenshot { saveScreenshot(); }
- (void)resizeActual:(BOOL)actual { resizeMirror(actual); }
- (void)prepareMacros {
    if(mirror.input.macros) return;
    NSURL *support=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    IMMacroStore *store=[[IMMacroStore alloc] initWithRoot:[support URLByAppendingPathComponent:@"IMirror/Macros"]
                                                   device:mirror.device.identifier];
    mirror.input.macros=[[IMMacroController alloc] initWithStore:store];
}
@end

static MirrorView *makeMirrorView(NSRect frame){
    return [[MirrorView alloc] initWithFrame:frame host:[IMViewHost new]];
}
