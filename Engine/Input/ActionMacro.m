#import "ActionMacro.h"
#import "MacroShortcut.h"
#include <math.h>

static BOOL integerIn(NSNumber *n,NSInteger low,NSInteger high){
    return [n isKindOfClass:NSNumber.class] && n.doubleValue>=low && n.doubleValue<=high &&
        n.integerValue==n.doubleValue;
}
static BOOL unit(NSNumber *n){ return n.doubleValue>=0 && n.doubleValue<=1; }

// v1 uses explicit operation names. No arbitrary buttons, pasteboard reads,
// device commands, host key codes, identifiers or absolute timestamps.
static NSArray *encodeAction(Event e) {
    NSNumber *t=@(e.submit);
    if(e.kind<=Up){
        NSString *op=e.kind==Down?@"down":e.kind==Move?@"move":@"up";
        return @[t,op,@(e.x),@(e.y),@(e.mode==BottomEdge?e.edgeQuarter:-1)];
    }
    if(isScroll(e.kind)){
        ScrollReport s=e.scroll;
        NSString *op=e.kind==ScrollPrecise?@"scroll":e.kind==ScrollWheel?@"wheel":@"end";
        return @[t,op,@(e.pointerValid),@(e.pointerX),@(e.pointerY),@(s.rawX),@(s.rawY),
                 @(s.accelX),@(s.accelY),@(s.phase),@(s.momentum),@(s.starts),@(s.ends)];
    }
    if(e.kind==KeyKeyboard) return @[t,@"keypad",@(e.keyboardUsage)];
    if(e.kind!=KeyboardState) return nil;
    NSMutableArray *keys=[NSMutableArray arrayWithObjects:t,@"keys",@(e.keyboardUsage),nil];
    uint32_t usages[232];
    unsigned count=ipbKeyboardUsages(e.keyboardState,usages);
    for(unsigned i=0;i<count;i++) [keys addObject:@(usages[i])];
    return keys;
}

static BOOL decodeAction(NSArray *a,Event *out){
    if(![a isKindOfClass:NSArray.class] || a.count<3 || a.count>234 ||
       ![a[1] isKindOfClass:NSString.class]) return NO;
    for(NSUInteger i=0;i<a.count;i++){
        if(i!=1 && (![a[i] isKindOfClass:NSNumber.class] || !isfinite([a[i] doubleValue]))) return NO;
    }
    NSString *op=a[1];
    Event e={.submit=[a[0] doubleValue]};
    if(e.submit<0 || e.submit>IMMacroMaxSeconds) return NO;
    if([op isEqual:@"down"] || [op isEqual:@"move"] || [op isEqual:@"up"]){
        if(a.count!=5 || !unit(a[2]) || !unit(a[3]) || !integerIn(a[4],-1,3)) return NO;
        e.kind=[op isEqual:@"down"]?Down:[op isEqual:@"move"]?Move:Up;
        e.x=[a[2] doubleValue]; e.y=[a[3] doubleValue];
        e.edgeQuarter=[a[4] intValue]; e.mode=e.edgeQuarter<0?Touch:BottomEdge;
    }else if([op isEqual:@"scroll"] || [op isEqual:@"wheel"] || [op isEqual:@"end"]){
        if(a.count!=13 || !integerIn(a[2],0,1) || !unit(a[3]) || !unit(a[4]) ||
           !integerIn(a[5],-127,127) || !integerIn(a[6],-127,127) ||
           fabs([a[7] doubleValue])>=32768 || fabs([a[8] doubleValue])>=32768 ||
           ![@[@0,@1,@2,@4,@8,@128] containsObject:a[9]] || ![@[@0,@1,@2,@4] containsObject:a[10]] ||
           !integerIn(a[11],0,1) || !integerIn(a[12],0,1)) return NO;
        e.mode=Scroll;
        e.kind=[op isEqual:@"scroll"]?ScrollPrecise:[op isEqual:@"wheel"]?ScrollWheel:ScrollEnd;
        e.pointerValid=[a[2] boolValue]; e.pointerX=[a[3] doubleValue]; e.pointerY=[a[4] doubleValue];
        e.scroll=(ScrollReport){[a[5] intValue],[a[6] intValue],[a[7] doubleValue],[a[8] doubleValue],
            [a[9] unsignedIntValue],[a[10] unsignedIntValue],[a[11] boolValue],[a[12] boolValue]};
        if((e.scroll.phase && e.scroll.momentum) || (e.kind==ScrollEnd && !e.scroll.ends)) return NO;
    }else if([op isEqual:@"keys"]){
        e.kind=KeyboardState;
        if(!integerIn(a[2],0,231)) return NO;
        e.keyboardUsage=[a[2] unsignedIntValue];
        for(NSUInteger i=3;i<a.count;i++){
            if(!integerIn(a[i],4,231)) return NO;
            ipbKeyboardSet(&e.keyboardState,[a[i] unsignedIntValue],true);
        }
        if(e.keyboardUsage && !ipbKeyboardHas(e.keyboardState,e.keyboardUsage)) return NO;
    }else if([op isEqual:@"keypad"]){
        if(a.count!=3 || !(integerIn(a[2],0x1e,0x28) || [a[2] isEqual:@0x2a] || [a[2] isEqual:@0x39])) return NO;
        e.kind=KeyKeyboard;
        e.keyboardUsage=[a[2] unsignedIntValue];
    }else return NO;
    *out=e;
    return YES;
}

