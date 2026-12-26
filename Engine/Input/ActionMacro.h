#pragma once
#import "InputQueue.h"

// Only device actions and relative times cross a session boundary. Neither
// AppKit events nor the in-memory HID/queue structs are a storage format.
enum { IMMacroMaxSteps=12000, IMMacroMaxSeconds=300 };
@interface IMActionMacro : NSObject
@property(nonatomic,copy) NSString *name;
@property(nonatomic) NSInteger shortcut; // IMShortcut, or 0 for none
@property(nonatomic) NSInteger repetitions; // zero means until stopped
@property(nonatomic) double interval;
@property(nonatomic,readonly) NSInteger quarter;
@property(nonatomic,readonly) NSUInteger count;
@property(nonatomic,readonly) double duration;
@property(nonatomic,readonly) BOOL containsKeys;
@property(nonatomic,readonly) BOOL full;
- (instancetype)initWithQuarter:(NSInteger)quarter includeKeys:(BOOL)keys;
- (void)capture:(Event)event;
- (Event)step:(NSUInteger)index; // submit is the offset in seconds
- (BOOL)complete;
- (IMActionMacro *)editableCopy;
- (IMActionMacro *)replacingEvents:(const Event *)events count:(NSUInteger)count;
@end

// A device reservation guarantees one writer per directory. Each macro is
// replaced atomically, independently of all the other devices and recordings.
@interface IMMacroStore : NSObject
- (instancetype)initWithRoot:(NSURL *)root device:(NSString *)identifier;
- (NSArray<IMActionMacro *> *)load;
- (BOOL)save:(IMActionMacro *)macro;
- (BOOL)remove:(IMActionMacro *)macro;
@end
