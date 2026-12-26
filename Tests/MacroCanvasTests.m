#import "../Engine/UI/MacroCanvas.inc"
#include <assert.h>

// Dispatch synthetic events directly to an offscreen canvas. No device session,
// input sender, global events, real screen capture or persistent state.
static NSEvent *mouse(IMMacroCanvas *view,NSEventType type,NSPoint unit,NSEventModifierFlags flags){
    NSRect r=view.screenRect;
    CGPoint p=NSMakePoint(NSMinX(r)+unit.x*NSWidth(r),NSMinY(r)+unit.y*NSHeight(r));
    return [NSEvent mouseEventWithType:type location:[view convertPoint:p toView:nil]
        modifierFlags:flags timestamp:0 windowNumber:view.window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
}
static BOOL near(NSPoint a,double x,double y){ return hypot(a.x-x,a.y-y)<1e-5; }
static void paint(IMMacroCanvas *view){
    NSImage *render=[[NSImage alloc] initWithSize:view.bounds.size];
    [render lockFocusFlipped:YES];
    [view drawRect:view.bounds];
    [render unlockFocus];
}
int main(void){ @autoreleasepool {
    [NSApplication sharedApplication];
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,430,380)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    IMMacroCanvas *view=[[IMMacroCanvas alloc] initWithFrame:NSMakeRect(20,30,380,330)];
    [window.contentView addSubview:view];
    assert(view.isFlipped && view.enabled && !view.mouseDownCanMoveWindow);
    view.screenSize=CGSizeMake(1133,744);
    NSRect r=view.screenRect;
    assert(NSContainsRect(view.bounds,r) && fabs(NSWidth(r)/NSHeight(r)-1133./744)<1e-6);
    __block int inserts=0,edits=0,selections=0;
    __block NSInteger selected=-1;
    __block CGPoint start,end;
    __block BOOL drag=NO;
    view.onInsert=^(CGPoint a,CGPoint b,BOOL moved){ inserts++; start=a; end=b; drag=moved; };
    view.onSelect=^(NSInteger i){ selections++; selected=i; };
    view.onEdit=^(NSInteger i,CGPoint a,CGPoint b){ edits++; start=a; end=b; selected=i; };

    NSPoint a=NSMakePoint(.16,.22),b=NSMakePoint(.75,.72);
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,a,0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,NSMakePoint(.161,.221),0)];
    assert(inserts==1 && !drag && near(start,.16,.22) && NSEqualPoints(start,end));
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,a,0)];
    [view mouseDragged:mouse(view,NSEventTypeLeftMouseDragged,b,0)];
    paint(view);
    assert(inserts==1);
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,b,0)];
    assert(inserts==2 && drag && near(start,.16,.22) && near(end,.75,.72));

    IMMacroStep *swipe=[IMMacroStep dragFrom:a to:b];
    view.steps=@[IMMacroStep.tap,swipe];
    view.selectedIndex=0;
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,a,0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,a,0)];
    assert(selections==1 && selected==1 && !edits);
    view.selectedIndex=1; view.jitterRadius=55;
    NSPoint outside=NSMakePoint(1.2,-.2);
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,b,0)];
    [view mouseDragged:mouse(view,NSEventTypeLeftMouseDragged,outside,0)];
    paint(view);
    assert(!edits && NSEqualPoints(swipe.end,b));
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,outside,0)];
    assert(edits==1 && selected==1 && NSEqualPoints(start,a) && near(end,1,0));
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,NSMakePoint(.17,.23),0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,NSMakePoint(.25,.32),0)];
    assert(edits==2 && near(start,.24,.31) && NSEqualPoints(end,b));
    assert(NSEqualPoints(swipe.start,a) && NSEqualPoints(swipe.end,b));

    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,a,NSEventModifierFlagOption)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,a,NSEventModifierFlagOption)];
    assert(inserts==3 && !drag && near(start,.16,.22));
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,outside,0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,b,0)];
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,a,0)];
    view.enabled=NO;
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,b,0)];
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,a,0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,a,0)];
    view.enabled=YES;
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,b,0)];
    view.steps=@[];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,a,0)];
    assert(inserts==3 && selections==1 && edits==2);

    view.selectedIndex=-1;
    view.screenSize=CGSizeMake(390,844);
    assert(fabs(NSWidth(view.screenRect)/NSHeight(view.screenRect)-390./844)<1e-6);
    view.backgroundImage=[NSImage imageWithSize:view.screenSize flipped:YES drawingHandler:^BOOL(NSRect r){
        [NSColor.blueColor setFill]; NSRectFill(r); return YES;
    }];
    paint(view);
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,b,0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,b,0)];
    assert(inserts==4 && !drag && near(start,.75,.72));

    // With dense recordings only the selected gesture shows both handles.
    // Hidden endpoints cannot intercept new taps in the empty area.
    NSMutableArray *many=[NSMutableArray arrayWithObject:swipe];
    for(int i=0;i<100;i++) [many addObject:IMMacroStep.tap];
    view.steps=many; view.selectedIndex=21;
    paint(view);
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,b,0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,b,0)];
    assert(inserts==5 && near(start,.75,.72));
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,NSMakePoint(.5,.5),0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,NSMakePoint(.5,.5),0)];
    assert(selected==21 && selections==2);
    view.selectedIndex=0;
    [view mouseDown:mouse(view,NSEventTypeLeftMouseDown,b,0)];
    [view mouseUp:mouse(view,NSEventTypeLeftMouseUp,b,0)];
    assert(selected==0 && selections==3);
    puts("Virtual screen: orientation, insertion, selection, endpoint edits and cancellation passed");
    return 0;
}}
