#pragma once
#import <AppKit/AppKit.h>

// One binding for the control menu, toolbar and keyboard. Rows with no
// title are keyboard-only. Up/down consult the playback policy first.
typedef NS_ENUM(NSInteger,MirrorCommand) {
    ChooseDevice, NewMirrorWindow, LockAction, MuteAction, HomeAction, SwitcherAction, RotateLeft, RotateRight,
    ToggleMeter, ZoomToFit, ActualSize, Screenshot, ToggleKeypad, VolumeUpAction, VolumeDownAction,
    MirrorCommandCount
};

typedef struct {
    __unsafe_unretained NSString *key;
    NSEventModifierFlags modifiers;
    __unsafe_unretained NSString *title,*symbol;
    BOOL separatorBefore;
} MirrorBinding;

enum { MirrorCmd=NSEventModifierFlagCommand, MirrorShiftCmd=MirrorCmd|NSEventModifierFlagShift };
static const MirrorBinding bindings[MirrorCommandCount]={
    [ChooseDevice]  = {@"d",MirrorShiftCmd,@"Switch Device…",@"ipad.and.iphone",NO},
    [NewMirrorWindow] = {@"n",MirrorCmd,@"New Window…",@"plus.rectangle.on.rectangle",NO},
    [LockAction]    = {@"l",MirrorCmd,@"Lock or Wake Device",@"lock",YES},
    [MuteAction]    = {@"m",MirrorShiftCmd,@"Play Audio on Mac",@"speaker.wave.2",NO},
    [HomeAction]    = {@"h",MirrorShiftCmd,@"Home Screen",@"circle.grid.3x3.fill",YES},
    [SwitcherAction]= {@"h",MirrorShiftCmd|NSEventModifierFlagControl,@"App Switcher",@"rectangle.on.rectangle",NO},
    [RotateLeft]    = {@"\uF702",MirrorCmd,@"Rotate Left",@"rotate.left",YES},
    [RotateRight]   = {@"\uF703",MirrorCmd,@"Rotate Right",@"rotate.right",NO},
    [ToggleMeter]   = {@"p",MirrorShiftCmd,@"Show Frame Rate and Bitrate",@"speedometer",NO},
    [ZoomToFit]     = {@"0",MirrorCmd,@"Fit to Screen",@"arrow.up.left.and.arrow.down.right",NO},
    [ActualSize]    = {@"1",MirrorCmd,@"Actual Size",@"1.square",NO},
    [Screenshot]    = {@"s",MirrorShiftCmd,@"Save Screenshot to Pictures",@"camera",YES},
    [ToggleKeypad]  = {@"k",MirrorCmd,@"Keypad",@"keyboard",NO},
    [VolumeUpAction]= {@"\uF700",MirrorCmd,nil,nil,NO},
    [VolumeDownAction]={@"\uF701",MirrorCmd,nil,nil,NO}
};

static inline MirrorCommand mirrorCommandForKey(NSString *key,NSEventModifierFlags flags){
    for(NSInteger i=0;i<MirrorCommandCount;i++){
        if(bindings[i].modifiers==flags && [bindings[i].key isEqual:key]) return (MirrorCommand)i;
    }
    return MirrorCommandCount;
}

static inline NSString *mirrorShortcut(MirrorCommand command){
    MirrorBinding b=bindings[command];
    NSString *key=b.key.uppercaseString;
    switch([key characterAtIndex:0]){
        case NSUpArrowFunctionKey: key=@"↑"; break;
        case NSDownArrowFunctionKey: key=@"↓"; break;
        case NSLeftArrowFunctionKey: key=@"←"; break;
        case NSRightArrowFunctionKey: key=@"→"; break;
    }
    return [NSString stringWithFormat:@"%@%@⌘%@",b.modifiers&NSEventModifierFlagControl?@"⌃":@"",
        b.modifiers&NSEventModifierFlagShift?@"⇧":@"",key];
}
