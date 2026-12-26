// Adapted from ipb 0.6.0. See LICENSE-ipb.
typedef enum { ScrollOK, ScrollStationary, ScrollUnsupported } ScrollConversion;
static int scrollRawValue(double value){
    return (int)fmax(-127,fmin(127,round(value)));
}
static ScrollConversion convertScroll(NSEvent *event,ScrollReport *out){
    *out=(ScrollReport){0};
    if((event.phase|event.momentumPhase)&NSEventPhaseStationary) return ScrollStationary;
    switch(event.phase){
        case NSEventPhaseNone: break;
        case NSEventPhaseBegan: out->phase=1; break;
        case NSEventPhaseChanged: out->phase=2; break;
        case NSEventPhaseEnded: out->phase=4; break;
        case NSEventPhaseCancelled: out->phase=8; break;
        case NSEventPhaseMayBegin: out->phase=128; break;
        default: return ScrollUnsupported; // unknown/combined phases have no supported mapping
    }
    switch(event.momentumPhase){
        case NSEventPhaseNone: break;
        case NSEventPhaseBegan: out->momentum=2; break;
        case NSEventPhaseChanged: out->momentum=1; break;
        case NSEventPhaseEnded: out->momentum=4; break;
        // Momentum cancellation has no verified HID equivalent.
        default: return ScrollUnsupported;
    }
    if(out->phase && out->momentum) return ScrollUnsupported;
    BOOL precise=event.hasPreciseScrollingDeltas;
    if(!precise && (out->phase || out->momentum)) return ScrollUnsupported;
    // Device scroll deltas have the opposite sign to AppKit.
    double x=-event.scrollingDeltaX,y=-event.scrollingDeltaY;
    // Signed 16.16 capacity; glue accepts Double and performs fixed-point encoding.
    if(!isfinite(x) || !isfinite(y) || x<-32768 || y<-32768 ||
       x>32767+65535.0/65536 || y>32767+65535.0/65536) return ScrollUnsupported;
    out->rawX=scrollRawValue(x); out->rawY=scrollRawValue(y);
    out->accelX=x; out->accelY=y;
    out->ends=out->phase==4 || out->phase==8 || out->momentum==4;
    return ScrollOK;
}

- (BOOL)mapEvent:(NSEvent*)event x:(double*)x y:(double*)y pointer:(BOOL)pointer {
    if(controlPaused() || deviceNeedsAttention() || mirror.display.updating || mirror.display.videoSize.width<=0 || mirror.display.videoSize.height<=0) return NO;
    // Stay in the view's own (flipped, points) space. Backing conversion is NOT
    // used on purpose: -convertPointToBacking:/-convertRectToBacking: map into the
    // unflipped backing store, which negates y on a flipped view (measured: view
    // y=20 near the top became backing y=-40 against a bounds origin of -1688,
    // normalising to 0.976 instead of 0.024). The scale cancels in the ratio
    // anyway, so working in points is both correct and Retina-independent.
    NSRect bounds=self.bounds;
    NSPoint point=[self convertPoint:event.locationInWindow fromView:nil];
    if(!_keypad.hidden && NSPointInRect(point,_keypad.frame)) return NO;
    NSRect content=AVMakeRectWithAspectRatioInsideRect(mirror.display.videoSize,bounds);
    if(content.size.width<=0 || content.size.height<=0 || !NSPointInRect(point,content)){
        return NO;
    }
    *x=(point.x-content.origin.x)/content.size.width;
    *y=(point.y-content.origin.y)/content.size.height; // flipped view: top-left is (0,0)
    if(!pointer){
        CGPoint native=ipbRotateUnit(CGPointMake(*x,*y),-inputRotation());
        *x=native.x; *y=native.y;
    }
    return YES;
}

