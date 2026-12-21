extern int32_t MirrorSetDeviceMediaMute(const void *,int32_t,double,int32_t (*)(double));
static void refreshSoundControls(void);

static void armConnectionSound(void){
    mirror.sound.handoff.pending=mirror.sound.linked;
    mirror.sound.handoff.activeWindows=0;
    mirror.sound.handoff.previousSignal=mirrorAudioSnapshot().signalPlayed;
}

static void loadSoundPreferences(void){
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    mirror.sound.muteKey=@"MutePadAudio";
    mirror.sound.linkKey=nil; mirror.sound.linked=false;
    mirror.sound.levelKey=nil; mirror.sound.percent=100;
    if(mirror.device.capabilities.linkedSound && mirror.device.identifier.length){
        NSString *identifier=mirror.device.identifier.uppercaseString;
        mirror.sound.linkKey=[@"MirrorVolumePair." stringByAppendingString:identifier];
        mirror.sound.linked=[prefs boolForKey:mirror.sound.linkKey];
        mirror.sound.levelKey=[@"MirrorPlaybackPercent." stringByAppendingString:identifier];
        NSInteger savedPercent=[prefs integerForKey:mirror.sound.levelKey];
        if(mirror.sound.linked && savedPercent>=5 && savedPercent<=100) mirror.sound.percent=(int)savedPercent;
        mirror.sound.muteKey=[@"MirrorMacMuted." stringByAppendingString:identifier];
        if(![prefs objectForKey:mirror.sound.muteKey]){
            // iPhones previously shared MutePadAudio. Only the iPad had a
            // legacy route preference in 3.6.0.
            BOOL muted=[prefs boolForKey:@"MutePadAudio"];
            if(mirror.device.capabilities.migrateLegacySound){
                NSString *oldLink=[@"MacOnlyAudio." stringByAppendingString:identifier];
                NSString *oldRoute=[@"MirrorAudioRoute." stringByAppendingString:identifier];
                NSInteger saved=[prefs boolForKey:oldLink] ? [prefs integerForKey:oldRoute] : 0;
                if(saved>=1 && saved<=4) muted=saved==1;
                [prefs removeObjectForKey:oldLink];
                [prefs removeObjectForKey:oldRoute];
            }
            [prefs setBool:muted forKey:mirror.sound.muteKey];
        }
    }
    mirror.sound.muted=[prefs boolForKey:mirror.sound.muteKey];
    armConnectionSound();
}

static bool canChangeSound(void){
    return mirror.ready && !mirror.closing && !atomic_load(&mirror.failure) && mirrorAudioAvailable() &&
        !mirror.sound.busy;
}

// A player can treat even an ordinary keyboard arrow as a volume button.
// Guard from the first decoded signal, including prefill and short speech gaps.
static bool recentMirrorSound(void){
    AudioSnapshot snapshot=mirrorAudioSnapshot();
    double last=MAX(snapshot.lastDecodedSignal,snapshot.lastPlayedSignal);
    return last>0 && nowSec()-last<2;
}

static void adjustMirrorVolume(bool up){
    if(!canChangeSound() || mirror.sound.muted || !mirror.sound.linked) return;
    // Keep a nonzero floor so the linked switch cannot silently mute both ends.
    int percent=MAX(5,MIN(100,mirror.sound.percent+(up?5:-5)));
    if(percent!=mirror.sound.percent){
        if(!mirrorAudioSetVolume(percent)){
            mirrorNotice(@"speaker.badge.exclamationmark",MirrorText(@"Can’t change playback volume"));
            return;
        }
        mirror.sound.percent=percent;
        if(mirror.sound.levelKey) [NSUserDefaults.standardUserDefaults setInteger:percent forKey:mirror.sound.levelKey];
    }
    mirrorVolumeNotice(percent);
}

static bool mayToggleDeviceSound(void){
    return !mirror.route.inputPaused && mirror.sound.linkKey && mirror.sound.linked && mirror.ready && !mirror.closing && !mirror.sound.busy &&
        !atomic_load(&mirror.failure) && !mirror.window.attachedSheet && !deviceNeedsAttention() &&
        mirror.device.lastUnlocked>0 && nowSec()-mirror.device.lastUnlocked<3;
}

static int32_t deviceAudioAllowed(double deadline){
    return !atomic_load(&mirror.failure) && deadline==atomic_load(&mirror.sound.deadline) && nowSec()<deadline;
}

static bool setMacPlayback(bool on){
    if((!mirror.sound.muted)==on) return true;
    if((on && !mirrorAudioAvailable()) || !mirrorAudioSetVolume(on?mirror.sound.percent:0)) return false;
    mirror.sound.muted=!on;
    return true;
}

