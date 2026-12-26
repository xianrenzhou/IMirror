// Main-thread ownership: starting or stopping a mode reuses the same
// ordered release and exec path as changing a CoreDevice video profile.
static void selectDirect(BOOL enabled){
    if(mirror.closing || mirror.route.pending || !mirror.airplay.modeKey || mirror.sound.busy) return;
    if(enabled && !IMDirectStream.installed){
        mirrorNotice(@"exclamationmark.triangle",MirrorText(@"AirPlay receiver not installed"));
        return;
    }
    mirrorDirectSelect(&mirror.airplay,enabled);
    if(mirror.route.transport==MirrorTransportNetwork || mirror.source.direct) mirror.route.pending=YES;
}

static void directFallback(IMDirectEvent reason){
    if(mirror.closing || mirror.route.pending) return;
    NSLog(@"IMirror direct returning to standard transport reason=%ld",(long)reason);
    mirrorDirectRecordFailure(&mirror.airplay,reason);
    mirror.route.pending=YES;
}
static void reportDirectFallback(void){
    NSInteger reason=mirrorDirectTakeFailure(&mirror.airplay);
    if(!reason) return;
    mirrorNotice(@"wifi",reason==IMDirectWrongDevice?MirrorText(@"AirPlay device mismatch. Using standard Wi-Fi."):
        reason==IMDirectEnded?MirrorText(@"AirPlay ended. Using standard Wi-Fi."):
        MirrorText(@"AWDL unavailable. Using standard Wi-Fi."));
}

static void startDirect(void){
    IMDirectStream *stream=mirror.source.direct;
    IMDirectPanel *panel=[[IMDirectPanel alloc] initWithReceiver:stream.receiverName];
    mirror.directPanel=panel;
    panel.frame=mirror.window.contentView.bounds;
    [mirror.window.contentView addSubview:panel];
    panel.cancel=^{ selectDirect(NO); };
    panel.press=^BOOL(uint32_t usage,dispatch_block_t next){
        if(!mirrorDirectAllowsKey(&mirror.airplay,nowSec(),usage,next!=nil) || deviceNeedsAttention() ||
           mirror.route.pending || mirror.closing || mirror.route.inputPaused ||
           mirror.display.control.misses || mirror.window.attachedSheet ||
           !mirror.window.keyWindow || !NSApp.active) return NO;
        // Pairing never enters the macro recorder. Wait for each key-up and barrier.
        mirror.input.keyboardTouched=YES;
        uint64_t epoch=atomic_load(&mirror.input.keyboardEpoch);
        BOOL accepted=enqueueInput((Event){.kind=KeyKeyboard,.generation=atomic_load(&mirror.input.generation),
            .submit=nowSec(),.keyboardUsage=usage,.keyboardEpoch=epoch},nil);
        if(accepted && next) dispatch_group_notify(mirror.input.group,dispatch_get_main_queue(),^{
            if(epoch!=atomic_load(&mirror.input.keyboardEpoch)) [mirror.directPanel cancelFill];
            else next();
        });
        return accepted;
    };
    mirrorDirectBegin(&mirror.airplay,nowSec());
    stream.event=^(IMDirectEvent event,NSString *text){
        if(mirror.closing || mirror.route.pending) return;
        mirrorDirectSignal(&mirror.airplay,event,nowSec());
        switch(event){
            case IMDirectReady:
                NSLog(@"IMirror AWDL receiver ready");
                break;
            case IMDirectPIN:
                [mirror.directPanel showCode:text];
                break;
            case IMDirectVideo:
                [mirror.directPanel showCode:nil];
                NSLog(@"IMirror direct verified IPv6 peer and video on awdl0");
                break;
            default: directFallback(event); break;
        }
    };
    [stream start];
}

static void tickDirect(BOOL received){
    MirrorDirectAction action=mirrorDirectAdvance(&mirror.airplay,nowSec(),received,
        mirror.display.info.nativeSize,mirror.display.frameSize,mirrorFrameDisplayed(&mirror.frames));
    if(action & MirrorDirectClearPIN) [mirror.directPanel showCode:nil];
    if(action & MirrorDirectTimeout){ directFallback(IMDirectFailed); return; }
    if(action & MirrorDirectConnected){
        [mirror.directPanel removeFromSuperview];
        mirror.directPanel=nil;
        refreshTransportControls();
    }
    if(action & (MirrorDirectShowHint|MirrorDirectHideHint)){
        MirrorView *host=(MirrorView *)mirror.window.contentView;
        if((action & MirrorDirectShowHint) && !deviceNeedsAttention() && !mirror.route.pending){
            [host.notice showPlaybackHintForDevice:mirror.device.family];
            NSLog(@"IMirror AWDL playback notice");
        }else [host.notice dismissPlaybackHint];
    }
    if(!(action & MirrorDirectSample)) return;
    AudioSnapshot a=mirrorAudioSnapshot();
    MirrorFrameMetrics stats=mirrorFrameMetrics(&mirror.frames,nowSec());
    NSLog(@"IMirror AWDL frames=%llu displayed=%llu longGaps=%llu bytes=%llu audio=%llu played=%llu signal=%llu dropped=%llu output=%d",
          stats.received,stats.displayed,stats.longGaps,mirrorSourceBytes(&mirror.source),a.decoded,a.played,a.signalPlayed,a.dropped,mirrorOutputReady());
}