// Compatibility path for devices without the wired iPad wheel profile.
- (void)wheelDrag:(NSEvent*)event time:(double)t {
    if(mirror.display.updating || (mirror.input.pointer.pressed && !mirror.input.pointer.wheelDragging)) return;
    double x,y;
    if(![self mapEvent:event x:&x y:&y pointer:YES]) return;
    NSRect rect=AVMakeRectWithAspectRatioInsideRect(mirror.display.videoSize,self.bounds);
    double dx=event.scrollingDeltaX/rect.size.width,dy=event.scrollingDeltaY/rect.size.height;
    double dist=hypot(dx,dy);
    if(!isfinite(dist) || dist<0.00001) return;
    double step=MIN(.34,MAX(mirror.input.pointer.wheelDragging?.007:.048,dist));
    dx*=step/dist; dy*=step/dist;
    if(!mirror.input.pointer.wheelDragging) {
        releaseScroll(t);
        mirror.input.pointer.origin=CGPointMake(MAX(.045,MIN(.955,x)),MAX(.045,MIN(.955,y)));
        if((mirror.input.pointer.origin.x<.09 && dx<0) || (mirror.input.pointer.origin.x>.91 && dx>0))
            mirror.input.pointer.origin.x-=copysign(.08,dx);
        if((mirror.input.pointer.origin.y<.09 && dy<0) || (mirror.input.pointer.origin.y>.91 && dy>0))
            mirror.input.pointer.origin.y-=copysign(.08,dy);
        mirror.input.pointer.target=mirror.input.pointer.position=mirror.input.pointer.origin;
        CGPoint point=ipbRotateUnit(mirror.input.pointer.origin,-inputRotation());
        mirror.input.pointer.mode=Touch; mirror.input.pointer.pressed=mirror.input.pointer.wheelDragging=YES;
        mirror.input.gesture++; mirror.input.pointer.generation=atomic_load(&mirror.input.generation);
        mirror.input.pointer.x=point.x; mirror.input.pointer.y=point.y;
        submit(Down,mirror.input.gesture,mirror.input.pointer.generation,mirror.input.pointer.x,mirror.input.pointer.y,t);
        mirror.input.pointer.timer=[NSTimer timerWithTimeInterval:1.0/90 repeats:YES block:^(NSTimer *timer){
            if(!mirror.input.pointer.wheelDragging || mirror.closing || atomic_load(&mirror.failure)) { [timer invalidate]; return; }
            double time=nowSec();
            double a=mirror.input.pointer.target.x-mirror.input.pointer.position.x,b=mirror.input.pointer.target.y-mirror.input.pointer.position.y;
            double remaining=hypot(a,b);
            if(remaining<.0001){
                if(time>=mirror.input.pointer.deadline) releaseMouse(time);
                return;
            }
            double fraction=MIN(1.,.046/remaining);
            mirror.input.pointer.position.x+=a*fraction; mirror.input.pointer.position.y+=b*fraction;
            CGPoint p=ipbRotateUnit(mirror.input.pointer.position,-inputRotation());
            mirror.input.pointer.x=p.x; mirror.input.pointer.y=p.y;
            submit(Move,mirror.input.gesture,mirror.input.pointer.generation,p.x,p.y,time);
        }];
        [[NSRunLoop mainRunLoop] addTimer:mirror.input.pointer.timer forMode:NSRunLoopCommonModes];
    }
    mirror.input.pointer.target.x=MAX(.04,MIN(.96,mirror.input.pointer.target.x+dx));
    mirror.input.pointer.target.y=MAX(.04,MIN(.96,mirror.input.pointer.target.y+dy));
    mirror.input.pointer.deadline=t+.125;
}
static void sendWheelStep(double now){
    CGPoint v;
    unsigned phase=wheelStep(&mirror.input.scroll.motion,&v);
    if(!phase){
        if(now>=mirror.input.scroll.motion.endAfter) releaseScroll(now);
        return;
    }
    ScrollReport scroll={.rawX=scrollRawValue(v.x),.rawY=scrollRawValue(v.y),
        .accelX=v.x,.accelY=v.y,.starts=phase==1,.phase=phase};
    submitEvent((Event){.kind=ScrollPrecise,.mode=Scroll,.gesture=mirror.input.scroll.gesture,
        .generation=mirror.input.scroll.generation,.submit=now,.pointerValid=YES,
        .pointerX=mirror.input.scroll.motion.pointer.x,.pointerY=mirror.input.scroll.motion.pointer.y,.scroll=scroll},nil);
}
- (void)phasedWheel:(NSEvent*)event time:(double)t {
    if(mirror.display.updating || mirror.input.pointer.pressed) return;
    double x,y;
    if(![self mapEvent:event x:&x y:&y pointer:YES]) return;
    NSRect rect=AVMakeRectWithAspectRatioInsideRect(mirror.display.videoSize,self.bounds);
    WheelMotion next=mirror.input.scroll.motion;
    if(!wheelAccumulate(&next,CGPointMake(x,y),rect.size,event.scrollingDeltaX,event.scrollingDeltaY,t)) return;
    if(!mirror.input.scroll.timer){
        releaseScroll(t);
        mirror.input.scroll.motion=next;
        mirror.input.scroll.active=mirror.input.scroll.precise=YES; mirror.input.scroll.momentum=NO;
        mirror.input.scroll.gesture=++mirror.input.gesture;
        mirror.input.scroll.generation=atomic_load(&mirror.input.generation);
        sendWheelStep(t);
        mirror.input.scroll.timer=[NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer){
            if(mirror.input.scroll.timer!=timer || mirror.closing || atomic_load(&mirror.failure)){ [timer invalidate]; return; }
            sendWheelStep(nowSec());
        }];
        [[NSRunLoop mainRunLoop] addTimer:mirror.input.scroll.timer forMode:NSRunLoopCommonModes];
    }else mirror.input.scroll.motion=next;
}
- (void)scrollWheel:(NSEvent*)event {
    [mirror.input.macros cancelModifierTap];
    double t=nowSec();
    if(!mirror.ready || mirror.closing || atomic_load(&mirror.failure)) return;
    if(controlPaused() || deviceNeedsAttention()) return;
    if(!event.phase && !event.momentumPhase){
        if(mirror.route.transport==MirrorTransportWired && mirror.device.capabilities.phasedUSBWheel) [self phasedWheel:event time:t];
        else [self wheelDrag:event time:t];
        return;
    }
    if(mirror.input.scroll.timer) releaseScroll(t);
    if(mirror.input.pointer.wheelDragging) releaseMouse(t);

    Event input={.generation=atomic_load(&mirror.input.generation),.kind=event.hasPreciseScrollingDeltas?ScrollPrecise:ScrollWheel,
        .submit=t,.mode=Scroll};
    double px=0,py=0;
    input.pointerValid=[self mapEvent:event x:&px y:&py pointer:YES];
    input.pointerX=px; input.pointerY=py;
    // Reject a new gesture outside the video, but allow an in-flight end.
    if(!input.pointerValid && !mirror.input.scroll.active) return;
    if(mirror.input.pointer.pressed){ mirror.input.scroll.momentumAllowed=NO; return; }
    ScrollConversion result=convertScroll(event,&input.scroll);
    if(result!=ScrollOK){
        if(result!=ScrollStationary) releaseScroll(t);
        return;
    }
    BOOL precise=event.hasPreciseScrollingDeltas && (event.phase || event.momentumPhase),momentum=input.scroll.momentum!=0;
    BOOL begin=input.scroll.phase==1 || input.scroll.phase==128 || input.scroll.momentum==2;
    if(mirror.input.scroll.active && (mirror.input.scroll.precise!=precise || mirror.input.scroll.momentum!=momentum)){
        releaseScroll(t); // ordered END before any new source; continuations below are rejected
    }
    if(!mirror.input.scroll.active){
        if((precise && !begin) || (momentum && !mirror.input.scroll.momentumAllowed)){
            return;
        }
        mirror.input.scroll.active=YES; mirror.input.scroll.precise=precise; mirror.input.scroll.momentum=momentum;
        mirror.input.scroll.generation=input.generation; mirror.input.scroll.gesture=++mirror.input.gesture;
        input.scroll.starts=YES;
    }
    input.gesture=mirror.input.scroll.gesture; input.generation=mirror.input.scroll.generation;
    mirror.input.scroll.momentumAllowed=precise && input.scroll.phase==4;
    if(input.scroll.ends) mirror.input.scroll.active=NO;
    submitEvent(input,nil);
}
// AppKit otherwise takes over the transparent title bar before mouseDown:,
// including most of the FPS overlay. Keep the very top for device swipes.
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (BOOL)startsWindowDrag:(NSEvent*)event {
    NSWindow *window=self.window;
    if(![_bar availableForWindow:window] || window.attachedSheet) return NO;
    NSPoint local=[self convertPoint:event.locationInWindow fromView:nil];
    if(_meter && !_meter.hidden && NSPointInRect(local,_meter.frame)) return YES;
    return local.y>=NSMinY(self.bounds)+mirrorDeviceTopInset && event.locationInWindow.y>NSMaxY(window.contentLayoutRect);
}
- (BOOL)acceptsFirstMouse:(NSEvent*)event { return [self startsWindowDrag:event]; }
- (void)mouseDown:(NSEvent*)event {
    [mirror.input.macros cancelModifierTap];
    double t=nowSec(),x,y; // real AppKit arrival, before conversion/submission
    if(mirror.input.pointer.wheelDragging) releaseMouse(t);
    if(!mirror.ready || mirror.closing || mirror.input.pointer.pressed || atomic_load(&mirror.failure)) return;

    if([self startsWindowDrag:event]){
        releaseScroll(t);
        NSPoint cursor=[self.window convertPointToScreen:event.locationInWindow];
        [_bar showForWindow:self.window];
        [_bar beginDragAtScreenPoint:cursor];
        return;
    }
    if(![self mapEvent:event x:&x y:&y pointer:NO]) return;
    releaseScroll(t);
    CGPoint displayPoint=ipbRotateUnit(CGPointMake(x,y),inputRotation());
    mirror.input.pointer.mode=displayPoint.y>=1.0-BottomEdgeFraction?BottomEdge:Touch;
    mirror.input.pointer.edgeQuarter=(-inputRotation())&3;
    mirror.input.pointer.pressed=YES; mirror.input.gesture++; mirror.input.pointer.generation=atomic_load(&mirror.input.generation);
    mirror.input.pointer.x=x; mirror.input.pointer.y=y; submit(Down,mirror.input.gesture,mirror.input.pointer.generation,x,y,t);
}
- (void)mouseDragged:(NSEvent*)event {
    if(_bar.dragging){ [_bar dragToScreenPoint:NSEvent.mouseLocation]; return; }
    double t=nowSec(),x,y;
    if(mirror.input.pointer.wheelDragging || !mirror.input.pointer.pressed || !mirror.ready || mirror.closing) return;

    if(![self mapEvent:event x:&x y:&y pointer:NO]) return;
    mirror.input.pointer.x=x; mirror.input.pointer.y=y; submit(Move,mirror.input.gesture,mirror.input.pointer.generation,x,y,t);
}
- (void)mouseUp:(NSEvent*)event {
    if(_bar.dragging){ [_bar endDrag]; return; }
    double t=nowSec(),x,y;
    if(mirror.input.pointer.wheelDragging || !mirror.input.pointer.pressed) return;
    if([self mapEvent:event x:&x y:&y pointer:NO]){
        if(hypot(x-mirror.input.pointer.x,y-mirror.input.pointer.y)>.01) submit(Move,mirror.input.gesture,mirror.input.pointer.generation,x,y,t);
        mirror.input.pointer.x=x; mirror.input.pointer.y=y;
    }
    // An outside UP is rejected as a position, then ends at the last valid point.
    releaseMouse(t);
}
