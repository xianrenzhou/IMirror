// Offline only. No mirror session, input queue, windows or device handles.
#import <assert.h>
#import "../Engine/Input/MacroStep.h"
#import "../Engine/UI/DisplayGeometry.h"

static void checkPoint(CGPoint a,CGPoint b){
    assert(hypot(a.x-b.x,a.y-b.y)<1e-9);
}
static void checkVirtual(int q,NSURL *root){
    IMActionMacro *empty=[[IMActionMacro alloc] initWithQuarter:q includeKeys:NO];
    empty.name=@"Offline";
    IMMacroStep *tap=[IMMacroStep tapAt:CGPointMake(.15,.45)];
    IMMacroStep *hold=[IMMacroStep longPressAt:CGPointMake(.9,.35)];
    IMMacroStep *drag=[IMMacroStep dragFrom:CGPointMake(.25,.99) to:CGPointMake(.75,.1)];
    IMMacroStep *key=[IMMacroStep keyAtUsage:0x2c modifiers:0x22];
    assert(tap.count==2 && hold.count==2 && tap.duration==.08 && hold.duration>=.5);
    assert(key.originalKey==IMShortcut(49,NSEventModifierFlagShift) && !key.displayPath.count);
    tap.delay=.2; hold.delay=.1; drag.delay=.3; key.delay=.4;
    hold.start=CGPointMake(.2,.5); hold.duration=1;
    NSUInteger initialCount=drag.count;
    drag.duration=.5;
    assert(drag.count>initialCount && drag.count>3);
    IMMacroStep *preview=drag.copy;
    preview.end=CGPointMake(.4,.5);
    checkPoint(preview.displayPath.lastObject.pointValue,preview.end);
    checkPoint(drag.displayPath.lastObject.pointValue,CGPointMake(.75,.1));
    IMActionMacro *m=[IMMacroStep apply:@[tap,hold,drag,key] toMacro:empty];
    assert(!empty.count && m.complete && m.count==drag.count+6 && m.containsKeys);
    assert(fabs(m.duration-2.66)<1e-9);
    assert([m step:0].submit==.2 && [m step:1].kind==Up);
    for(NSUInteger i=0;i<drag.count;i++){
        Event e=[m step:i+4];
        assert(e.kind==(i==0?Down:i==drag.count-1?Up:Move));
        assert(e.mode==BottomEdge && e.edgeQuarter==((-q)&3));
        double t=(e.submit-1.68)/.5;
        checkPoint(ipbRotateUnit(CGPointMake(e.x,e.y),q),CGPointMake(.25+t*.5,.99-t*.89));
    }
    assert([m step:m.count-4].submit==[m step:m.count-3].submit);
    IPBKeyboardState pressed=[m step:m.count-2].keyboardState;
    assert(ipbKeyboardHas(pressed,0x2c) && ipbKeyboardHas(pressed,0xe1) && ipbKeyboardHas(pressed,0xe5));
    assert(ipbKeyboardEmpty([m step:m.count-1].keyboardState));
    IMMacroStore *store=[[IMMacroStore alloc] initWithRoot:root device:NSUUID.UUID.UUIDString];
    assert([store save:m]);
    NSArray<IMMacroStep *> *loaded=[IMMacroStep stepsForMacro:store.load.firstObject];
    assert(loaded.count==4 && loaded[0].kind==IMTap && loaded[1].duration>=.5 && loaded[2].kind==IMDrag);
    checkPoint(loaded[0].start,tap.start);
    checkPoint(loaded[1].start,hold.start);
    checkPoint(loaded[1].end,hold.start);
    checkPoint(loaded[2].start,drag.start);
    checkPoint(loaded[2].end,drag.end);
    assert(loaded[3].originalKey==key.originalKey && loaded[2].count==drag.count);
    loaded[3].replacementKey=IMShortcut(0,0);
    IMActionMacro *second=[IMMacroStep apply:loaded toMacro:m];
    assert(second.complete && second.count==m.count);
    assert(ipbKeyboardHas([second step:second.count-2].keyboardState,4));
}

static void checkRecorded(){
    IMActionMacro *m=[[IMActionMacro alloc] initWithQuarter:1 includeKeys:NO];
    [m capture:(Event){.kind=Down,.x=.75,.y=.3,.submit=5}];
    [m capture:(Event){.kind=Move,.x=.25,.y=.6,.submit=5.125}];
    [m capture:(Event){.kind=Move,.x=.45,.y=.75,.submit=5.375}];
    [m capture:(Event){.kind=Up,.x=.45,.y=.75,.submit=5.5}];
    IMMacroStep *step=[IMMacroStep stepsForMacro:m].firstObject;
    IMMacroStep *copy=step.copy;
    copy.start=CGPointMake(.2,.35); copy.end=CGPointMake(.85,.45); copy.duration=1; copy.delay=.5;
    checkPoint(step.displayPath[1].pointValue,CGPointMake(.6,.75));
    checkPoint(copy.displayPath[1].pointValue,CGPointMake(.55,.8));
    IMActionMacro *edited=[IMMacroStep apply:@[copy] toMacro:m];
    assert(edited.count==m.count && [edited step:1].submit==.75 && [edited step:2].submit==1.25);
    for(NSUInteger i=0;i<edited.count;i++){
        Event e=[edited step:i];
        checkPoint(copy.displayPath[i].pointValue,ipbRotateUnit(CGPointMake(e.x,e.y),1));
    }
}

static void checkBounds(){
    IMActionMacro *m=[[IMActionMacro alloc] initWithQuarter:0 includeKeys:NO];
    IMMacroStep *drag=[IMMacroStep dragFrom:CGPointZero to:CGPointMake(1,1)];
    drag.duration=0;
    assert([IMMacroStep apply:@[drag] toMacro:m].count==3);
    drag.duration=NAN;
    assert(![IMMacroStep apply:@[drag] toMacro:m]);
    drag.duration=IMMacroMaxSeconds;
    assert(drag.count<=IMMacroMaxSteps);
    NSArray *overLimit=@[drag,IMMacroStep.tap];
    assert(![IMMacroStep apply:overLimit toMacro:m]);
    drag.duration=.2; drag.end=CGPointMake(-.01,.5);
    assert(![IMMacroStep apply:@[drag] toMacro:m]);
    assert(![IMMacroStep keyAtUsage:3 modifiers:0] && ![IMMacroStep keyAtUsage:0xe8 modifiers:0]);
    IMMacroStep *shift=[IMMacroStep keyAtUsage:0xe5 modifiers:0];
    assert(shift.originalKey==IMShortcut(60,0));
    IMActionMacro *keys=[IMMacroStep apply:@[shift] toMacro:m];
    assert([IMMacroStep stepsForMacro:keys].firstObject.originalKey==shift.originalKey);
}

int main(void){ @autoreleasepool {
    NSURL *root=[NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    for(int q=0;q<4;q++) checkVirtual(q,root);
    assert([NSFileManager.defaultManager removeItemAtURL:root error:nil]);
    checkRecorded();
    checkBounds();
    puts("Virtual gestures, chords, rotation, storage, resampled timings and curved previews passed");
    return 0;
}}
