// Adapter for the current session. Only this boundary translates a normalized
// macro event into the live FIFO, or takes a retained editor reference frame.
#import "../Input/MacroHost.h"
#import "../Input/MacroOffset.h"

@interface IMMacroSessionHost : NSObject <IMMacroHost>
@end

@implementation IMMacroSessionHost
- (NSWindow *)window { return mirror.window; }
- (NSString *)deviceIdentifier { return mirror.device.identifier; }
- (BOOL)closing { return mirror.closing; }
- (BOOL)canControl {
    return mirror.ready && !mirror.closing && !mirror.route.pending && !atomic_load(&mirror.failure) &&
        !deviceNeedsAttention() && !controlPaused() && !mirror.display.updating && mirror.display.videoSize.width>0;
}
- (BOOL)hasScreen { return mirror.display.info.nativeSize.width>0 || mirror.display.videoSize.width>0; }
- (BOOL)pointerActive { return mirror.input.pointer.pressed || mirror.input.scroll.active; }
- (BOOL)keysHeld { return !ipbKeyboardEmpty(mirror.input.held); }
- (NSInteger)inputQuarter { return inputRotation(); }
- (double)clock { return nowSec(); }
- (void)showSymbol:(NSString *)symbol message:(NSString *)message { mirrorNotice(symbol,message); }
- (void)prepareMacroInput { mirrorReleaseAll(&mirror.input); }
- (void)finishLiveInput {
    double now=nowSec();
    mirrorReleaseMouse(&mirror.input,now); mirrorReleaseScroll(&mirror.input,now); mirrorReleaseKeyboard(&mirror.input,NO);
}
- (BOOL)macroOutputBusy { return mirrorInputBusy(&mirror.input); }
- (BOOL)withdrawPendingMacro { return mirrorInputWithdrawMacro(&mirror.input); }
- (BOOL)enqueueMacroEvent:(Event *)event {
    // A compensating contact release retains the original gesture/generation.
    if(event->fromMacro || event->kind==KeyboardState){
        event->generation=atomic_load(&mirror.input.generation);
        event->keyboardEpoch=atomic_load(&mirror.input.keyboardEpoch);
    }
    if(event->fromMacro){
        if(event->kind==Down || event->scroll.starts) mirror.input.gesture++;
        event->gesture=mirror.input.gesture;
    }
    return enqueueInput(*event,nil);
}
- (CGSize)portraitPoints {
    return IMMacroScreenSize(mirror.display.info.nativeSize,mirror.display.info.pointScale,0);
}
- (CGSize)editorSizeForQuarter:(NSInteger)quarter {
    CGSize size=IMMacroScreenSize(mirror.display.info.nativeSize,mirror.display.info.pointScale,quarter);
    return size.width>0 ? size : IMMacroScreenSize(mirror.display.videoSize,1,quarter);
}
- (NSImage *)referenceForQuarter:(NSInteger)recorded size:(CGSize)size {
    int quarter=mirror.display.quarter;
    if(!mirror.ready || mirror.closing || deviceNeedsAttention() || mirror.display.updating ||
       recorded!=inputRotation() || quarter<0 || atomic_load(&mirror.failure)) return nil;
    CGRect crop;
    CVPixelBufferRef frame=mirrorFrameCopyImage(&mirror.frames,&crop);
    if(!frame) return nil;
    CGImageRef image=NULL;
    NSImage *reference=nil;
    @try {
        CGFloat w=quarter&1?crop.size.height:crop.size.width,h=quarter&1?crop.size.width:crop.size.height;
        if(size.width>0 && size.height>0 && h>0 && fabs(w*size.height/(h*size.width)-1)<.025){
            image=renderMirrorFrame(frame,crop,quarter);
            if(image) reference=[[NSImage alloc] initWithCGImage:image size:size];
        }
    } @catch(NSException *exception) {
        reference=nil;
    } @finally {
        if(image) CGImageRelease(image);
        CVPixelBufferRelease(frame);
    }
    return reference;
}
@end

@implementation IMMacroController (Session)
- (instancetype)initWithStore:(IMMacroStore *)store {
    return [self initWithStore:store host:[IMMacroSessionHost new]];
}
@end
