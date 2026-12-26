#pragma once
#import "ActionMacro.h"
#import <CoreGraphics/CGGeometry.h>

// Synchronous main-thread boundary. The sender adds its generation and
// gesture IDs to accepted events so an interrupted drag ends the same contact.
@protocol IMMacroOutput <NSObject>
@property(nonatomic,readonly) BOOL macroOutputBusy;
- (BOOL)withdrawPendingMacro;
- (BOOL)enqueueMacroEvent:(Event *)event;
@end

typedef NS_ENUM(NSUInteger, IMMacroProgress) {
    IMMacroWaiting, IMMacroNextLoop, IMMacroComplete, IMMacroInterrupted
};

// One scheduler per session. Its only clock is the caller's monotonic time.
// Recording receives the same accepted, normalized events as the device.
@interface IMMacroExecution : NSObject
@property(nonatomic,readonly) IMActionMacro *recording;
@property(nonatomic,readonly) IMActionMacro *playing;
@property(nonatomic,readonly) BOOL includesKeys;
@property(nonatomic,readonly) NSInteger iteration, limit;
@property(nonatomic,readonly) Event lastContact;
- (instancetype)initWithOutput:(id<IMMacroOutput>)output;
- (BOOL)startRecordingAtQuarter:(NSInteger)quarter includeKeys:(BOOL)keys;
- (void)captureAcceptedEvent:(Event)event;
- (IMActionMacro *)finishRecording;
- (BOOL)play:(IMActionMacro *)macro times:(NSInteger)times at:(double)now;
- (IMMacroProgress)advanceAt:(double)now portraitSize:(CGSize)points;
- (void)stopAt:(double)now;
@end
