// An isolated library, no AppKit windows or connected devices.
#import "../Engine/Input/ActionMacro.h"
#import "../Engine/Input/MacroShortcut.h"
#include <assert.h>

static IMActionMacro *tap(NSString *name){
    IMActionMacro *macro=[[IMActionMacro alloc] initWithQuarter:1 includeKeys:NO];
    macro.name=name;
    [macro capture:(Event){.kind=Down,.x=.1,.y=.5,.submit=10}];
    [macro capture:(Event){.kind=Up,.x=.3,.y=.7,.submit=10.5}];
    assert(macro.enabled && !macro.groupID && macro.jitterRadius==0);
    return macro;
}

static void checkMigration(IMMacroStore *store,NSURL *directory){
    NSURL *file=[[directory URLByAppendingPathComponent:NSUUID.UUID.UUIDString] URLByAppendingPathExtension:@"plist"];
    for(NSInteger version=1;version<=2;version++){
        NSInteger shortcut=version==1?13:IMShortcut(0,NSEventModifierFlagShift);
        NSDictionary *legacy=@{@"version":@(version),@"name":@"Old",@"quarter":@1,@"shortcut":@(shortcut),
            @"interval":@.25,@"repetitions":@0,@"actions":@[@[@0,@"down",@.2,@.5,@(-1)],@[@.5,@"up",@.3,@.7,@(-1)]]};
        assert([legacy writeToURL:file error:nil]);
        IMActionMacro *m=store.load.firstObject;
        assert([store canPlay:m] && !m.groupID && m.jitterRadius==0);
        assert(m.shortcut==(version==1?IMShortcutFromPreset(13):shortcut));
        assert([[NSDictionary dictionaryWithContentsOfURL:file error:nil] isEqual:legacy]);
        m.jitterRadius=4.25; m.enabled=NO;
        assert([store save:m] && store.load.count==1);
        IMActionMacro *updated=store.load.firstObject;
        assert(!updated.enabled && ![store canPlay:updated] && updated.jitterRadius==4.25);
        assert(updated.shortcut==m.shortcut && updated.quarter==1 && updated.repetitions==0);
        assert(updated.interval==.25 && updated.count==2 && [updated step:1].submit==.5);
        assert([updated step:0].x==.2 && [updated step:1].y==.7);
        assert([store remove:updated]);
    }
}

static void checkGroups(NSURL *root,NSString *device,IMMacroStore *store){
    IMMacroGroup *group=[store createGroup:@"  A  "],*other=[store createGroup:@"B"];
    assert(group.enabled && [group.name isEqual:@"A"] && [store groupForID:group.identifier]==group);
    assert(![store createGroup:@"a"] && ![store createGroup:@"\n "] && ![store renameGroup:group name:@"B"]);
    assert([store renameGroup:group name:@"Game"] && [group.name isEqual:@"Game"]);
    IMActionMacro *m=tap(@"1"),*off=tap(@"2"),*separate=tap(@"3"),*loose=tap(@"4");
    m.groupID=off.groupID=group.identifier; separate.groupID=other.identifier;
    m.shortcut=IMShortcut(123,0); m.jitterRadius=IMMacroMaxJitterRadius; off.enabled=NO;
    Event steps[]={[m step:0],[m step:1]};
    IMActionMacro *edited=[m.editableCopy replacingEvents:steps count:2];
    assert([edited.groupID isEqual:group.identifier] && edited.enabled && edited.jitterRadius==IMMacroMaxJitterRadius);
    assert([store save:edited] && [store save:off] && [store save:separate] && [store save:loose]);
    assert([store canPlay:edited] && ![store canPlay:off]);
    assert([store setGroup:group enabled:NO] && !group.enabled && ![store canPlay:edited]);
    assert([store canPlay:loose] && [store canPlay:separate]);
    assert([store updateEnabled:NO] && ![store canPlay:loose] && ![store canPlay:separate]);
    IMMacroStore *isolated=[[IMMacroStore alloc] initWithRoot:root device:NSUUID.UUID.UUIDString];
    assert(isolated.enabled && !isolated.groups.count && !isolated.load.count && ![isolated save:edited]);
    IMMacroStore *again=[[IMMacroStore alloc] initWithRoot:root device:device];
    IMMacroGroup *saved=[again groupForID:group.identifier];
    assert(!again.enabled && again.groups.count==2 && [saved.name isEqual:@"Game"] && !saved.enabled);
    NSArray<IMActionMacro *> *list=again.load;
    assert(list.count==4 && list[0].enabled && !list[1].enabled && list[0].shortcut==m.shortcut);
    assert([again updateEnabled:YES] && [again canPlay:list[2]] && ![again canPlay:list[0]]);
    assert([again setGroup:saved enabled:YES] && [again canPlay:list[0]] && ![again canPlay:list[1]]);
    assert([again removeGroup:saved] && ![again removeGroup:saved] && ![again groupForID:saved.identifier]);
    assert([again createGroup:@"Game"]);
    IMMacroStore *reopened=[[IMMacroStore alloc] initWithRoot:root device:device];
    list=reopened.load;
    assert(list.count==4 && !list[0].groupID && !list[1].groupID && [list[2].groupID isEqual:other.identifier]);
    assert([reopened canPlay:list[0]] && ![reopened canPlay:list[1]] && list[0].shortcut==m.shortcut);
    assert(list[0].jitterRadius==m.jitterRadius && [list[0] step:0].x==.1 && [list[0] step:1].y==.7);
}

