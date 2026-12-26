// Adapted from ipb 0.6.0. See LICENSE-ipb.
#import "MirrorWindow.h"
#import "WindowPlacement.h"

// Before the first frame use a screen-fitting placeholder; afterwards lock to
// presentation dimensions. Reapply on format/screen changes, never per frame.
void mirrorFitWindow(NSWindow *window,CGSize ratio){
    // Rotation must update the video layer even when AppKit keeps the window
    // the same size (full screen, or a 180-degree turn).
    [window.contentView setNeedsLayout:YES];
    NSScreen *screen=window.screen ?: NSScreen.mainScreen;
    if(!screen || (window.styleMask & NSWindowStyleMaskFullScreen)){
        [window.contentView layoutSubtreeIfNeeded];
        return;
    }
    NSRect visible=mirrorWorkArea(screen.visibleFrame);
    NSSize available=[window contentRectForFrameRect:visible].size;
    NSSize current=window.contentView.bounds.size;
    double height=MIN(current.height,available.height);
    height=MIN(height,available.width*ratio.height/ratio.width);
    if(height<=0) return;
    NSSize content=mirrorAspectSize(NSMakeSize(MIN(current.width,available.width),height),ratio);
    window.contentAspectRatio=ratio;
    if(!NSEqualSizes(current,content)) [window setContentSize:content];
    NSRect frame=window.frame;
    frame.origin.x=MAX(NSMinX(visible),MIN(frame.origin.x,NSMaxX(visible)-frame.size.width));
    frame.origin.y=MAX(NSMinY(visible),MIN(frame.origin.y,NSMaxY(visible)-frame.size.height));
    [window setFrame:frame display:YES];
    [window.contentView layoutSubtreeIfNeeded];
}

// Local shortcuts retain the existing aspect-ratio policy; only the requested size changes.
void mirrorResizeWindow(NSWindow *window,CGSize videoSize,BOOL actualSize){
    if(videoSize.width<=0 || videoSize.height<=0){ fprintf(stderr,"ipb-mirror: resize: no video frame yet\n"); return; }
    NSScreen *screen=window.screen ?: NSScreen.mainScreen;
    if(!screen || (window.styleMask & NSWindowStyleMaskFullScreen)) return;
    NSRect visible=mirrorWorkArea(screen.visibleFrame);
    NSSize available=[window contentRectForFrameRect:visible].size;
    double scale=MIN(available.width/videoSize.width,available.height/videoSize.height);
    if(scale<=0) return;
    if(actualSize){
        double oneToOne=1.0/window.backingScaleFactor;
        if(oneToOne<=scale) scale=oneToOne;
        else fprintf(stderr,"ipb-mirror: Actual Size exceeds the visible screen; using Zoom to Fit.\n");
    }
    [window setContentSize:NSMakeSize(videoSize.width*scale,videoSize.height*scale)];
    mirrorFitWindow(window,videoSize);
}

