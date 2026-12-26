#pragma once
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#include <stdatomic.h>
#include "../MirrorBridge.h"
#include "../Connection/ControlHealth.h"
#include "../UI/DisplayGeometry.h"
#include "../Input/InputQueue.h"
#import "../Input/MacroController.h"
#include "../Input/WheelMotion.h"
#include "../Input/BoundedSender.h"
#include "../Media/FrameCrop.h"

typedef struct {
    NSString *identifier,*name,*family;
    MirrorDeviceCapabilities capabilities;
    MirrorDeviceCommand *commands;
    dispatch_queue_t queue;
    dispatch_group_t group;
    BOOL screenOff,passcodeRequired,metadataBusy;
    double lastUnlocked;
} MirrorDeviceState;

typedef struct {
    BOOL pressed,wheelDragging;
    NSTimer *timer;
    CGPoint origin,target,position;
    double deadline,x,y;
    uint64_t generation;
    int edgeQuarter;
    InputMode mode;
} MirrorPointerState;

typedef struct {
    uint64_t gesture,generation;
    BOOL active,precise,momentum,momentumAllowed;
    NSTimer *timer;
    WheelMotion motion;
} MirrorScrollState;

typedef struct {
    BOOL pressed;
    uint64_t generation,gesture;
    InputMode mode;
    double pointerX,pointerY;
} GestureState;

typedef struct {
    const void *handle; // Swift keeps the device services alive until shutdown.
    uint32_t displayID;
    pthread_mutex_t lock;
    InputQueue events;
    IMMacroController *macros;
    BOOL stopping,sendersInitialized,shortcutPending;
    dispatch_queue_t queue;
    dispatch_group_t group;
    ipb_bounded_sender reports,buttons;
    _Atomic unsigned long long abandoned;
    _Atomic uint64_t generation,keyboardEpoch;
    IPBKeyboardState held;
    BOOL keyboardTouched;
    uint64_t gesture;
    MirrorPointerState pointer;
    MirrorScrollState scroll;
    GestureState sending; // Serial worker only.
} MirrorInputState;

// Only the latest pending frame and screenshot are retained. Protect both
// and the copy of display metadata read by the receiver with this lock.
typedef struct {
    pthread_mutex_t lock;
    dispatch_source_t pulse;
    BOOL collecting;
    uint64_t received,rejected,replaced,displayed,longGaps;
    double lastArrival;
    CMTime newestPTS;
    CMSampleBufferRef latest;
    CVPixelBufferRef screenshot;
    FrameCrop crop;
} MirrorFrameBuffer;

typedef struct {
    CGSize videoSize,frameSize;
    CGRect contentRect;
    CALayer *contentClip,*nativeClip;
    AVSampleBufferDisplayLayer *layer;
    IPBDisplayInfo info;
    int quarter;
    BOOL updating,rotationLocked;
    MirrorControlHealth control;
    int pendingRotation;
    double rotationCheck;
    _Atomic bool saving;
    dispatch_group_t saves;
} MirrorDisplayState;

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

typedef struct {
    MirrorTransport transport;
    BOOL compatible,pending,reconnect,inputPaused;
    double observeUntil;
    int32_t mbps,requestedMbps;
} MirrorRouteState;

typedef struct { unsigned bins[201],count,peak; } Timing;
typedef struct {
    Timing decoded,pts,wait,shown,render,tick,queued,send,barrier;
    unsigned busy;
} MirrorTimingSamples;
typedef struct {
    MirrorTimingSamples samples;
    _Atomic bool enabled;
    double start,last,tick,shown;
    uint64_t frames,submitted,replaced,rejected;
} MirrorTimingState;

// Each process hosts one session. Stable storage keeps late framework
// callbacks valid through teardown. A new session always starts via exec.
typedef struct {
    MirrorDeviceState device;
    MirrorRouteState route;
    MirrorInputState input;
    MirrorSoundState sound;
    MirrorFrameBuffer frames;
    MirrorDisplayState display;
    MirrorTimingState trace;
    NSWindow *window;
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
