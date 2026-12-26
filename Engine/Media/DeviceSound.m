#import "DeviceSound.h"
#import "AudioPlayer.h"

void mirrorSoundLoad(MirrorSoundState *sound,NSString *device,MirrorDeviceCapabilities capabilities,bool direct){
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    sound->muteKey=@"MutePadAudio";
    sound->linkKey=nil; sound->linked=false;
    sound->levelKey=nil; sound->percent=100;
    if(capabilities.linkedSound && device.length){
        NSString *identifier=device.uppercaseString;
        sound->linkKey=[@"MirrorVolumePair." stringByAppendingString:identifier];
        sound->linked=[prefs boolForKey:sound->linkKey];
        sound->levelKey=[@"MirrorPlaybackPercent." stringByAppendingString:identifier];
        NSInteger savedPercent=[prefs integerForKey:sound->levelKey];
        if(sound->linked && savedPercent>=5 && savedPercent<=100) sound->percent=(int)savedPercent;
        sound->muteKey=[@"MirrorMacMuted." stringByAppendingString:identifier];
        if(![prefs objectForKey:sound->muteKey]){
            // iPhones previously shared MutePadAudio. Only the iPad had a
            // legacy route preference in 3.6.0.
            BOOL muted=[prefs boolForKey:@"MutePadAudio"];
            if(capabilities.migrateLegacySound){
                NSString *oldLink=[@"MacOnlyAudio." stringByAppendingString:identifier];
                NSString *oldRoute=[@"MirrorAudioRoute." stringByAppendingString:identifier];
                NSInteger saved=[prefs boolForKey:oldLink] ? [prefs integerForKey:oldRoute] : 0;
                if(saved>=1 && saved<=4) muted=saved==1;
                [prefs removeObjectForKey:oldLink];
                [prefs removeObjectForKey:oldRoute];
            }
            [prefs setBool:muted forKey:sound->muteKey];
        }
    }
    sound->muted=[prefs boolForKey:sound->muteKey];
    if(direct){
        sound->linked=false;
        sound->linkKey=nil;
    }
    sound->handoff.pending=sound->linked;
    sound->handoff.activeWindows=0;
    sound->handoff.previousSignal=mirrorAudioSnapshot().signalPlayed;
}

bool mirrorSoundToggleLink(MirrorSoundState *sound){
    if(!sound->linkKey || sound->busy) return false;
    sound->handoff.pending=false;
    sound->linked=!sound->linked;
    [NSUserDefaults.standardUserDefaults setBool:sound->linked forKey:sound->linkKey];
    return true;
}

int mirrorSoundVolume(const MirrorSoundState *sound){
    return sound->muted?0:sound->percent;
}

bool mirrorSoundCanChange(const MirrorSoundState *sound,MirrorSoundAccess access){
    return access.ready && !access.closing && !access.failed && mirrorAudioAvailable() && !sound->busy;
}

bool mirrorSoundCanSend(const MirrorSoundState *sound,MirrorSoundAccess access){
    return sound->linkKey && sound->linked && !sound->busy && access.ready && !access.closing && !access.failed &&
        !access.deviceBlocked && access.lastUnlocked>0 && access.now-access.lastUnlocked<3;
}

// A player can treat even an ordinary keyboard arrow as a volume button.
// Guard from the first decoded signal, including prefill and short speech gaps.
bool mirrorSoundRecent(double now){
    AudioSnapshot snapshot=mirrorAudioSnapshot();
    double last=MAX(snapshot.lastDecodedSignal,snapshot.lastPlayedSignal);
    return last>0 && now-last<2;
}

MirrorSoundAction mirrorSoundAdjust(MirrorSoundState *sound,MirrorSoundAccess access,bool up){
    if(!mirrorSoundCanChange(sound,access) || sound->muted || (!sound->linked && !access.direct)) return MirrorSoundIdle;
    // Keep a nonzero floor so the linked switch cannot silently mute both ends.
    int percent=MAX(5,MIN(100,sound->percent+(up?5:-5)));
    if(percent!=sound->percent){
        if(!mirrorAudioSetVolume(percent)) return MirrorSoundVolumeFailed;
        sound->percent=percent;
        if(sound->levelKey) [NSUserDefaults.standardUserDefaults setInteger:percent forKey:sound->levelKey];
    }
    return MirrorSoundShowVolume;
}

