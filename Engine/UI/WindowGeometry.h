#pragma once
#import <AppKit/AppKit.h>

// Full-size content windows use the same dimensions for frame and video.
// Reserve the bar when computing the desktop work area, even while hidden.
static const CGFloat barHeight=42,barGap=6,barRevealDepth=52;
static const CGFloat mirrorDeviceTopInset=7;
static inline NSRect mirrorWorkArea(NSRect visible){
    visible.size.height=MAX(1,floor(visible.size.height-barHeight-barGap-2));
    return visible;
}

// A restored frame and the first video frame must agree on rounding. Asking
// AppKit for a fractional width can add a point to an already fitted window.
static inline NSSize mirrorAspectSize(NSSize size,NSSize ratio){
    CGFloat width=round(size.height*ratio.width/ratio.height);
    if(fabs(width-size.width)>1) size.width=width;
    return size;
}

static inline NSSize mirrorLimitSize(NSSize size,NSRect visible){
    NSSize limit=mirrorWorkArea(visible).size;
    if(size.width<=0 || size.height<=0) return size;
    CGFloat scale=MIN(limit.width/size.width,limit.height/size.height);
    if(scale>=1) return size;
    return NSMakeSize(round(size.width*scale),round(size.height*scale));
}

// The pointer selects the destination display before clamping. Keep the
// parent fully inside it so the child bar never needs to fight its motion.
static inline NSRect mirrorWindowFrame(NSRect frame,NSRect visible){
    NSRect work=mirrorWorkArea(visible);
    NSSize size=mirrorLimitSize(frame.size,visible);
    if(!NSEqualSizes(size,frame.size)){
        frame.origin.x=round(NSMidX(frame)-size.width/2);
        frame.origin.y=NSMaxY(frame)-size.height;
        frame.size=size;
    }
    frame.origin.x=MAX(NSMinX(work),MIN(frame.origin.x,NSMaxX(work)-size.width));
    frame.origin.y=MAX(NSMinY(work),MIN(frame.origin.y,NSMaxY(work)-size.height));
    return frame;
}

// The panel moves with its parent. Use a fixed screen-space grab point, not
// deltas relative to that moving panel or the last clamped frame.
static inline NSPoint mirrorBarGrab(NSRect frame,NSPoint cursor){
    return NSMakePoint(cursor.x-NSMidX(frame),cursor.y-NSMaxY(frame));
}

static inline NSRect mirrorDraggedFrame(NSSize size,NSPoint grab,NSPoint cursor,NSRect visible){
    NSRect proposed=NSMakeRect(round(cursor.x-grab.x-size.width/2),
                               round(cursor.y-grab.y-size.height),size.width,size.height);
    return mirrorWindowFrame(proposed,visible);
}

static inline NSRect mirrorBarFrame(NSRect parent,NSRect visible){
    CGFloat width=MIN(MIN(parent.size.width,620),visible.size.width);
    CGFloat x=MIN(MAX(NSMinX(visible),round(NSMidX(parent)-width/2)),NSMaxX(visible)-width);
    CGFloat y=NSMaxY(parent)+barGap;
    return NSMakeRect(x,MAX(NSMinY(visible),y),width,barHeight);
}
