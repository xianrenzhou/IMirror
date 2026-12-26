#import "MirrorView.h"
#import "../Input/InputLifecycle.h"
#import "../Input/MacroController.h"
#import "../Media/QualityPolicy.h"
#import "../AirPlay/DirectPanel.h"
#import "WindowGeometry.h"

// Adapted from ipb 0.6.0. See LICENSE-ipb.
// Keep the video in a background view so AppKit owns the control/video stacking order.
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
@implementation MirrorView {
    id<MirrorViewHost> _host;
    MirrorInputState *_input;
    const MirrorDisplayState *_display;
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
    NSMenuItem *_qualityMenu,*_bufferMenu;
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
- (instancetype)initWithFrame:(NSRect)frame host:(id<MirrorViewHost>)host {
    if(!(self=[super initWithFrame:frame])) return nil;
    _host=host; _input=host.input; _display=host.display;
    _keypad=[[KeypadPanel alloc] initWithFrame:NSZeroRect];
    _keypad.material=NSVisualEffectMaterialHUDWindow;
    _keypad.blendingMode=NSVisualEffectBlendingModeWithinWindow;
    _keypad.state=NSVisualEffectStateActive;
    _keypad.appearance=[NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
    _keypad.wantsLayer=YES; _keypad.layer.cornerRadius=12; _keypad.hidden=YES;
    _keypadTitle=[NSTextField labelWithString:MirrorText(@"Keypad")];
    [_keypad addSubview:_keypadTitle];
    _keypadHint=[NSTextField labelWithString:[NSString stringWithFormat:MirrorText(@"Send to %@"),_host.family]];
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
    CGRect content=_display->videoSize.width>0 && _display->videoSize.height>0 ?
        AVMakeRectWithAspectRatioInsideRect(_display->videoSize,self.bounds):self.bounds;
    _meter.frame=NSMakeRect(round(NSMidX(content)-86),round(NSMinY(content)+mirrorDeviceTopInset),172,26);
    if(_smoothHint){
        CGFloat width=MAX(1,MIN(NSWidth(content)-12,MAX(186,ceil(_smoothHint.fittingSize.width))));
        _smoothHint.frame=NSMakeRect(round(NSMidX(content)-width/2),
            round(NSMinY(content)+(_meterEnabled?40:10)),width,30);
    }
    BOOL fullscreen=(self.window.styleMask & NSWindowStyleMaskFullScreen)!=0;
    CGFloat shortSide=MIN(content.size.width,content.size.height);
    CGFloat radius=fullscreen?0:MIN(_host.capabilities.maximumRadius,shortSide*_host.capabilities.radiusFraction);
    self.layer.cornerRadius=radius;
    self.layer.cornerCurve=kCACornerCurveContinuous;
    self.layer.borderWidth=fullscreen?0:2;
    self.layer.borderColor=NSColor.blackColor.CGColor;
    _display->contentClip.frame=content;
    if(_display->videoSize.width>0 && _display->videoSize.height>0){
        CGFloat sx=content.size.width/_display->videoSize.width,sy=sx;
        _display->nativeClip.affineTransform=CGAffineTransformIdentity;
        _display->nativeClip.bounds=CGRectMake(0,0,_display->contentRect.size.width*sx,_display->contentRect.size.height*sy);
        _display->nativeClip.position=CGPointMake(content.size.width/2,content.size.height/2);
        _display->nativeClip.affineTransform=CGAffineTransformMakeRotation(-_display->quarter*M_PI_2);
        _display->layer.frame=CGRectMake(-_display->contentRect.origin.x*sx,-_display->contentRect.origin.y*sy,
                                 _display->frameSize.width*sx,_display->frameSize.height*sy);
    }else _display->layer.frame=_display->contentClip.bounds;
    _display->layer.contentsScale=self.window.backingScaleFactor;
    [CATransaction commit];
    CGFloat width=MAX(1,MIN(232,self.bounds.size.width-24));
    CGFloat height=MAX(1,MIN(300,self.bounds.size.height-58));
    _keypad.frame=NSMakeRect(MAX(0,self.bounds.size.width-width-12),MAX(0,self.bounds.size.height-height-12),width,height);
    [_notice placeIn:content];
    [_input->macros placeBadge:content];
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
    if([_input->macros handleKey:event]) return YES;
    NSEventModifierFlags flags=event.modifierFlags &
        (NSEventModifierFlagCommand|NSEventModifierFlagShift|NSEventModifierFlagControl|NSEventModifierFlagOption);
    NSString *key=event.charactersIgnoringModifiers.lowercaseString;
    NSEventModifierFlags command=NSEventModifierFlagCommand,shiftCommand=command|NSEventModifierFlagShift;
    if((flags&command) && [self handleVolumeArrow:event]) return YES;
    if(_host.capabilities.deviceKeyboard && flags==shiftCommand && event.keyCode==34){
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
    if(!_host.status.ready || _host.status.closing || _host.status.failed) return;
    if(self.window.attachedSheet) return;
    if(action==ChooseDevice || action==NewMirrorWindow){
        [self hideBar];
        [_host cancelSoundRequest];
        mirrorReleaseAll(_input);
        [self cancelComposition];
        _keypad.hidden=YES;
        [_host chooseIn:self.window separate:action==NewMirrorWindow];
        return;
    }
    if(action==ToggleMeter){
        _meterEnabled=!_meterEnabled;
        [NSUserDefaults.standardUserDefaults setBool:_meterEnabled forKey:@"ShowVideoMeter"];
        [self updateMeter];
        return;
    }
    if(action==MuteAction){ [_host togglePlayback]; return; }
    if(_display->control.misses || _host.status.paused || (_host.status.attention && action!=LockAction)) return;
    // refreshDisplay already drains input before sending an orientation change.
    if(action==RotateLeft || action==RotateRight){ [_host rotate:action==RotateLeft?1:-1]; return; }
    double t=mirrorInputNow(_input);

    // Main producer clears pressed immediately: subsequent drag/up cannot revive
    // the old gesture. FIFO worker completes this UP + barrier before the key.
    mirrorReleaseMouse(_input,t); mirrorReleaseScroll(_input,t);
    mirrorReleaseKeyboard(_input,NO);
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
        if(_host.sound.busy && (kind==KeyVolumeUp || kind==KeyVolumeDown || kind==KeyLock)) return;
        mirrorSubmit(_input,kind,0,atomic_load(&_input->generation),0,0,t);
    }
    else if(!_input->shortcutPending){
        _input->shortcutPending=YES;
        uint64_t generation=atomic_load(&_input->generation);
        // The group includes the drain and all key continuations, hence the UP
        // barrier completes before any local action. One notification at most.
        dispatch_group_notify(self->_input->group,dispatch_get_main_queue(),^{
            self->_input->shortcutPending=NO;
            if(!self->_host.status.ready || self->_host.status.closing || self->_host.status.failed || generation!=atomic_load(&self->_input->generation)) return;
            if(action==Screenshot) [self->_host saveScreenshot];
            else if(action==ToggleKeypad) [self toggleKeypad:nil];
            else [self->_host resizeActual:action==ActualSize];
        });
    }
}
#include "../Input/PointerEvents.inc"
@end
