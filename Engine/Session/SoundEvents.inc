#import "../Media/DeviceSound.h"
extern int32_t MirrorSetDeviceMediaMute(const void *,int32_t,double,int32_t (*)(double));
static void refreshSoundControls(void);
static void sendLinkedSoundRequest(bool mute,bool automatic);

static MirrorSoundAccess soundAccess(void){
    return (MirrorSoundAccess){
        .now=nowSec(),.lastUnlocked=mirror.device.lastUnlocked,
        .ready=mirror.ready,.closing=mirror.closing,.failed=atomic_load(&mirror.failure)!=0,
        .direct=!!mirror.source.direct,
        .deviceBlocked=mirror.route.inputPaused || mirror.window.attachedSheet || deviceNeedsAttention()
    };
}
static void loadSoundPreferences(void){
    mirrorSoundLoad(&mirror.sound,mirror.device.identifier,mirror.device.capabilities,!!mirror.source.direct);
}
static bool canChangeSound(void){ return mirrorSoundCanChange(&mirror.sound,soundAccess()); }
static bool recentMirrorSound(void){ return mirrorSoundRecent(nowSec()); }
static inline bool setMacPlayback(bool on){ return mirrorSoundSetPlayback(&mirror.sound,on); }

static void applySoundAction(MirrorSoundAction action,bool automatic){
    switch(action){
        case MirrorSoundIdle: break;
        case MirrorSoundShowVolume: mirrorVolumeNotice(mirror.sound.percent); break;
        case MirrorSoundVolumeFailed:
            mirrorNotice(@"speaker.badge.exclamationmark",MirrorText(@"Can’t change playback volume")); break;
        case MirrorSoundLocalChanged:
            mirrorNotice(mirror.sound.muted?@"speaker.slash.fill":@"speaker.wave.2.fill",
                         mirror.sound.muted?MirrorText(@"Mac audio off"):MirrorText(@"Mac audio on")); break;
        case MirrorSoundLocalFailed:
            mirrorNotice(@"speaker.badge.exclamationmark",MirrorText(@"Mirror audio unavailable")); break;
        case MirrorSoundUnlock:
            mirrorNotice(@"lock.open",[NSString stringWithFormat:MirrorText(@"Wake and unlock your %@ first"),mirror.device.family]); break;
        case MirrorSoundQuietMac:
            mirrorNotice(@"speaker.badge.exclamationmark",MirrorText(@"Turn up the volume on your Mac")); break;
        case MirrorSoundNoResponse:
            mirrorNotice(@"exclamationmark.triangle",[NSString stringWithFormat:MirrorText(@"Check the volume on your %@\nNo response. The button was not pressed again."),mirror.device.family]); break;
        case MirrorSoundMuteDevice: case MirrorSoundRestoreDevice:
            sendLinkedSoundRequest(action==MirrorSoundMuteDevice,automatic); break;
    }
}
static void adjustMirrorVolume(bool up){ applySoundAction(mirrorSoundAdjust(&mirror.sound,soundAccess(),up),false); }
static void checkConnectionSound(void){ applySoundAction(mirrorSoundCheckHandoff(&mirror.sound,soundAccess()),true); }
static void toggleMacPlayback(void){
    MirrorSoundAction action=mirrorSoundToggle(&mirror.sound,soundAccess());
    if(action==MirrorSoundLocalChanged) refreshSoundControls();
    applySoundAction(action,false);
}

static int32_t deviceAudioAllowed(double deadline){
    return !atomic_load(&mirror.failure) && mirrorSoundRequestAllowed(&mirror.sound,nowSec(),deadline);
}

// The adapter is the only place that crosses from sound policy to HID.
static void sendLinkedSoundRequest(bool mute,bool automatic){
    double deadline=nowSec()+SendDeadlineSeconds;
    mirrorSoundBeginRequest(&mirror.sound,deadline);
    refreshSoundControls();
    dispatch_group_async(mirror.input.group,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        int result=mirrorSendBounded(&mirror.input,&mirror.input.buttons,^{
            if(automatic && (!deviceAudioAllowed(deadline) || !mirrorSoundAutomaticReady(mute,nowSec()))) return -4;
            return (int)MirrorSetDeviceMediaMute(mirror.input.handle,mute,deadline,deviceAudioAllowed);
        });
        mirrorSoundCancelRequest(&mirror.sound);
        dispatch_async(dispatch_get_main_queue(),^{
            MirrorSoundAction action=mirrorSoundComplete(&mirror.sound,mute,automatic,result,mirror.closing);
            NSLog(@"Mirror audio %@ request mute=%d result=%d automatic=%d",mirror.device.family,mute,result,automatic);
            if(mirror.closing) return;
            refreshSoundControls();
            applySoundAction(action,automatic);
        });
    });
}
