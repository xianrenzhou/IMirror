#pragma once
#import <Foundation/Foundation.h>
#include <stdatomic.h>

typedef struct {
    bool busy,linked,muted;
    int percent;
    NSString *linkKey,*levelKey,*muteKey;
    _Atomic double deadline;
    struct {
        bool pending;
        unsigned activeWindows;
        uint64_t previousSignal;
    } handoff;
} MirrorSoundState;

#import "../Device/DeviceCapabilities.h"

// A main-thread snapshot. The sound policy never inspects a window, an HID
// queue or the session singleton. Workers only read the atomic deadline.
typedef struct {
    double now,lastUnlocked;
    bool ready,closing,failed,direct,deviceBlocked;
} MirrorSoundAccess;

typedef enum {
    MirrorSoundIdle, MirrorSoundShowVolume, MirrorSoundVolumeFailed,
    MirrorSoundLocalChanged, MirrorSoundLocalFailed, MirrorSoundUnlock,
    MirrorSoundQuietMac, MirrorSoundMuteDevice, MirrorSoundRestoreDevice,
    MirrorSoundNoResponse
} MirrorSoundAction;

void mirrorSoundLoad(MirrorSoundState *sound,NSString *identifier,MirrorDeviceCapabilities capabilities,bool direct);
int mirrorSoundVolume(const MirrorSoundState *sound);
bool mirrorSoundRecent(double now);
bool mirrorSoundCanChange(const MirrorSoundState *sound,MirrorSoundAccess access);
bool mirrorSoundCanSend(const MirrorSoundState *sound,MirrorSoundAccess access);
bool mirrorSoundToggleLink(MirrorSoundState *sound);
bool mirrorSoundSetPlayback(MirrorSoundState *sound,bool on);
MirrorSoundAction mirrorSoundAdjust(MirrorSoundState *sound,MirrorSoundAccess access,bool up);
MirrorSoundAction mirrorSoundToggle(MirrorSoundState *sound,MirrorSoundAccess access);
MirrorSoundAction mirrorSoundCheckHandoff(MirrorSoundState *sound,MirrorSoundAccess access);
MirrorSoundAction mirrorSoundComplete(MirrorSoundState *sound,bool mute,bool automatic,int result,bool closing);
void mirrorSoundBeginRequest(MirrorSoundState *sound,double deadline);
void mirrorSoundStop(MirrorSoundState *sound);

// Safe on the input queue and the main thread. Automatic sends recheck
// signal freshness after waiting behind earlier HID requests.
bool mirrorSoundRequestAllowed(const MirrorSoundState *sound,double now,double deadline);
bool mirrorSoundAutomaticReady(bool mute,double now);
void mirrorSoundCancelRequest(MirrorSoundState *sound);
