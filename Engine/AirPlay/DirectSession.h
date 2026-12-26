#pragma once
#import "PlaybackDetection.h"
#import "DirectStream.h"

// Pure main-thread receiver state. No window, input queue or passcode value.
typedef struct {
    NSString *modeKey;
    IMPlaybackDetection playback;
    BOOL ready;
    double deadline,pinUntil,statsAt;
} MirrorDirectSession;
typedef NS_OPTIONS(unsigned,MirrorDirectAction) {
    MirrorDirectClearPIN=1<<0, MirrorDirectConnected=1<<1, MirrorDirectTimeout=1<<2,
    MirrorDirectShowHint=1<<3, MirrorDirectHideHint=1<<4, MirrorDirectSample=1<<5
};
void mirrorDirectBegin(MirrorDirectSession *session,double now);
void mirrorDirectSignal(MirrorDirectSession *session,IMDirectEvent event,double now);
MirrorDirectAction mirrorDirectAdvance(MirrorDirectSession *session,double now,BOOL received,
                                      CGSize native,CGSize frame,uint64_t displayed);
BOOL mirrorDirectAllowsKey(const MirrorDirectSession *session,double now,uint32_t usage,BOOL sequence);
BOOL mirrorDirectPreferred(const MirrorDirectSession *session);
void mirrorDirectSelect(const MirrorDirectSession *session,BOOL enabled);
void mirrorDirectRecordFailure(const MirrorDirectSession *session,IMDirectEvent reason);
NSInteger mirrorDirectTakeFailure(const MirrorDirectSession *session);
