#import "../Engine/Input/MacroOffset.h"
#include <assert.h>

static const CGSize screen={390,844};

static IMActionMacro *path(int q,const CGPoint *points,NSUInteger count,double radius){
    IMActionMacro *macro=[[IMActionMacro alloc] initWithQuarter:q includeKeys:NO];
    macro.jitterRadius=radius;
    for(NSUInteger i=0;i<count;i++){
        CGPoint p=ipbRotateUnit(points[i],-q);
        [macro capture:(Event){.kind=!i?Down:i==count-1?Up:Move,.x=p.x,.y=p.y,.submit=.1*i}];
    }
    assert(macro.complete && macro.count==count);
    return macro;
}

static void checkBounds(int q){
    // The tightest constraints occur on interior samples, even if playback
    // eventually drops a redundant move. All samples must translate together.
    CGPoint p[]={{.45,.5},{.001,.97999},{.998,.002},{.8,.4}};
    IMActionMacro *m=path(q,p,4,100);
    for(unsigned trial=0;trial<256;trial++){
        CGPoint offset={0},translation={0};
        for(unsigned i=0;i<4;i++){
            Event raw=[m step:i];
            raw.submit=123+i; raw.generation=11; raw.gesture=17; raw.fromMacro=YES;
            Event e=IMMacroOffsetEvent(m,i,raw,screen,&offset);
            if(!i) translation=offset;
            assert(e.kind==raw.kind && e.mode==raw.mode && raw.submit==e.submit);
            assert(e.generation==11 && e.gesture==17 && e.fromMacro);
            assert(e.x==raw.x+translation.x && e.y==raw.y+translation.y);
            CGPoint display=ipbRotateUnit(CGPointMake(e.x,e.y),q);
            assert(display.x>=0 && display.x<=1 && display.y>=0 && display.y<1-BottomEdgeFraction);
            assert([m step:i].x==raw.x && [m step:i].y==raw.y);
        }
        assert(CGPointEqualToPoint(offset,CGPointZero));
    }
    CGPoint across[]={{0,.3},{1,.6},{.2,1}};
    m=path(q,across,3,100);
    CGPoint offset={0};
    for(unsigned i=0;i<3;i++){
        Event e=IMMacroOffsetEvent(m,i,[m step:i],screen,&offset);
        CGPoint display=ipbRotateUnit(CGPointMake(e.x,e.y),q);
        assert(fabs(display.x-across[i].x)<1e-12 && display.y>=0 && display.y<=across[i].y+1e-12);
    }
}

static void checkSampling(void){
    CGPoint center[]={{.5,.5},{.5,.5}};
    IMActionMacro *m=path(0,center,2,8.5);
    double sumX=0,sumY=0,sumSquared=0;
    const unsigned count=4096;
    CGPoint offset={0};
    for(unsigned i=0;i<count;i++){
        Event down=IMMacroOffsetEvent(m,0,[m step:0],screen,&offset);
        Event up=IMMacroOffsetEvent(m,1,[m step:1],screen,&offset);
        assert(down.x==up.x && down.y==up.y);
        double x=(down.x-.5)*screen.width/m.jitterRadius,y=(down.y-.5)*screen.height/m.jitterRadius;
        assert(hypot(x,y)<=1+1e-12);
        sumX+=x; sumY+=y; sumSquared+=x*x+y*y;
    }
    // A uniform disk has mean squared radius 1/2. Wide tolerances also
    // distinguish a permanently zero offset or a fixed-length translation.
    assert(fabs(sumX/count)<.1 && fabs(sumY/count)<.1 && fabs(sumSquared/count-.5)<.1);
}

static void checkSkipped(void){
    CGPoint p[]={{.2,.5},{.2,.5}};
    IMActionMacro *m=path(0,p,2,0);
    CGPoint offset={.2,.3};
    Event down=[m step:0];
    Event e=IMMacroOffsetEvent(m,0,down,screen,&offset);
    assert(e.x==down.x && e.y==down.y && CGPointEqualToPoint(offset,CGPointZero));
    m.jitterRadius=20;
    e=IMMacroOffsetEvent(m,0,down,CGSizeZero,&offset);
    assert(e.x==down.x && e.y==down.y);
    down.mode=BottomEdge; down.edgeQuarter=0; down.y=.99;
    offset=CGPointMake(.05,.05);
    e=IMMacroOffsetEvent(m,0,down,screen,&offset);
    assert(e.mode==BottomEdge && e.x==down.x && e.y==down.y && CGPointEqualToPoint(offset,CGPointZero));
    for(Kind kind=ScrollPrecise;kind<=KeyboardState;kind++){
        Event other={.kind=kind,.x=.1,.y=.2,.pointerX=.3,.pointerY=.4,.keyboardUsage=8};
        offset=CGPointMake(.1,.1);
        e=IMMacroOffsetEvent(m,0,other,screen,&offset);
        assert(e.kind==other.kind && e.x==other.x && e.y==other.y && e.keyboardUsage==8);
        assert(e.pointerX==other.pointerX && e.pointerY==other.pointerY);
    }
}

int main(void){ @autoreleasepool {
    for(int q=0;q<4;q++){
        CGSize expected=q&1?CGSizeMake(844,390):screen;
        assert(CGSizeEqualToSize(IMMacroScreenSize(CGSizeMake(1170,2532),3,q),expected));
        assert(CGSizeEqualToSize(IMMacroScreenSize(CGSizeMake(2532,1170),3,q),expected));
        checkBounds(q);
    }
    assert(CGSizeEqualToSize(IMMacroScreenSize(screen,0,0),CGSizeZero));
    assert(CGSizeEqualToSize(IMMacroScreenSize(CGSizeMake(NAN,844),2,1),CGSizeZero));
    checkSampling();
    checkSkipped();
    puts("Macro offsets: point scale, all orientations, disk sampling, rigid drag, edges and exclusions passed");
    return 0;
}}