@implementation MirrorDelegate {
    BOOL _placingWindow,_changingFullScreen;
    NSString *_placementKey;
    NSTimer *_saveTimer;
    __weak NSWindow *_window;
    __weak NSView<MirrorWindowContent> *_content;
    BOOL (^_closing)(void);
    CGSize (^_videoSize)(void);
    dispatch_block_t _releaseInput,_requestClose;
}
- (instancetype)initWithWindow:(NSWindow *)window
                       content:(NSView<MirrorWindowContent> *)content
                       closing:(BOOL (^)(void))closing
                     videoSize:(CGSize (^)(void))videoSize
                  releaseInput:(dispatch_block_t)releaseInput
                  requestClose:(dispatch_block_t)requestClose {
    if(!(self=[super init])) return nil;
    _window=window;
    _content=content;
    _closing=[closing copy];
    _videoSize=[videoSize copy];
    _releaseInput=[releaseInput copy];
    _requestClose=[requestClose copy];
    return self;
}
- (void)savePlacement {
    [_saveTimer invalidate]; _saveTimer=nil;
    if(!_placementKey || _changingFullScreen) return;
    NSDictionary *record=mirrorPlacement(_window);
    if(record) [NSUserDefaults.standardUserDefaults setObject:record forKey:_placementKey];
}
- (void)scheduleSave {
    if(!_placementKey || _changingFullScreen || (_window.styleMask&NSWindowStyleMaskFullScreen)) return;
    if(_saveTimer){
        _saveTimer.fireDate=[NSDate dateWithTimeIntervalSinceNow:.3];
        return;
    }
    __weak MirrorDelegate *weakSelf=self;
    _saveTimer=[NSTimer scheduledTimerWithTimeInterval:.3 repeats:NO block:^(NSTimer *timer){
        [weakSelf savePlacement];
    }];
}
- (void)beginRememberingForDevice:(NSString *)identifier {
    _placementKey=mirrorPlacementKey(identifier);
    [self scheduleSave];
}
- (void)finishRemembering {
    [self savePlacement];
    // Switching devices or reconnecting can immediately execv a new process.
    if(_placementKey) [NSUserDefaults.standardUserDefaults synchronize];
    _placementKey=nil;
}
- (void)releaseFocus {
    _releaseInput();
    NSView<MirrorWindowContent> *view=_content;
    [view cancelComposition];
    [view setTextContextActive:NO];
}
- (BOOL)windowShouldClose:(NSWindow*)window { _requestClose(); return NO; }
// AppKit can change the frame without going through mirrorFitWindow (dragging a
// corner, moving, zooming, or restoring). Reconcile both position and size.
- (void)placeWindow:(NSWindow *)window {
    if(_placingWindow || _changingFullScreen || _closing()) return;
    NSView<MirrorWindowContent> *view=_content;
    // Both drag surfaces constrain before each move. Reapplying bounds
    // from the system move notification can pull it back to the old screen.
    if(!view.isDraggingBar && window.screen && window.isVisible && !(window.styleMask&NSWindowStyleMaskFullScreen)){
        NSRect frame=mirrorWindowFrame(window.frame,window.screen.visibleFrame);
        if(!NSEqualRects(frame,window.frame)){
            _placingWindow=YES;
            [window setFrame:frame display:YES];
            _placingWindow=NO;
        }
    }
    [view repositionBar];
    [self scheduleSave];
}
- (NSSize)windowWillResize:(NSWindow *)window toSize:(NSSize)size {
    if(_changingFullScreen || !window.screen || (window.styleMask&NSWindowStyleMaskFullScreen)) return size;
    return mirrorLimitSize(size,window.screen.visibleFrame);
}
- (void)windowDidMove:(NSNotification*)n { [self placeWindow:n.object]; }
- (void)windowDidResize:(NSNotification*)n { [self placeWindow:n.object]; }
- (void)windowDidEndLiveResize:(NSNotification*)n { [self placeWindow:n.object]; }
- (void)windowWillMiniaturize:(NSNotification*)n {
    [self savePlacement];
    [_content hideBar];
}
- (void)windowWillEnterFullScreen:(NSNotification*)n {
    [self savePlacement];
    _changingFullScreen=YES;
    [_content setFullScreenControls:YES];
}
- (void)windowWillExitFullScreen:(NSNotification*)n {
    _changingFullScreen=YES;
}
- (void)windowDidChangeScreen:(NSNotification*)n {
    if(_changingFullScreen || [_content isDraggingBar]) return;
    [self fitVideo];
}
- (void)fitVideo {
    CGSize size=_videoSize();
    if(size.width>0 && size.height>0) mirrorFitWindow(_window,size);
}
- (void)finishFullScreenChange:(NSWindow *)window fullScreen:(BOOL)fullScreen {
    // AppKit may replace the title bar and its buttons during the animation.
    [_content setFullScreenControls:fullScreen];
    _changingFullScreen=NO;
    if(!fullScreen && !_closing()) [self fitVideo];
    [self placeWindow:window];
}
- (void)windowDidEnterFullScreen:(NSNotification*)n {
    [self finishFullScreenChange:n.object fullScreen:YES];
}
- (void)windowDidExitFullScreen:(NSNotification*)n {
    [self finishFullScreenChange:n.object fullScreen:NO];
    [_content previewBar];
}
- (void)windowDidFailToEnterFullScreen:(NSWindow *)window {
    [self finishFullScreenChange:window fullScreen:NO];
}
- (void)windowDidFailToExitFullScreen:(NSWindow *)window {
    [self finishFullScreenChange:window fullScreen:YES];
}
- (void)windowDidBecomeKey:(NSNotification*)n { [_content setTextContextActive:YES]; }
- (void)windowDidResignKey:(NSNotification*)n { [_content hideBar]; [self releaseFocus]; }
- (void)applicationDidBecomeActive:(NSNotification*)n {
    if(!_closing() && _window.isMiniaturized) [_window deminiaturize:nil];
    if(_window.isKeyWindow) [_content setTextContextActive:YES];
}
- (void)applicationDidResignActive:(NSNotification*)n { [self releaseFocus]; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication*)app {
    _requestClose(); return NSTerminateCancel;
}
@end

