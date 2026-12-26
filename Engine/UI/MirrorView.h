#pragma once
#import "MirrorWindow.h"
#import "FloatingBar.h"
#import "MeterView.h"
#import "NoticeView.h"
#import "Commands.h"
#import "DisplayState.h"
#import "../Input/InputSender.h"
#import "../Connection/Transport.h"
#import "../Device/DeviceCapabilities.h"

// The view consumes current values. No session singleton, transport sockets,
// audio player or mutable route is exposed to command validation.
typedef struct {
    MirrorTransport transport;
    BOOL ready,closing,failed,pending,paused,attention;
    BOOL direct,directReady,desktop,buffering;
    BOOL screenOff,passcodeRequired;
    int32_t negotiatedMbps;
} MirrorViewStatus;
typedef struct {
    BOOL linked,canLink,muted,busy,pending;
    int percent;
} MirrorSoundStatus;

@protocol MirrorViewHost <NSObject>
@property(nonatomic,readonly) MirrorInputState *input;
@property(nonatomic,readonly) const MirrorDisplayState *display;
@property(nonatomic,readonly) MirrorViewStatus status;
@property(nonatomic,readonly) MirrorSoundStatus sound;
@property(nonatomic,readonly) MirrorMeterSnapshot meter;
@property(nonatomic,readonly) MirrorDeviceCapabilities capabilities;
@property(nonatomic,readonly) NSString *name,*family,*rotationHint;
@property(nonatomic,readonly) int inputRotation;
@property(nonatomic,readonly) BOOL directInstalled,directPreferred,hasPairing;
@property(nonatomic,readonly) BOOL audioAvailable,canChangeSound,recentSound,outputReady;
@property(nonatomic,readonly) double lastDecoded,lastPlayedSignal;
- (void)chooseIn:(NSWindow *)parent separate:(BOOL)separate;
- (void)cancelSoundRequest;
- (void)togglePlayback;
- (void)adjustVolumeUp:(BOOL)up;
- (BOOL)toggleSoundLink;
- (void)selectDirect:(BOOL)enabled;
- (BOOL)forgetPairing;
- (void)selectRate:(int32_t)rate;
- (BOOL)toggleBuffering;
- (void)rotate:(int)delta;
- (void)saveScreenshot;
- (void)resizeActual:(BOOL)actual;
- (void)prepareMacros;
@end

@interface VideoSurface : NSView @end
@interface MirrorView : NSView <NSTextInputClient,NSUserInterfaceValidations,MirrorBarActions,MirrorWindowContent>
- (instancetype)initWithFrame:(NSRect)frame host:(id<MirrorViewHost>)host;
- (NSMenu *)moreMenu;
- (BOOL)startsWindowDrag:(NSEvent *)event;
- (void)toggleSoundLink:(NSMenuItem *)sender;
- (void)suggestSmooth;
- (void)showTransportChange;
- (void)forwardKey:(NSEvent *)event;
- (void)nextInputSource:(id)sender;
- (void)selectInputSource:(id)sender;
- (void)installControls;
- (void)updateSession;
- (BOOL)canChangeQuality;
- (void)changeQuality:(id)sender;
- (BOOL)canToggleBuffering;
- (void)toggleBuffering:(id)sender;
- (void)updateMeter;
- (void)addControlMenuTo:(NSMenu*)menu;
- (void)performAction:(MirrorCommand)action;
@property(nonatomic,readonly) MirrorNoticeView *notice;
@end