static bool changeMacPlayback(bool on){
    if(!setMacPlayback(on)){
        mirrorNotice(@"speaker.badge.exclamationmark",MirrorText(@"Mirror audio unavailable"));
        return false;
    }
    [NSUserDefaults.standardUserDefaults setBool:mirror.sound.muted forKey:mirror.sound.muteKey];
    return true;
}

static void showPlaybackState(bool on){
    mirrorNotice(on?@"speaker.wave.2.fill":@"speaker.slash.fill",on?MirrorText(@"Mac audio on"):MirrorText(@"Mac audio off"));
}

// Automatic handoff and toolbar clicks use the exact same HID sequence.
static void sendLinkedSoundRequest(bool mute,bool automatic){
    mirror.sound.handoff.pending=false;
    mirror.sound.busy=true;
    double deadline=nowSec()+SendDeadlineSeconds;
    atomic_store(&mirror.sound.deadline,deadline);
    refreshSoundControls();
    dispatch_group_async(mirror.input.group,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        int result=sendBounded(&mirror.input.buttons,^{
            if(automatic){
                AudioSnapshot snapshot=mirrorAudioSnapshot();
                if(!deviceAudioAllowed(deadline) || snapshot.failed || nowSec()-snapshot.lastPlayedSignal>.25 ||
                   (mute && !mirrorSystemAudible())) return -4;
            }
            return (int)MirrorSetDeviceMediaMute(mirror.input.handle,mute,deadline,deviceAudioAllowed);
        });
        atomic_store(&mirror.sound.deadline,0);
        dispatch_async(dispatch_get_main_queue(),^{
            mirror.sound.busy=false;
            NSLog(@"Mirror audio %@ request mute=%d result=%d automatic=%d",mirror.device.family,mute,result,automatic);
            if(mirror.closing) return;
            // Keep Mac output audible until the restore sequence completes.
            bool macOK=true;
            if(!result && !mute && !automatic) macOK=changeMacPlayback(false);
            refreshSoundControls();
            if(!macOK) return;
            if(result) mirrorNotice(@"exclamationmark.triangle",[NSString stringWithFormat:MirrorText(@"Check the volume on your %@\nNo response. The button was not pressed again."),mirror.device.family]);
            else if(!automatic) showPlaybackState(mute);
        });
    });
}

// Sample on the main thread every 200 ms while waiting. The output callback
// counts 10 ms packets with a signal, even if the Mac itself is muted.
static void checkConnectionSound(void){
    if(!mirror.sound.handoff.pending) return;
    AudioSnapshot snapshot=mirrorAudioSnapshot();
    uint64_t signal=snapshot.signalPlayed;
    uint64_t delta=signal-mirror.sound.handoff.previousSignal;
    mirror.sound.handoff.previousSignal=signal;
    if(!mirror.sound.linked || mirror.closing || atomic_load(&mirror.failure) || snapshot.failed){
        mirror.sound.handoff.pending=false;
        return;
    }
    if(delta<10 || nowSec()-snapshot.lastPlayedSignal>.15 ||
       !canChangeSound() || !mayToggleDeviceSound()){
        mirror.sound.handoff.activeWindows=0;
        return;
    }
    if(++mirror.sound.handoff.activeWindows<2) return;
    mirror.sound.handoff.activeWindows=0;
    // With Mac playback off, normalize the device with the up/down pair
    // alone. In the other direction only mute once the Mac can play.
    if(mirror.sound.muted || mirrorOutputReady()) sendLinkedSoundRequest(!mirror.sound.muted,true);
}

static void toggleMacPlayback(void){
    if(!canChangeSound()) return;
    bool mute=mirror.sound.muted; // Turning Mac playback on means muting the device.
    if(!mirror.sound.linked){
        if(!changeMacPlayback(mute)) return;
        refreshSoundControls();
        showPlaybackState(!mirror.sound.muted);
        return;
    }
    if(!mayToggleDeviceSound()){
        if(!mirror.sound.busy) mirrorNotice(@"lock.open",[NSString stringWithFormat:MirrorText(@"Wake and unlock your %@ first"),mirror.device.family]);
        return;
    }
    if(mute){
        if(!mirrorSystemAudible()){
            mirrorNotice(@"speaker.badge.exclamationmark",MirrorText(@"Turn up the volume on your Mac"));
            return;
        }
        if(!changeMacPlayback(true)) return;
    }
    sendLinkedSoundRequest(mute,false);
}
