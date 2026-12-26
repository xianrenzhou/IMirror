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
@property(nonatomic) NSInteger replacementKey;
@property(nonatomic,readonly) NSInteger originalKey;
+ (NSMutableArray<IMMacroStep *> *)stepsForMacro:(IMActionMacro *)macro;
+ (IMMacroStep *)tap;
+ (IMActionMacro *)apply:(NSArray<IMMacroStep *> *)steps toMacro:(IMActionMacro *)macro;
+ (BOOL)canSendKey:(NSInteger)key;
@end
