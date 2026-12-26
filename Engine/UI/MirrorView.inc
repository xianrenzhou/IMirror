// Adapted from ipb 0.6.0. See LICENSE-ipb.
// Keep the video in a background view so AppKit owns the control/video stacking order.
@interface VideoSurface : NSView @end
@implementation VideoSurface
- (BOOL)isFlipped { return YES; }
- (NSView*)hitTest:(NSPoint)point { return nil; }
@end
// Consume panel input locally; clicks/scrolls must not become phone-coordinate input.
@interface KeypadPanel : NSVisualEffectView @end
@implementation KeypadPanel
- (BOOL)isFlipped { return YES; }
- (void)mouseDown:(NSEvent*)event {}
- (void)scrollWheel:(NSEvent*)event {}
@end
#include "NoticeView.inc"
#include "MeterView.inc"
#include "Commands.h"
#include "FloatingBar.inc"
@interface MirrorView : NSView <NSTextInputClient,NSUserInterfaceValidations> {
    NSButton *_keypadClose;
    MirrorBarPanel *_panel;
    MirrorBar *_bar;
    NSTrackingArea *_topEdge;
    NSMenu *_controlMenu;
    NSMenuItem *_soundMenu,*_lockMenu,*_linkMenu;
    NSStackView *_sleepStack;
    NSImageView *_sleepSymbol;
    NSTextField *_sleepTitle,*_sleepNote;
    NSMenuItem *_meterMenu;
    NSMenuItem *_qualityMenu;
    NSButton *_smoothHint;
    BOOL _suggestedSmooth;
    MirrorMeterView *_meter;
    BOOL _meterEnabled;
    KeypadPanel *_keypad;
    NSTextField *_keypadTitle,*_keypadHint;
    NSArray<NSButton*> *_keypadKeys;
    NSMutableAttributedString *_markedText;
    NSRange _markedSelection;
    NSEvent *_keyEvent;
    BOOL _localVolumeKeys[2]; // Down and Up can be held independently.
    BOOL _capsLock;
    NSTextInputContext *_textContext;
    BOOL _textContextActive;
}
- (void)installControls;
- (void)setFullScreenControls:(BOOL)fullScreen;
- (void)showMore:(NSButton *)sender;
- (void)showMacros:(NSButton *)sender;
- (void)performControl:(id)sender;
- (void)hideBar;
- (BOOL)isDraggingBar;
- (void)repositionBar;
- (void)previewBar;
- (void)updateSession;
- (BOOL)canChangeQuality;
- (void)changeQuality:(id)sender;
- (void)updateMeter;
- (void)addControlMenuTo:(NSMenu*)menu;
- (void)performAction:(MirrorCommand)action;
- (void)cancelComposition;
@property(nonatomic,readonly) MirrorNoticeView *notice;
- (void)setTextContextActive:(BOOL)active;
@end
@implementation MirrorView
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    _keypad=[[KeypadPanel alloc] initWithFrame:NSZeroRect];
    _keypad.material=NSVisualEffectMaterialHUDWindow;
    _keypad.blendingMode=NSVisualEffectBlendingModeWithinWindow;
    _keypad.state=NSVisualEffectStateActive;
    _keypad.appearance=[NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
    _keypad.wantsLayer=YES; _keypad.layer.cornerRadius=12; _keypad.hidden=YES;
    _keypadTitle=[NSTextField labelWithString:MirrorText(@"Keypad")];
    [_keypad addSubview:_keypadTitle];
    _keypadHint=[NSTextField labelWithString:[NSString stringWithFormat:MirrorText(@"Send to %@"),mirror.device.family]];
    _keypadHint.textColor=NSColor.secondaryLabelColor;
    [_keypad addSubview:_keypadHint];
    _keypadClose=[NSButton buttonWithTitle:@"×" target:self action:@selector(toggleKeypad:)];
    _keypadClose.accessibilityLabel=MirrorText(@"Close Keypad");
    [_keypad addSubview:_keypadClose];
    NSArray *titles=@[@"1",@"2",@"3",@"4",@"5",@"6",@"7",@"8",@"9",@"⌫",@"0",@"↵"];
    const uint32_t usages[]={0x1e,0x1f,0x20,0x21,0x22,0x23,0x24,0x25,0x26,0x2a,0x27,0x28};
    NSMutableArray *keys=[NSMutableArray array];
    for(unsigned i=0;i<titles.count;i++){
        NSButton *button=[NSButton buttonWithTitle:titles[i] target:self action:@selector(keypadPress:)];
        button.tag=usages[i];
        if(i==9) button.accessibilityLabel=MirrorText(@"Delete");
        if(i==11) button.accessibilityLabel=MirrorText(@"Return");
        [_keypad addSubview:button]; [keys addObject:button];
    }
    _keypadKeys=keys;
    [self addSubview:_keypad];
    _markedText=[[NSMutableAttributedString alloc] initWithString:@""];
    _notice=[[MirrorNoticeView alloc] initWithFrame:NSZeroRect];
    [self addSubview:_notice positioned:NSWindowBelow relativeTo:_keypad];
    _capsLock=(NSEvent.modifierFlags&NSEventModifierFlagCapsLock)!=0;
    return self;
}
#include "Toolbar.inc"
#include "../Input/KeyboardEvents.inc"
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)layout {
    [super layout];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    CGRect content=mirror.display.videoSize.width>0 && mirror.display.videoSize.height>0 ?
        AVMakeRectWithAspectRatioInsideRect(mirror.display.videoSize,self.bounds):self.bounds;
    _meter.frame=NSMakeRect(round(NSMidX(content)-86),round(NSMinY(content)+mirrorDeviceTopInset),172,26);
    if(_smoothHint){
        CGFloat width=MAX(1,MIN(NSWidth(content)-12,MAX(186,ceil(_smoothHint.fittingSize.width))));
        _smoothHint.frame=NSMakeRect(round(NSMidX(content)-width/2),
            round(NSMinY(content)+(_meterEnabled?40:10)),width,30);
    }
    BOOL fullscreen=(self.window.styleMask & NSWindowStyleMaskFullScreen)!=0;
    CGFloat shortSide=MIN(content.size.width,content.size.height);
    CGFloat radius=fullscreen?0:MIN(mirror.device.capabilities.maximumRadius,shortSide*mirror.device.capabilities.radiusFraction);
    self.layer.cornerRadius=radius;
    self.layer.cornerCurve=kCACornerCurveContinuous;
    self.layer.borderWidth=fullscreen?0:2;
    self.layer.borderColor=NSColor.blackColor.CGColor;
    mirror.display.contentClip.frame=content;
    if(mirror.display.videoSize.width>0 && mirror.display.videoSize.height>0){
        CGFloat sx=content.size.width/mirror.display.videoSize.width,sy=sx;
        mirror.display.nativeClip.affineTransform=CGAffineTransformIdentity;
        mirror.display.nativeClip.bounds=CGRectMake(0,0,mirror.display.contentRect.size.width*sx,mirror.display.contentRect.size.height*sy);
        mirror.display.nativeClip.position=CGPointMake(content.size.width/2,content.size.height/2);
        mirror.display.nativeClip.affineTransform=CGAffineTransformMakeRotation(-mirror.display.quarter*M_PI_2);
        mirror.display.layer.frame=CGRectMake(-mirror.display.contentRect.origin.x*sx,-mirror.display.contentRect.origin.y*sy,
                                 mirror.display.frameSize.width*sx,mirror.display.frameSize.height*sy);
    }else mirror.display.layer.frame=mirror.display.contentClip.bounds;
    mirror.display.layer.contentsScale=self.window.backingScaleFactor;
    [CATransaction commit];
    CGFloat width=MAX(1,MIN(232,self.bounds.size.width-24));
    CGFloat height=MAX(1,MIN(300,self.bounds.size.height-58));
    _keypad.frame=NSMakeRect(MAX(0,self.bounds.size.width-width-12),MAX(0,self.bounds.size.height-height-12),width,height);
    [_notice placeIn:content];
    [mirror.input.macros placeBadge:content];
    CGFloat sx=width/232,sy=height/300;
    _keypadTitle.frame=NSMakeRect(12*sx,12*sy,174*sx,20*sy);
    _keypadTitle.font=[NSFont systemFontOfSize:MAX(10,14*MIN(sx,sy)) weight:NSFontWeightMedium];
    _keypadClose.frame=NSMakeRect(194*sx,8*sy,28*sx,26*sy);
    _keypadHint.frame=NSMakeRect(12*sx,274*sy,208*sx,18*sy);
    _keypadHint.font=[NSFont systemFontOfSize:MAX(9,11*MIN(sx,sy))];
    for(unsigned i=0;i<_keypadKeys.count;i++){
        NSButton *button=_keypadKeys[i];
        button.frame=NSMakeRect((12+(i%3)*72)*sx,(42+(i/3)*57)*sy,64*sx,49*sy);
        button.font=[NSFont systemFontOfSize:MAX(10,24*MIN(sx,sy))];
    }
}
- (void)viewDidChangeBackingProperties { [super viewDidChangeBackingProperties]; [self setNeedsLayout:YES]; }
- (BOOL)performKeyEquivalent:(NSEvent*)event {
    if(self.window.attachedSheet) return NO;
    if([mirror.input.macros handleKey:event]) return YES;
    NSEventModifierFlags flags=event.modifierFlags &
        (NSEventModifierFlagCommand|NSEventModifierFlagShift|NSEventModifierFlagControl|NSEventModifierFlagOption);
    NSString *key=event.charactersIgnoringModifiers.lowercaseString;
    NSEventModifierFlags command=NSEventModifierFlagCommand,shiftCommand=command|NSEventModifierFlagShift;
    if((flags&command) && [self handleVolumeArrow:event]) return YES;
    if(directKeyboard() && flags==shiftCommand && event.keyCode==34){
        if(!event.isARepeat) [self nextInputSource:nil];
        return YES;
    }
    if(flags==command && ([key isEqualToString:@"w"] || [key isEqualToString:@"q"])){
        if(!event.isARepeat){
            if([key isEqualToString:@"q"]) [NSApp terminate:nil]; else [self.window performClose:nil];
        }
        return YES;
    }
    if(flags==command && ([key isEqualToString:@"v"] || [key isEqualToString:@"c"] || [key isEqualToString:@"x"] || [key isEqualToString:@"a"])){
        if(event.isARepeat) return YES;
        if([key isEqualToString:@"v"]) [self paste:nil];
        else if([key isEqualToString:@"c"]) [self copy:nil];
        else if([key isEqualToString:@"x"]) [self cut:nil];
        else [self forwardKey:event];
        return YES;
    }
    MirrorCommand action=mirrorCommandForKey(key,flags);
    if(action!=MirrorCommandCount){
        if(!event.isARepeat) [self performAction:action];
        return YES;
    }
    if(flags&command){ [self forwardKey:event]; return YES; }
    return [super performKeyEquivalent:event];
}
- (void)performAction:(MirrorCommand)action {
    if(!mirror.ready || mirror.closing || atomic_load(&mirror.failure)) return;
    if(self.window.attachedSheet) return;
    if(action==ChooseDevice || action==NewMirrorWindow){
        [self hideBar];
        atomic_store(&mirror.sound.deadline,0);
        releaseAllInput();
        [self cancelComposition];
        _keypad.hidden=YES;
        mirror.chooseDevice(self.window,action==NewMirrorWindow);
        return;
    }
    if(action==ToggleMeter){
        _meterEnabled=!_meterEnabled;
        [NSUserDefaults.standardUserDefaults setBool:_meterEnabled forKey:@"ShowVideoMeter"];
        [self updateMeter];
        return;
    }
    if(action==MuteAction){ toggleMacPlayback(); return; }
    if(mirror.display.control.misses || controlPaused() || (deviceNeedsAttention() && action!=LockAction)) return;
    // refreshDisplay already drains input before sending an orientation change.
    if(action==RotateLeft || action==RotateRight){ rotateDisplay(action==RotateLeft?1:-1); return; }
    double t=nowSec();

    // Main producer clears pressed immediately: subsequent drag/up cannot revive
    // the old gesture. FIFO worker completes this UP + barrier before the key.
    releaseMouse(t); releaseScroll(t);
    releaseKeyboard(NO);
    Kind kind=KeyHome;
    BOOL deviceButton=YES;
    switch(action){
        case HomeAction: kind=KeyHome; break;
        case SwitcherAction: kind=KeyRecents; break;
        case LockAction: kind=KeyLock; break;
        case VolumeUpAction: kind=KeyVolumeUp; break;
        case VolumeDownAction: kind=KeyVolumeDown; break;
        case Screenshot: case ToggleKeypad: case ActualSize: case ZoomToFit: deviceButton=NO; break;
        default: return;
    }
    if(deviceButton){
        if(mirror.sound.busy && (kind==KeyVolumeUp || kind==KeyVolumeDown || kind==KeyLock)) return;
        submit(kind,0,atomic_load(&mirror.input.generation),0,0,t);
    }
    else if(!mirror.input.shortcutPending){
        mirror.input.shortcutPending=YES;
        uint64_t generation=atomic_load(&mirror.input.generation);
        // The group includes the drain and all key continuations, hence the UP
        // barrier completes before any local action. One notification at most.
        dispatch_group_notify(mirror.input.group,dispatch_get_main_queue(),^{
            mirror.input.shortcutPending=NO;
            if(!mirror.ready || mirror.closing || atomic_load(&mirror.failure) || generation!=atomic_load(&mirror.input.generation)) return;
            if(action==Screenshot) saveScreenshot();
            else if(action==ToggleKeypad) [self toggleKeypad:nil];
            else resizeMirror(action==ActualSize);
        });
    }
}
#include "../Input/PointerEvents.inc"
@end
