// Real routing/dispatch code, with no device services or audio hardware.
#import <AppKit/AppKit.h>
#import "../Engine/Media/AudioPlayer.h"
#include <stdatomic.h>
#include <assert.h>
#define SendDeadlineSeconds 2.0
#include "../Engine/Input/BoundedSender.h"

#include "../Engine/Session/MirrorSessionState.h"
static MirrorSessionState mirror;
static void mirrorNotice(NSString *symbol,NSString *message){}
static void mirrorVolumeNotice(int percent){}
static atomic_int taps;
static atomic_bool ipadMuted;
static double stamp=10;
static double nowSec(void){return stamp;}
static bool locked,canPlay=true,systemOn=true;
static int appliedPercent;
static AudioSnapshot fakeAudio;
AudioSnapshot mirrorAudioSnapshot(void){return fakeAudio;}
bool mirrorAudioAvailable(void){return !fakeAudio.failed;}
bool mirrorAudioSetVolume(int percent){
    if(!canPlay) return false;
    appliedPercent=percent;
    return true;
}
bool mirrorSystemAudible(void){return systemOn;}
bool mirrorOutputReady(void){return canPlay && systemOn;}
static bool deviceNeedsAttention(void){return locked;}
static int keyResult;
int32_t MirrorSetDeviceMediaMute(const void *pad,int32_t muted,double deadline,int32_t (*allowed)(double)){
    assert(pad==mirror.input.handle && allowed(deadline) && !allowed(deadline+1));
    atomic_fetch_add(&taps,1);
    if(!keyResult) atomic_store(&ipadMuted,muted);
    return keyResult;
}
static int sendBounded(ipb_bounded_sender *sender,int (^call)(void)){
    return ipb_bounded_call(sender,ipb_bounded_now_ns()+2*NSEC_PER_SEC,call,NULL);
}
#include "../Engine/Media/DeviceSound.inc"
static void refreshSoundControls(void){assert(NSThread.isMainThread);}
static void drain(void){
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:3];
    while(mirror.sound.busy || dispatch_group_wait(mirror.input.group,DISPATCH_TIME_NOW)){
        assert(deadline.timeIntervalSinceNow>0);
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    }
    assert(!mirror.sound.busy);
}
static void playWindows(unsigned windows,unsigned audible){
    for(unsigned i=0;i<windows;i++){
        stamp+=.2;
        mirror.device.lastUnlocked=locked?0:stamp;
        if(audible){
            fakeAudio.lastPlayedSignal=stamp;
            fakeAudio.signalPlayed+=audible;
        }
        checkConnectionSound();
        drain();
    }
}
int main(void){@autoreleasepool{
    mirrorSetFamily(&mirror.device,@"iPad"); mirror.device.identifier=@"test-a"; mirror.ready=YES; mirror.input.handle=&mirror.input.buttons;
    mirror.input.group=dispatch_group_create();
    ipb_bounded_sender_init(&mirror.input.buttons);
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setBool:NO forKey:@"MutePadAudio"];
    [prefs removeObjectForKey:@"MirrorMacMuted.TEST-A"];
    [prefs removeObjectForKey:@"MirrorMacMuted.TEST-B"];
    [prefs setBool:YES forKey:@"MacOnlyAudio.TEST-A"];
    [prefs removeObjectForKey:@"MirrorVolumePair.TEST-A"];
    [prefs removeObjectForKey:@"MirrorPlaybackPercent.TEST-A"];
    // Regression: 3.6.0 recorded a key even though both speakers were playing.
    [prefs setInteger:3 forKey:@"MirrorAudioRoute.TEST-A"];
    mirror.device.lastUnlocked=stamp;
    loadSoundPreferences();
    assert(!mirror.sound.muted && !atomic_load(&ipadMuted));
    toggleMacPlayback(); drain();
    assert(mirror.sound.muted && !atomic_load(&ipadMuted) && !taps);
    assert(![prefs objectForKey:@"MirrorAudioRoute.TEST-A"]);
    // Reopening cannot toggle the iPad. Audio preference is per iPad.
    loadSoundPreferences();
    assert(mirror.sound.muted && !taps);
    mirror.device.identifier=@"test-b";
    loadSoundPreferences();
    assert(!mirror.sound.muted && !taps);
    mirror.device.identifier=@"test-a";
    loadSoundPreferences();
    assert(mirror.sound.muted && !taps);
    [prefs setBool:YES forKey:@"MirrorVolumePair.TEST-A"];
    loadSoundPreferences();
    assert(mirror.sound.muted && mirror.sound.linked && taps==0);
    // Exercise every local/remote combination, including an external volume change.
    for(int mac=0;mac<2;mac++) for(int pad=0;pad<2;pad++){
        mirror.sound.muted=mac;
        atomic_store(&ipadMuted,pad);
        int n=atomic_load(&taps);
        toggleMacPlayback(); toggleMacPlayback();
        assert(!mirror.sound.muted && mirror.sound.busy);
        drain();
        assert(mirror.sound.muted==!mac && ipadMuted==mac && taps==n+1);
        loadSoundPreferences(); drain();
        assert(mirror.sound.muted==!mac && ipadMuted==mac && taps==n+1);
    }
    assert(!mirror.sound.muted && taps==4);
    assert(!recentMirrorSound() && mirror.sound.percent==100);
    fakeAudio.lastDecodedSignal=stamp;
    assert(recentMirrorSound());
    fakeAudio.lastPlayedSignal=stamp+.1;
    stamp+=2;
    assert(recentMirrorSound());
    stamp+=.2;
    assert(!recentMirrorSound());
    mirror.device.lastUnlocked=stamp;
    for(int i=0;i<25;i++) adjustMirrorVolume(false);
    assert(mirror.sound.percent==5 && appliedPercent==5 && !mirror.sound.muted && ipadMuted && taps==4);
    canPlay=false;
    adjustMirrorVolume(true);
    assert(mirror.sound.percent==5 && appliedPercent==5 && taps==4);
    canPlay=true;
    adjustMirrorVolume(true);
    assert(mirror.sound.percent==10 && appliedPercent==10);
    mirror.device.identifier=@"test-b"; loadSoundPreferences();
    assert(mirror.sound.percent==100);
    mirror.device.identifier=@"test-a"; loadSoundPreferences();
    assert(mirror.sound.percent==10);
    for(int i=0;i<25;i++) adjustMirrorVolume(true);
    assert(mirror.sound.percent==100 && appliedPercent==100 && !mirror.sound.muted && ipadMuted && taps==4);
    keyResult=-62;
    toggleMacPlayback(); drain(); loadSoundPreferences(); drain();
    assert(!mirror.sound.muted && taps==5);
    keyResult=0;
    toggleMacPlayback(); drain();
    assert(mirror.sound.muted && !ipadMuted && taps==6);
    locked=true; toggleMacPlayback(); locked=false;
    systemOn=false; toggleMacPlayback(); systemOn=true;
    canPlay=false; toggleMacPlayback(); canPlay=true;
    assert(mirror.sound.muted && !mirror.sound.busy && taps==6);
    mirror.closing=YES; toggleMacPlayback(); drain(); mirror.closing=NO;
    assert(mirror.sound.muted && taps==6);
    // An iPhone inherits the old local-only setting once, never another
    // device's link or volume. Connecting does not press any hardware keys.
    mirrorSetFamily(&mirror.device,@"iPhone"); mirror.device.identifier=@"test-phone";
    [prefs removeObjectForKey:@"MirrorMacMuted.TEST-PHONE"];
    [prefs removeObjectForKey:@"MirrorVolumePair.TEST-PHONE"];
    [prefs removeObjectForKey:@"MirrorPlaybackPercent.TEST-PHONE"];
    [prefs setBool:YES forKey:@"MutePadAudio"];
    loadSoundPreferences(); drain();
    assert(!mayToggleDeviceSound() && !mirror.sound.linked && mirror.sound.muted && taps==6);
    assert([mirror.sound.linkKey isEqual:@"MirrorVolumePair.TEST-PHONE"]);
    toggleMacPlayback(); drain();
    assert(!mirror.sound.muted && taps==6 && [prefs boolForKey:@"MutePadAudio"]);
    [prefs setBool:YES forKey:mirror.sound.linkKey];
    loadSoundPreferences(); drain();
    assert(mayToggleDeviceSound() && !mirror.sound.muted && taps==6);
    toggleMacPlayback(); drain();
    assert(mirror.sound.muted && !ipadMuted && taps==7);
    locked=true; toggleMacPlayback(); locked=false;
    assert(mirror.sound.muted && taps==7);
    toggleMacPlayback(); drain();
    assert(!mirror.sound.muted && ipadMuted && taps==8);
    adjustMirrorVolume(false);
    assert(mirror.sound.percent==95 && appliedPercent==95 && ipadMuted && taps==8);
    mirrorSetFamily(&mirror.device,@"iPad"); mirror.device.identifier=@"test-a"; loadSoundPreferences();
    assert(mirror.sound.muted && mirror.sound.linked && mirror.sound.percent==100 && taps==8);
    mirrorSetFamily(&mirror.device,@"iPhone"); mirror.device.identifier=@"test-phone"; loadSoundPreferences();
    assert(!mirror.sound.muted && mirror.sound.linked && mirror.sound.percent==95 && taps==8);
    // Automatic mute waits through silence, a click, lock, and unavailable
    // Mac output. It does not toggle again on pause, replay or unlock.
    assert(mirror.sound.handoff.pending);
    playWindows(5,0); playWindows(1,15); playWindows(3,0);
    locked=true; playWindows(5,20); locked=false;
    systemOn=false; playWindows(6,20); systemOn=true;
    canPlay=false; playWindows(4,20); canPlay=true;
    assert(taps==8 && mirror.sound.handoff.pending);
    atomic_store(&ipadMuted,false);
    playWindows(2,20);
    assert(!mirror.sound.muted && ipadMuted && taps==9 && !mirror.sound.handoff.pending);
    playWindows(5,0); playWindows(5,20);
    locked=true; playWindows(4,20); locked=false;
    playWindows(5,20);
    assert(taps==9);
    // Manual input wins, including while waiting for the second window.
    loadSoundPreferences(); playWindows(1,20);
    toggleMacPlayback(); drain(); playWindows(5,20);
    assert(mirror.sound.muted && !ipadMuted && !mirror.sound.handoff.pending && taps==10);
    toggleMacPlayback(); drain(); playWindows(5,20);
    assert(!mirror.sound.muted && ipadMuted && taps==11);
    loadSoundPreferences(); keyResult=-62; playWindows(10,20);
    assert(!mirror.sound.muted && taps==12 && !mirror.sound.handoff.pending);
    keyResult=0;
    mirrorSetFamily(&mirror.device,@"iPad"); mirror.device.identifier=@"test-b"; loadSoundPreferences();
    playWindows(6,20);
    assert(!mirror.sound.linked && !mirror.sound.handoff.pending && taps==12);
    [prefs setBool:NO forKey:@"MirrorMacMuted.TEST-A"];
    mirror.device.identifier=@"test-a"; loadSoundPreferences(); playWindows(10,20);
    assert(!mirror.sound.muted && ipadMuted && taps==13);
    loadSoundPreferences(); mirror.closing=YES; playWindows(3,20); mirror.closing=NO;
    assert(!mirror.sound.handoff.pending && taps==13);
    // Mac-off connections still initialize the device. Its media output
    // should work even if the Mac's own speakers are muted.
    for(NSString *family in @[@"iPhone",@"iPad"]){
        mirrorSetFamily(&mirror.device,family);
        mirror.device.identifier=[family isEqual:@"iPhone"]?@"test-phone":@"test-a";
        loadSoundPreferences();
        assert(mirror.sound.linked && !mirror.sound.muted);
        int n=atomic_load(&taps);
        toggleMacPlayback(); drain();
        assert(mirror.sound.muted && !ipadMuted && taps==n+1 && !mirror.sound.handoff.pending);
        systemOn=false;
        for(int initial=0;initial<2;initial++){
            atomic_store(&ipadMuted,initial);
            loadSoundPreferences();
            assert(mirror.sound.muted && mirror.sound.handoff.pending);
            playWindows(4,0);
            assert(taps==n+1+initial && ipadMuted==initial);
            playWindows(6,20);
            assert(mirror.sound.muted && !ipadMuted && !mirror.sound.handoff.pending && taps==n+2+initial);
            assert([prefs boolForKey:mirror.sound.muteKey]);
        }
        systemOn=true;
    }
    [prefs removeObjectForKey:@"MirrorMacMuted.TEST-PHONE"];
    [prefs removeObjectForKey:@"MirrorVolumePair.TEST-PHONE"];
    [prefs removeObjectForKey:@"MirrorPlaybackPercent.TEST-PHONE"];
    [prefs removeObjectForKey:@"MirrorVolumePair.TEST-A"];
    [prefs removeObjectForKey:@"MirrorPlaybackPercent.TEST-A"];
    [prefs removeObjectForKey:@"MirrorMacMuted.TEST-A"];
    [prefs removeObjectForKey:@"MirrorMacMuted.TEST-B"];
    [prefs removeObjectForKey:@"MutePadAudio"];
    puts("iPhone 和 iPad 外放联动、独立音量、重复点击、重连和超时测试通过（模拟按键）");
    puts("连接后等待持续音频、锁屏、Mac 静音、手动优先、只触发一次和失败不重试通过");
}}
