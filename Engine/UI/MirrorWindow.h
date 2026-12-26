#pragma once
#import <AppKit/AppKit.h>

// The delegate does not own the session, the current device or the input
// queue. Its view only needs to support window chrome and text focus.
@protocol MirrorWindowContent <NSObject>
- (BOOL)isDraggingBar;
- (void)hideBar;
- (void)previewBar;
- (void)repositionBar;
- (void)setFullScreenControls:(BOOL)fullScreen;
- (void)cancelComposition;
- (void)setTextContextActive:(BOOL)active;
@end

@interface MirrorDelegate : NSObject <NSWindowDelegate,NSApplicationDelegate>
- (instancetype)initWithWindow:(NSWindow *)window
                       content:(NSView<MirrorWindowContent> *)content
                       closing:(BOOL (^)(void))closing
                     videoSize:(CGSize (^)(void))videoSize
                  releaseInput:(dispatch_block_t)releaseInput
                  requestClose:(dispatch_block_t)requestClose;
- (instancetype)init NS_UNAVAILABLE;
- (void)beginRememberingForDevice:(NSString *)identifier;
- (void)finishRemembering;
@end

NSWindow *makeMirrorWindow(NSRect rect);
NSWindow *makeMirrorReconnectWindow(NSString *identifier);
NSRect adjacentFrame(NSRect screen,NSRect parent,NSSize content,NSSize minimum,NSSize chrome);
void mirrorPositionWindow(NSWindow *window,NSSize ratio,NSString *identifier);
void mirrorFitWindow(NSWindow *window,CGSize ratio);
void mirrorResizeWindow(NSWindow *window,CGSize videoSize,BOOL actualSize);