@interface IMActionMacro ()
@property(nonatomic,copy) NSString *fileID;
@property(nonatomic,strong) NSMutableArray<NSArray *> *actions;
@end

@implementation IMActionMacro {
    double _origin;
    BOOL _includeKeys,_holdingKeys,_contact;
    InputMode _mode;
}
- (instancetype)initWithQuarter:(NSInteger)quarter includeKeys:(BOOL)keys {
    if(!(self=[super init])) return nil;
    _quarter=quarter; _includeKeys=keys; _fileID=NSUUID.UUID.UUIDString;
    _actions=[NSMutableArray array]; _interval=.5; _repetitions=1;
    return self;
}
- (NSUInteger)count { return _actions.count; }
- (double)duration { return [_actions.lastObject.firstObject doubleValue]; }
- (BOOL)complete { return self.count && !_holdingKeys && !_contact; }
- (BOOL)append:(NSArray *)action {
    Event e;
    if(!decodeAction(action,&e) || e.submit<self.duration) return NO;
    if(e.kind<=ScrollEnd){
        BOOL start=e.kind==Down || e.scroll.starts;
        if(start==_contact || (!start && _mode!=e.mode) || (start && isScroll(e.kind) && !e.pointerValid)) return NO;
        _mode=e.mode;
        _contact=!isEnd(e);
    }else{
        if(_contact) return NO;
        _holdingKeys=e.kind==KeyboardState && !ipbKeyboardEmpty(e.keyboardState);
        _containsKeys=YES;
    }
    [_actions addObject:action];
    return YES;
}
- (void)capture:(Event)e {
    if(e.kind>ScrollEnd && (!_includeKeys || (e.kind!=KeyboardState && e.kind!=KeyKeyboard))) return;
    if(e.kind==KeyboardState){
        // Menu shortcuts change modifiers before AppKit identifies the shortcut.
        // Do not save a standalone modifier stroke (including the stop shortcut).
        IPBKeyboardState nonModifiers=e.keyboardState;
        for(unsigned i=0xe0;i<=0xe7;i++) ipbKeyboardSet(&nonModifiers,i,false);
        if(ipbKeyboardEmpty(nonModifiers)){
            if(!_holdingKeys) return;
            e.keyboardState=(IPBKeyboardState){0}; e.keyboardUsage=0;
        }
    }
    if(!self.count) _origin=e.submit;
    e.submit=MIN(IMMacroMaxSeconds,MAX(self.duration,e.submit-_origin));
    // Reserve space for an outstanding contact and keyboard release.
    if(self.count>=IMMacroMaxSteps || (_full && !isEnd(e))) return;
    if(![self append:encodeAction(e)]) return;
    _full=self.count>=IMMacroMaxSteps-2 || self.duration>=IMMacroMaxSeconds;
}
- (Event)step:(NSUInteger)index {
    Event e={0};
    BOOL valid=decodeAction(_actions[index],&e);
    NSAssert(valid,@"Invalid stored macro action");
    return e;
}
- (IMActionMacro *)editableCopy {
    IMActionMacro *m=[[IMActionMacro alloc] initWithQuarter:_quarter includeKeys:_includeKeys];
    m.fileID=_fileID; m.actions=[_actions mutableCopy]; m->_containsKeys=_containsKeys;
    m.name=_name; m.shortcut=_shortcut; m.interval=_interval; m.repetitions=_repetitions;
    return m;
}
- (IMActionMacro *)replacingEvents:(const Event *)events count:(NSUInteger)count {
    if(!events || !count || count>IMMacroMaxSteps) return nil;
    IMActionMacro *m=self.editableCopy;
    [m.actions removeAllObjects];
    m->_containsKeys=NO;
    for(NSUInteger i=0;i<count;i++){
        NSArray *a=encodeAction(events[i]);
        if(!a || ![m append:a]) return nil;
    }
    return m.complete?m:nil;
}
- (NSDictionary *)propertyList {
    return @{@"version":@2,@"name":_name,@"quarter":@(_quarter),@"shortcut":@(_shortcut),
             @"repetitions":@(_repetitions),@"interval":@(_interval),@"actions":_actions};
}
+ (instancetype)decode:(NSDictionary *)d fileID:(NSString *)fileID {
    if(![d isKindOfClass:NSDictionary.class] || !integerIn(d[@"version"],1,2) ||
       ![d[@"name"] isKindOfClass:NSString.class] || ![d[@"name"] length] || [d[@"name"] length]>60 ||
       !integerIn(d[@"quarter"],0,3) || !integerIn(d[@"shortcut"],0,1<<24) ||
       !integerIn(d[@"repetitions"],0,999) || ![d[@"interval"] isKindOfClass:NSNumber.class] ||
       !([d[@"interval"] doubleValue]>=.1 && [d[@"interval"] doubleValue]<=60) ||
       ![d[@"actions"] isKindOfClass:NSArray.class] || [d[@"actions"] count]>IMMacroMaxSteps) return nil;
    IMActionMacro *m=[[self alloc] initWithQuarter:[d[@"quarter"] integerValue] includeKeys:NO];
    NSInteger shortcut=[d[@"shortcut"] integerValue];
    if([d[@"version"] integerValue]==1){
        if(shortcut>21) return nil;
        shortcut=IMShortcutFromPreset(shortcut);
    }
    if(!IMShortcutValid(shortcut)) return nil;
    m.fileID=fileID; m.name=d[@"name"]; m.shortcut=shortcut;
    m.interval=[d[@"interval"] doubleValue]; m.repetitions=[d[@"repetitions"] integerValue];
    for(NSArray *action in d[@"actions"]) if(![m append:action]) return nil;
    return m.complete?m:nil;
}
@end

