#pragma once
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#include <stdatomic.h>
#include "../MirrorBridge.h"
#import "../Connection/Handoff.h"
#import "../Input/InputSender.h"
#import "../Input/MacroController.h"
#import "../Media/FrameBuffer.h"
#import "../Media/DeviceSound.h"
#import "../Media/MediaSource.h"
#import "../AirPlay/DirectSession.h"
#import "../UI/DisplayState.h"
#import "Timing.h"
#import <QuartzCore/CADisplayLink.h>
@class IMDirectPanel;

typedef struct {
    NSString *identifier,*name,*family;
    MirrorDeviceCapabilities capabilities;
    MirrorDeviceCommand *commands;
    dispatch_queue_t queue;
    dispatch_group_t group;
    BOOL screenOff,passcodeRequired,metadataBusy;
    double lastUnlocked;
} MirrorDeviceState;

// Each process hosts one session. Stable storage keeps late framework
// callbacks valid through teardown. A new session always starts via exec.
typedef struct {
    MirrorDeviceState device;
    MirrorRouteState route;
    MirrorMediaSource source;
    MirrorDirectSession airplay;
    MirrorInputState input;
    MirrorSoundState sound;
    MirrorFrameBuffer frames;
    MirrorDisplayState display;
    MirrorTimingState trace;
    NSWindow *window;
    IMDirectPanel *directPanel;
    __weak NSWindow *reconnectingWindow;
    id windowDelegate;
    void (^chooseDevice)(NSWindow *, BOOL);
    BOOL ready,closing;
    _Atomic int failure;
    dispatch_source_t watchdog;
    _Atomic bool watchdogExpired;
} MirrorSessionState;

static inline void mirrorSetFamily(MirrorDeviceState *device, NSString *family){
    device->family=[family copy];
    device->capabilities=mirrorCapabilities(family);
}