static void checkValidation(NSURL *root,NSString *device,NSURL *directory){
    IMMacroStore *store=[[IMMacroStore alloc] initWithRoot:root device:device];
    IMActionMacro *m=store.load.firstObject.editableCopy;
    m.jitterRadius=NAN; assert(![store save:m]);
    m.jitterRadius=-1; assert(![store save:m]);
    m.jitterRadius=IMMacroMaxJitterRadius+1; assert(![store save:m]);
    m.jitterRadius=1; m.groupID=NSUUID.UUID.UUIDString; assert(![store save:m]);
    assert(store.load.firstObject.jitterRadius==IMMacroMaxJitterRadius);
    NSURL *index=[directory URLByAppendingPathComponent:@"library.plist"];
    // Replace the test index with a directory so an atomic file replacement
    // fails even when tests run as a privileged local user.
    NSFileManager *fm=NSFileManager.defaultManager;
    assert([fm removeItemAtURL:index error:nil]);
    assert([fm createDirectoryAtURL:index withIntermediateDirectories:NO attributes:nil error:nil]);
    IMMacroGroup *group=store.groups.firstObject;
    NSString *oldName=group.name;
    assert(![store renameGroup:group name:@"Changed"] && [group.name isEqual:oldName]);
    assert(![store setGroup:group enabled:NO] && group.enabled);
    assert(![store updateEnabled:NO] && store.enabled);
    assert(![store removeGroup:group] && [store groupForID:group.identifier]==group);
    assert([fm removeItemAtURL:index error:nil]);
    NSDictionary *future=@{@"version":@100,@"enabled":@YES,@"groups":@[]};
    assert([future writeToURL:index error:nil]);
    IMMacroStore *invalid=[[IMMacroStore alloc] initWithRoot:root device:device];
    assert(!invalid.enabled && ![invalid updateEnabled:YES] && ![invalid canPlay:invalid.load.firstObject]);
    assert([[NSDictionary dictionaryWithContentsOfURL:index error:nil] isEqual:future]);
}

int main(void){ @autoreleasepool {
    NSString *device=NSUUID.UUID.UUIDString;
    NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    NSURL *directory=[root URLByAppendingPathComponent:device isDirectory:YES];
    IMMacroStore *store=[[IMMacroStore alloc] initWithRoot:root device:device];
    assert(store.enabled && !store.load.count && !store.groups.count);
    assert([NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil]);
    checkMigration(store,directory);
    checkGroups(root,device,store);
    checkValidation(root,device,directory);
    assert([NSFileManager.defaultManager removeItemAtURL:root error:nil]);
    puts("Macro groups: migration, device isolation, three switches, jitter, edits, removal and validation passed");
    return 0;
}}
