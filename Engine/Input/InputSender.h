#pragma once
#import "InputQueue.h"
#import "WheelMotion.h"
#import "BoundedSender.h"
#import "InputProtocol.h"
#import "../Device/DeviceCommand.h"
#import "../Session/Timing.h"
@class IMMacroController;

// The serial sender borrows these services until its last job completes.
// The owner binds them before starting work; workers never inspect a window,
// picker, media route, or session singleton.
typedef struct {
    MirrorDeviceCommand *commands;
    dispatch_queue_t commandQueue;
    dispatch_group_t commandGroup;
    const _Atomic bool *tracing;
    const _Atomic int *failure;
    double (*time)(void);
    void (*reportError)(NSString *);
    void (*notice)(NSString *,NSString *);
} MirrorInputServices;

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
    MirrorInputServices services;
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
    Timing queued,send,barrier; // Sender histograms under lock
    GestureState sending; // Serial worker only.
} MirrorInputState;

#define SendDeadlineSeconds 2.0
void mirrorStartInput(MirrorInputState *input,MirrorInputServices services);
bool mirrorInputStopping(MirrorInputState *input);
bool mirrorDrainInput(MirrorInputState *input,uint64_t deadline);
bool mirrorCloseInput(MirrorInputState *input,uint64_t deadline);
void mirrorInputExtendDeadline(MirrorInputState *input,uint64_t durationNS);
BOOL mirrorEnqueueInput(MirrorInputState *input,Event event,NSData *text);
int mirrorSendBounded(MirrorInputState *input,ipb_bounded_sender *sender,int (^call)(void));
void mirrorInputCollectTiming(MirrorInputState *input,MirrorTimingSamples *samples);
BOOL mirrorInputBusy(MirrorInputState *input);
BOOL mirrorInputWithdrawMacro(MirrorInputState *input);
double mirrorInputNow(const MirrorInputState *input);
