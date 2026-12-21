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
    [ChooseDevice]  = {@"d",MirrorShiftCmd,@"切换设备…",@"ipad.and.iphone",NO},
    [NewMirrorWindow] = {@"n",MirrorCmd,@"新窗口…",@"plus.rectangle.on.rectangle",NO},
    [LockAction]    = {@"l",MirrorCmd,@"锁定或唤醒设备",@"lock",YES},
    [MuteAction]    = {@"m",MirrorShiftCmd,@"Mac 外放",@"speaker.wave.2",NO},
    [HomeAction]    = {@"h",MirrorShiftCmd,@"主屏幕",@"circle.grid.3x3.fill",YES},
    [SwitcherAction]= {@"h",MirrorShiftCmd|NSEventModifierFlagControl,@"App 切换器",@"rectangle.on.rectangle",NO},
    [RotateLeft]    = {@"\uF702",MirrorCmd,@"向左旋转",@"rotate.left",YES},
    [RotateRight]   = {@"\uF703",MirrorCmd,@"向右旋转",@"rotate.right",NO},
    [ToggleMeter]   = {@"p",MirrorShiftCmd,@"显示帧率和码率",@"speedometer",NO},
    [ZoomToFit]     = {@"0",MirrorCmd,@"适合屏幕",@"arrow.up.left.and.arrow.down.right",NO},
    [ActualSize]    = {@"1",MirrorCmd,@"实际大小",@"1.square",NO},
    [Screenshot]    = {@"s",MirrorShiftCmd,@"截屏到图片文件夹",@"camera",YES},
    [ToggleKeypad]  = {@"k",MirrorCmd,@"数字键盘",@"keyboard",NO},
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
