#pragma once
#import "WindowGeometry.h"
#import <ColorSync/ColorSyncDevice.h>

// Separate keys let independent mirror processes save without replacing a
// shared dictionary. A name or a transport change does not change the key.
static inline NSString *mirrorPlacementKey(NSString *device){
    NSString *uuid=[[NSUUID alloc] initWithUUIDString:device ?: @""].UUIDString;
    return uuid ? [@"MirrorWindowFrame." stringByAppendingString:uuid] : nil;
}

static inline NSString *mirrorDisplayKey(NSScreen *screen){
    if(!screen.CGDirectDisplayID) return nil;
    CFUUIDRef uuid=CGDisplayCreateUUIDFromDisplayID(screen.CGDirectDisplayID);
    if(!uuid) return nil;
    NSString *key=CFBridgingRelease(CFUUIDCreateString(NULL,uuid));
    CFRelease(uuid);
    return key;
}

static inline NSRect mirrorReadRect(id value){
    if(![value isKindOfClass:NSString.class]) return NSZeroRect;
    NSRect r=NSRectFromString(value);
    if(!isfinite(r.origin.x) || !isfinite(r.origin.y) || !isfinite(r.size.width) ||
       !isfinite(r.size.height) || r.size.width<1 || r.size.height<1) return NSZeroRect;
    return r;
}

// Preserve the previous top left relative to the display, even when displays
// have been rearranged. Keep the device scale across a change of orientation.
static inline NSRect mirrorRestoredFrame(NSRect prior,NSRect oldScreen,NSRect display,
                                         NSRect visible,NSSize ratio){
    if(NSIsEmptyRect(prior) || ratio.width<=0 || ratio.height<=0) return NSZeroRect;
    CGFloat x=NSMinX(prior),top=NSMaxY(prior);
    if(!NSIsEmptyRect(oldScreen)){
        x+=NSMinX(display)-NSMinX(oldScreen);
        top+=NSMaxY(display)-NSMaxY(oldScreen);
    }
    NSSize size=prior.size;
    if((size.width>size.height)!=(ratio.width>ratio.height))
        size=NSMakeSize(size.height,size.width);
    size=mirrorLimitSize(mirrorAspectSize(size,ratio),visible);
    return mirrorWindowFrame(NSMakeRect(x,top-size.height,size.width,size.height),visible);
}

static inline NSDictionary *mirrorPlacement(NSWindow *window){
    NSScreen *screen=window.screen;
    if(!screen || !window.isVisible || window.isMiniaturized ||
       (window.styleMask&NSWindowStyleMaskFullScreen) || NSIsEmptyRect(window.frame)) return nil;
    return @{@"frame":NSStringFromRect(window.frame),@"display":mirrorDisplayKey(screen) ?: @"",
             @"screen":NSStringFromRect(screen.frame)};
}

static inline NSRect mirrorRestorePlacement(NSDictionary *record,NSSize ratio){
    NSRect prior=mirrorReadRect(record[@"frame"]);
    if(NSIsEmptyRect(prior)) return NSZeroRect;
    NSScreen *matching=nil,*atPoint=nil;
    NSPoint center=NSMakePoint(NSMidX(prior),NSMidY(prior));
    for(NSScreen *screen in NSScreen.screens){
        if([mirrorDisplayKey(screen) isEqual:record[@"display"]]){ matching=screen; break; }
        if(NSPointInRect(center,screen.frame)) atPoint=screen;
    }
    NSScreen *screen=matching ?: atPoint ?: NSScreen.mainScreen;
    if(!screen) return NSZeroRect;
    return mirrorRestoredFrame(prior,mirrorReadRect(record[@"screen"]),screen.frame,screen.visibleFrame,ratio);
}
