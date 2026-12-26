#pragma once
#import "ActionMacro.h"
#import "../UI/DisplayGeometry.h"
#include <stdlib.h>

static inline CGSize IMMacroScreenSize(CGSize nativeSize,double pointScale,NSInteger quarter){
    if(!(pointScale>0)) return CGSizeZero;
    double w=nativeSize.width/pointScale,h=nativeSize.height/pointScale;
    if(!isfinite(w) || !isfinite(h) || w<=0 || h<=0) return CGSizeZero;
    return (quarter&1)?CGSizeMake(fmax(w,h),fmin(w,h)):CGSizeMake(fmin(w,h),fmax(w,h));
}

// Events use the portrait digitizer's normalized coordinates. Sample once
// per contact, before any redundant Move events are skipped by playback.
static inline Event IMMacroOffsetEvent(IMActionMacro *macro,NSUInteger cursor,Event e,
                                      CGSize portraitPoints,CGPoint *offset){
    if(!offset || e.kind>Up) return e;
    if(e.kind==Down) *offset=CGPointZero;
    if(e.mode!=Touch || !(macro.jitterRadius>0)) return e;
    if(e.kind==Down){
        double w=portraitPoints.width,h=portraitPoints.height,r=macro.jitterRadius;
        if(!(w>0 && h>0) || !isfinite(w) || !isfinite(h) || r>IMMacroMaxJitterRadius) return e;
        double minX=e.x,maxX=e.x,minY=e.y,maxY=e.y;
        NSUInteger count=macro.count;
        if(cursor>=count) return e;
        for(;;){
            if(++cursor>=count) return e;
            Event next=[macro step:cursor];
            if(next.mode!=Touch || (next.kind!=Move && next.kind!=Up)) return e;
            minX=fmin(minX,next.x); maxX=fmax(maxX,next.x);
            minY=fmin(minY,next.y); maxY=fmax(maxY,next.y);
            if(next.kind==Up) break;
        }
        // A single translation must fit the entire path. Keep clear of the
        // interface's home gesture strip. An existing drag ending inside the
        // strip may move away from it, never further into it.
        double x0=fmax(-r/w,-minX),x1=fmin(r/w,1-maxX);
        double y0=fmax(-r/h,-minY),y1=fmin(r/h,1-maxY);
        double edge=BottomEdgeFraction+1e-9;
        switch(macro.quarter&3){
            case 0: y1=fmin(y1,fmax(0,1-edge-maxY)); break;
            case 1: x0=fmax(x0,fmin(0,edge-minX)); break;
            case 2: y0=fmax(y0,fmin(0,edge-minY)); break;
            case 3: x1=fmin(x1,fmax(0,1-edge-maxX)); break;
        }
        // Uniform over the allowed intersection of the rectangle and disk,
        // including corners and narrow paths. No clipping of individual moves.
        for(unsigned attempt=0;attempt<24;attempt++){
            double dx=x0+(x1-x0)*(arc4random()*0x1p-32);
            double dy=y0+(y1-y0)*(arc4random()*0x1p-32);
            if(hypot(dx*w,dy*h)>r) continue;
            *offset=CGPointMake(dx,dy);
            break;
        }
    }
    e.x+=offset->x; e.y+=offset->y;
    if(e.kind==Up) *offset=CGPointZero;
    return e;
}