// Prefer the wider side of the original window. Only resize the new mirror,
// respecting its content aspect ratio, minimum size and title bar.
NSRect adjacentFrame(NSRect screen,NSRect parent,NSSize content,NSSize minimum,NSSize chrome){
    const CGFloat gap=12;
    CGFloat left=NSMinX(parent)-NSMinX(screen)-gap,right=NSMaxX(screen)-NSMaxX(parent)-gap;
    CGFloat scale=MIN(1,MIN((MAX(left,right)-chrome.width)/content.width,
                            (screen.size.height-chrome.height)/content.height));
    scale=MIN(1,MAX(scale,MAX(minimum.width/content.width,minimum.height/content.height)));
    NSSize size=NSMakeSize(round(content.width*scale)+chrome.width,round(content.height*scale)+chrome.height);
    CGFloat x=right>=left ? NSMaxX(parent)+gap : NSMinX(parent)-gap-size.width;
    x=MAX(NSMinX(screen),MIN(x,NSMaxX(screen)-size.width));
    CGFloat y=MAX(NSMinY(screen),MIN(NSMaxY(parent),NSMaxY(screen))-size.height);
    return NSMakeRect(x,y,size.width,size.height);
}
void mirrorPositionWindow(NSWindow *window,NSSize ratio,NSString *identifier){
    // A one-time frame from a live update wins over the older saved value.
    // Otherwise restore this device before falling back to a sibling or center.
    NSRect restored=NSZeroRect;
    const char *resume=getenv("IPADMIRROR_RESUME_FRAME");
    if(resume && [NSProcessInfo.processInfo.arguments containsObject:@"--resume"]){
        restored=mirrorRestorePlacement(@{@"frame":[NSString stringWithUTF8String:resume] ?: @""},ratio);
        unsetenv("IPADMIRROR_RESUME_FRAME");
    }
    NSString *key=mirrorPlacementKey(identifier);
    if(NSIsEmptyRect(restored) && key)
        restored=mirrorRestorePlacement([NSUserDefaults.standardUserDefaults dictionaryForKey:key],ratio);
    if(!NSIsEmptyRect(restored)){
        [window setFrame:restored display:NO];
        return;
    }
    NSString *hint=NSProcessInfo.processInfo.environment[@"IPADMIRROR_BESIDE"];
    NSRect parent=hint ? NSRectFromString(hint) : NSZeroRect;
    NSSize content=window.contentView.bounds.size, frame=window.frame.size;
    if(!NSIsEmptyRect(parent) && content.width>0 && content.height>0){
        for(NSScreen *screen in NSScreen.screens){
            if(!NSPointInRect(NSMakePoint(NSMidX(parent),NSMidY(parent)),screen.frame)) continue;
            NSSize chrome=NSMakeSize(frame.width-content.width,frame.height-content.height);
            NSRect next=adjacentFrame(mirrorWorkArea(screen.visibleFrame),parent,content,window.contentMinSize,chrome);
            [window setFrame:mirrorWindowFrame(next,screen.visibleFrame) display:NO];
            return;
        }
    }
    [window center];
    if(window.screen) [window setFrame:mirrorWindowFrame(window.frame,window.screen.visibleFrame) display:NO];
}
NSWindow *makeMirrorWindow(NSRect rect){
    NSWindow *window=[[NSWindow alloc] initWithContentRect:rect
        styleMask:NSWindowStyleMaskFullSizeContentView|NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable
        backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed=NO;
    window.backgroundColor=NSColor.clearColor; window.opaque=NO;
    return window;
}

// The picker owns this window during discovery. Reuse it for live video so
// the chooser and the normal window opening animation never flash in between.
NSWindow *makeMirrorReconnectWindow(NSString *identifier){
    NSString *key=mirrorPlacementKey(identifier);
    if(!key) return nil;
    NSDictionary *saved=[NSUserDefaults.standardUserDefaults dictionaryForKey:key];
    NSRect frame=mirrorRestorePlacement(saved,mirrorReadRect(saved[@"frame"]).size);
    if(NSIsEmptyRect(frame)) return nil;
    NSWindow *window=makeMirrorWindow(frame);
    window.animationBehavior=NSWindowAnimationBehaviorNone;
    window.titleVisibility=NSWindowTitleHidden;
    window.titlebarAppearsTransparent=YES;
    window.movable=NO;
    window.styleMask&=~(NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable);
    [window standardWindowButton:NSWindowZoomButton].hidden=YES;
    [window standardWindowButton:NSWindowMiniaturizeButton].hidden=YES;
    [window setFrame:frame display:NO];
    return window;
}