@implementation IMMacroStore {
    NSURL *_directory;
}
- (instancetype)initWithRoot:(NSURL *)root device:(NSString *)identifier {
    NSUUID *device=identifier?[[NSUUID alloc] initWithUUIDString:identifier]:nil;
    if(!device || !root || !(self=[super init])) return nil;
    _directory=[root URLByAppendingPathComponent:device.UUIDString isDirectory:YES];
    return self;
}
- (NSURL *)file:(IMActionMacro *)m {
    return [[_directory URLByAppendingPathComponent:m.fileID] URLByAppendingPathExtension:@"plist"];
}
- (NSArray<IMActionMacro *> *)load {
    NSMutableArray *macros=[NSMutableArray array];
    NSArray *files=[NSFileManager.defaultManager contentsOfDirectoryAtURL:_directory
        includingPropertiesForKeys:@[NSURLFileSizeKey] options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    for(NSURL *url in files){ @autoreleasepool {
        NSString *fileID=url.URLByDeletingPathExtension.lastPathComponent;
        NSNumber *size=nil;
        if(![url.pathExtension isEqual:@"plist"] || ![[NSUUID alloc] initWithUUIDString:fileID] ||
           ![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || size.integerValue>8*1024*1024) continue;
        IMActionMacro *m=[IMActionMacro decode:[NSDictionary dictionaryWithContentsOfURL:url error:nil] fileID:fileID];
        if(m) [macros addObject:m];
    }}
    return [macros sortedArrayUsingComparator:^NSComparisonResult(IMActionMacro *a,IMActionMacro *b){
        return [a.name localizedStandardCompare:b.name];
    }];
}
- (BOOL)save:(IMActionMacro *)m {
    if(!m.complete || !m.name.length || !IMShortcutValid(m.shortcut)) return NO;
    NSFileManager *fm=NSFileManager.defaultManager;
    if(![fm createDirectoryAtURL:_directory withIntermediateDirectories:YES
         attributes:@{NSFilePosixPermissions:@0700} error:nil]) return NO;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:m.propertyList
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return data && [data writeToURL:[self file:m] options:NSDataWritingAtomic error:nil];
}
- (BOOL)remove:(IMActionMacro *)m {
    return [NSFileManager.defaultManager removeItemAtURL:[self file:m] error:nil];
}
@end
