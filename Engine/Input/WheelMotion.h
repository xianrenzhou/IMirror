#ifndef MIRROR_WHEEL_MOTION_H
#define MIRROR_WHEEL_MOTION_H
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdbool.h>

// Convert a phase-less wheel burst into bounded trackpad deltas. At 60 Hz,
// at most ten more steps can be pending, even after a very large impulse.
typedef struct {
    CGPoint remaining;
    CGPoint pointer;
    double endAfter;
    bool started;
} WheelMotion;

static inline bool wheelAccumulate(WheelMotion *w,CGPoint cursor,CGSize size,double dx,double dy,double t){
    if(size.width<=0 || size.height<=0) return false;
    double dist=hypot(dx/size.width,dy/size.height);
    if(!isfinite(dist) || dist<.00001) return false;
    double scale=-fmin(.34,fmax(.007,dist))/dist;
    if(dx*w->remaining.x+dy*w->remaining.y>0) w->remaining=CGPointZero;
    CGPoint d=CGPointMake(w->remaining.x+dx*scale,w->remaining.y+dy*scale);
    double limit=fmin(1.,320./fmax(.01,hypot(d.x,d.y)));
    w->remaining=CGPointMake(d.x*limit,d.y*limit);
    w->endAfter=t+.130;
    w->pointer=cursor;
    return true;
}

static inline unsigned wheelStep(WheelMotion *w,CGPoint *out){
    double length=hypot(w->remaining.x,w->remaining.y);
    if(length<.01) return 0;
    double part=fmin(1.,32./length);
    *out=CGPointMake(w->remaining.x*part,w->remaining.y*part);
    w->remaining.x-=out->x; w->remaining.y-=out->y;
    bool first=!w->started;
    w->started=true;
    return first?1:2;
}
#endif
