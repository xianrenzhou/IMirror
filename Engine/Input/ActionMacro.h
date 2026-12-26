#pragma once
#import "InputQueue.h"

// Only device actions and relative times cross a session boundary. Neither
// AppKit events nor the in-memory HID/queue structs are a storage format.
enum { IMMacroMaxSteps=12000, IMMacroMaxSeconds=300, IMMacroMaxJitterRadius=100 };
@interface IMActionMacro : NSObject
@property(nonatomic,copy) NSString *name;
@property(nonatomic) BOOL enabled;
@property(nonatomic,copy) NSString *groupID; // nil for ungrouped
@property(nonatomic) double jitterRadius; // device points, zero disables offsets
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

@interface IMMacroGroup : NSObject
@property(nonatomic,copy,readonly) NSString *identifier;
@property(nonatomic,copy,readonly) NSString *name;
@property(nonatomic,readonly) BOOL enabled;
@end

// A device reservation guarantees one writer per directory. Each macro is
// replaced atomically, independently of all the other devices and recordings.
@interface IMMacroStore : NSObject
@property(nonatomic,readonly) BOOL enabled;
@property(nonatomic,copy,readonly) NSArray<IMMacroGroup *> *groups;
- (instancetype)initWithRoot:(NSURL *)root device:(NSString *)identifier;
- (BOOL)updateEnabled:(BOOL)enabled;
- (IMMacroGroup *)groupForID:(NSString *)groupID;
- (IMMacroGroup *)createGroup:(NSString *)name;
- (BOOL)renameGroup:(IMMacroGroup *)group name:(NSString *)name;
- (BOOL)setGroup:(IMMacroGroup *)group enabled:(BOOL)enabled;
// Reload after removal to pick up the now ungrouped members.
- (BOOL)removeGroup:(IMMacroGroup *)group;
- (BOOL)canPlay:(IMActionMacro *)macro;
- (NSArray<IMActionMacro *> *)load;
- (BOOL)save:(IMActionMacro *)macro;
- (BOOL)remove:(IMActionMacro *)macro;
@end