bool mirrorSoundSetPlayback(MirrorSoundState *sound,bool on){
    if((!sound->muted)==on) return true;
    if((on && !mirrorAudioAvailable()) || !mirrorAudioSetVolume(on?sound->percent:0)) return false;
    sound->muted=!on;
    return true;
}

static bool changePlayback(MirrorSoundState *sound,bool on){
    if(!mirrorSoundSetPlayback(sound,on)) return false;
    [NSUserDefaults.standardUserDefaults setBool:sound->muted forKey:sound->muteKey];
    return true;
}

void mirrorSoundBeginRequest(MirrorSoundState *sound,double deadline){
    sound->handoff.pending=false;
    sound->busy=true;
    atomic_store(&sound->deadline,deadline);
}

MirrorSoundAction mirrorSoundToggle(MirrorSoundState *sound,MirrorSoundAccess access){
    if(!mirrorSoundCanChange(sound,access)) return MirrorSoundIdle;
    bool mute=sound->muted; // Turning Mac playback on means muting the device.
    if(!sound->linked) return changePlayback(sound,mute)?MirrorSoundLocalChanged:MirrorSoundLocalFailed;
    if(!mirrorSoundCanSend(sound,access)) return MirrorSoundUnlock;
    if(mute){
        if(!mirrorSystemAudible()) return MirrorSoundQuietMac;
        if(!changePlayback(sound,true)) return MirrorSoundLocalFailed;
    }
    return mute?MirrorSoundMuteDevice:MirrorSoundRestoreDevice;
}

// Sample on the main thread every 200 ms while waiting. The output callback
// counts 10 ms packets with a signal, even if the Mac itself is muted.
MirrorSoundAction mirrorSoundCheckHandoff(MirrorSoundState *sound,MirrorSoundAccess access){
    if(!sound->handoff.pending) return MirrorSoundIdle;
    AudioSnapshot snapshot=mirrorAudioSnapshot();
    uint64_t delta=snapshot.signalPlayed-sound->handoff.previousSignal;
    sound->handoff.previousSignal=snapshot.signalPlayed;
    if(!sound->linked || access.closing || access.failed || snapshot.failed){
        sound->handoff.pending=false;
        return MirrorSoundIdle;
    }
    if(delta<10 || access.now-snapshot.lastPlayedSignal>.15 ||
       !mirrorSoundCanChange(sound,access) || !mirrorSoundCanSend(sound,access)){
        sound->handoff.activeWindows=0;
        return MirrorSoundIdle;
    }
    if(++sound->handoff.activeWindows<2) return MirrorSoundIdle;
    sound->handoff.activeWindows=0;
    // With Mac playback off, normalize the device with the up/down pair
    // alone. In the other direction only mute once the Mac can play.
    if(!sound->muted && !mirrorOutputReady()) return MirrorSoundIdle;
    return sound->muted?MirrorSoundRestoreDevice:MirrorSoundMuteDevice;
}

MirrorSoundAction mirrorSoundComplete(MirrorSoundState *sound,bool mute,bool automatic,int result,bool closing){
    sound->busy=false;
    if(closing) return MirrorSoundIdle;
    if(result) return MirrorSoundNoResponse;
    if(automatic) return MirrorSoundIdle;
    // Keep Mac output audible until the restore sequence completes.
    if(!mute && !changePlayback(sound,false)) return MirrorSoundLocalFailed;
    return MirrorSoundLocalChanged;
}

bool mirrorSoundRequestAllowed(const MirrorSoundState *sound,double now,double deadline){
    return deadline==atomic_load(&sound->deadline) && now<deadline;
}

bool mirrorSoundAutomaticReady(bool mute,double now){
    AudioSnapshot snapshot=mirrorAudioSnapshot();
    return !snapshot.failed && now-snapshot.lastPlayedSignal<=.25 && (!mute || mirrorSystemAudible());
}

void mirrorSoundCancelRequest(MirrorSoundState *sound){
    atomic_store(&sound->deadline,0);
}

void mirrorSoundStop(MirrorSoundState *sound){
    mirrorSoundCancelRequest(sound);
    sound->handoff.pending=false;
    sound->handoff.activeWindows=0;
}
