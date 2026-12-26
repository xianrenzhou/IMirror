#pragma once
#import "ActionMacro.h"
#import "MacroShortcut.h"

typedef NS_ENUM(NSInteger, IMMacroStepKind) {
    IMTap, IMDrag, IMScroll, IMKeys, IMMixed
};

// Only complete groups may move. Samples stay immutable until Save. The
// editor uses displayed unit coordinates, regardless of device orientation.
@interface IMMacroStep : NSObject <NSCopying>
@property(nonatomic,readonly) IMMacroStepKind kind;
@property(nonatomic,readonly) NSUInteger count;
@property(nonatomic) double delay,duration,scrollScale;
@property(nonatomic) CGPoint start,end;
// A point for a tap/scroll, the edited polyline for a drag. No HID input.
@property(nonatomic,readonly) NSArray<NSValue *> *displayPath;
@property(nonatomic) NSInteger replacementKey;
@property(nonatomic,readonly) NSInteger originalKey;
+ (NSMutableArray<IMMacroStep *> *)stepsForMacro:(IMActionMacro *)macro;
+ (IMMacroStep *)tap;
+ (instancetype)tapAt:(CGPoint)point;
+ (instancetype)longPressAt:(CGPoint)point;
+ (instancetype)dragFrom:(CGPoint)start to:(CGPoint)end;
// HID keyboard usage, with modifier bits 0–7 corresponding to E0–E7.
+ (instancetype)keyAtUsage:(uint16_t)usage modifiers:(uint8_t)modifiers;
+ (IMActionMacro *)apply:(NSArray<IMMacroStep *> *)steps toMacro:(IMActionMacro *)macro;
+ (BOOL)canSendKey:(NSInteger)key;
@end
