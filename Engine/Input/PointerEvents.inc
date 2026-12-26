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
    if(_host.status.paused || _host.status.attention || _display->updating || _display->videoSize.width<=0 || _display->videoSize.height<=0) return NO;
    // Stay in the view's own (flipped, points) space. Backing conversion is NOT
    // used on purpose: -convertPointToBacking:/-convertRectToBacking: map into the
    // unflipped backing store, which negates y on a flipped view (measured: view
    // y=20 near the top became backing y=-40 against a bounds origin of -1688,
    // normalising to 0.976 instead of 0.024). The scale cancels in the ratio
    // anyway, so working in points is both correct and Retina-independent.
    NSRect bounds=self.bounds;
    NSPoint point=[self convertPoint:event.locationInWindow fromView:nil];
    if(!_keypad.hidden && NSPointInRect(point,_keypad.frame)) return NO;
    NSRect content=AVMakeRectWithAspectRatioInsideRect(_display->videoSize,bounds);
    if(content.size.width<=0 || content.size.height<=0 || !NSPointInRect(point,content)){
        return NO;
    }
    *x=(point.x-content.origin.x)/content.size.width;
    *y=(point.y-content.origin.y)/content.size.height; // flipped view: top-left is (0,0)
    if(!pointer){
        CGPoint native=ipbRotateUnit(CGPointMake(*x,*y),-_host.inputRotation);
        *x=native.x; *y=native.y;
    }
    return YES;
}

// Compatibility path for devices without the wired iPad wheel profile.
- (void)wheelDrag:(NSEvent*)event time:(double)t {
    if(_display->updating || (_input->pointer.pressed && !_input->pointer.wheelDragging)) return;
    double x,y;
    if(![self mapEvent:event x:&x y:&y pointer:YES]) return;
    NSRect rect=AVMakeRectWithAspectRatioInsideRect(_display->videoSize,self.bounds);
    double dx=event.scrollingDeltaX/rect.size.width,dy=event.scrollingDeltaY/rect.size.height;
    double dist=hypot(dx,dy);
    if(!isfinite(dist) || dist<0.00001) return;
    double step=MIN(.34,MAX(_input->pointer.wheelDragging?.007:.048,dist));
    dx*=step/dist; dy*=step/dist;
    if(!_input->pointer.wheelDragging) {
        mirrorReleaseScroll(_input,t);
        _input->pointer.origin=CGPointMake(MAX(.045,MIN(.955,x)),MAX(.045,MIN(.955,y)));
        if((_input->pointer.origin.x<.09 && dx<0) || (_input->pointer.origin.x>.91 && dx>0))
            _input->pointer.origin.x-=copysign(.08,dx);
        if((_input->pointer.origin.y<.09 && dy<0) || (_input->pointer.origin.y>.91 && dy>0))
            _input->pointer.origin.y-=copysign(.08,dy);
        _input->pointer.target=_input->pointer.position=_input->pointer.origin;
        CGPoint point=ipbRotateUnit(_input->pointer.origin,-_host.inputRotation);
        _input->pointer.mode=Touch; _input->pointer.pressed=_input->pointer.wheelDragging=YES;
        _input->gesture++; _input->pointer.generation=atomic_load(&_input->generation);
        _input->pointer.x=point.x; _input->pointer.y=point.y;
        mirrorSubmit(_input,Down,_input->gesture,_input->pointer.generation,_input->pointer.x,_input->pointer.y,t);
        MirrorInputState *channel=_input;
        id<MirrorViewHost> host=_host;
        _input->pointer.timer=[NSTimer timerWithTimeInterval:1.0/90 repeats:YES block:^(NSTimer *timer){
            if(!channel->pointer.wheelDragging || host.status.closing || host.status.failed) { [timer invalidate]; return; }
            double time=mirrorInputNow(channel);
            double a=channel->pointer.target.x-channel->pointer.position.x,b=channel->pointer.target.y-channel->pointer.position.y;
            double remaining=hypot(a,b);
            if(remaining<.0001){
                if(time>=channel->pointer.deadline) mirrorReleaseMouse(channel,time);
                return;
            }
            double fraction=MIN(1.,.046/remaining);
            channel->pointer.position.x+=a*fraction; channel->pointer.position.y+=b*fraction;
            CGPoint p=ipbRotateUnit(channel->pointer.position,-host.inputRotation);
            channel->pointer.x=p.x; channel->pointer.y=p.y;
            mirrorSubmit(channel,Move,channel->gesture,channel->pointer.generation,p.x,p.y,time);
        }];
        [[NSRunLoop mainRunLoop] addTimer:_input->pointer.timer forMode:NSRunLoopCommonModes];
    }
    _input->pointer.target.x=MAX(.04,MIN(.96,_input->pointer.target.x+dx));
    _input->pointer.target.y=MAX(.04,MIN(.96,_input->pointer.target.y+dy));
    _input->pointer.deadline=t+.125;
}
static void sendWheelStep(MirrorInputState *_input,double now){
    CGPoint v;
    unsigned phase=wheelStep(&_input->scroll.motion,&v);
    if(!phase){
        if(now>=_input->scroll.motion.endAfter) mirrorReleaseScroll(_input,now);
        return;
    }
    ScrollReport scroll={.rawX=scrollRawValue(v.x),.rawY=scrollRawValue(v.y),
        .accelX=v.x,.accelY=v.y,.starts=phase==1,.phase=phase};
    mirrorSubmitEvent(_input,(Event){.kind=ScrollPrecise,.mode=Scroll,.gesture=_input->scroll.gesture,
        .generation=_input->scroll.generation,.submit=now,.pointerValid=YES,
        .pointerX=_input->scroll.motion.pointer.x,.pointerY=_input->scroll.motion.pointer.y,.scroll=scroll},nil);
}
- (void)phasedWheel:(NSEvent*)event time:(double)t {
    if(_display->updating || _input->pointer.pressed) return;
    double x,y;
    if(![self mapEvent:event x:&x y:&y pointer:YES]) return;
    NSRect rect=AVMakeRectWithAspectRatioInsideRect(_display->videoSize,self.bounds);
    WheelMotion next=_input->scroll.motion;
    if(!wheelAccumulate(&next,CGPointMake(x,y),rect.size,event.scrollingDeltaX,event.scrollingDeltaY,t)) return;
    if(!_input->scroll.timer){
        mirrorReleaseScroll(_input,t);
        _input->scroll.motion=next;
        _input->scroll.active=_input->scroll.precise=YES; _input->scroll.momentum=NO;
        _input->scroll.gesture=++_input->gesture;
        _input->scroll.generation=atomic_load(&_input->generation);
        sendWheelStep(_input,t);
        MirrorInputState *channel=_input;
        id<MirrorViewHost> host=_host;
        _input->scroll.timer=[NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer){
            if(channel->scroll.timer!=timer || host.status.closing || host.status.failed){ [timer invalidate]; return; }
            sendWheelStep(channel,mirrorInputNow(channel));
        }];
        [[NSRunLoop mainRunLoop] addTimer:_input->scroll.timer forMode:NSRunLoopCommonModes];
    }else _input->scroll.motion=next;
}
- (void)scrollWheel:(NSEvent*)event {
    [_input->macros cancelModifierTap];
    double t=mirrorInputNow(_input);
    if(!_host.status.ready || _host.status.closing || _host.status.failed) return;
    if(_host.status.paused || _host.status.attention) return;
    if(!event.phase && !event.momentumPhase){
        if(_host.status.transport==MirrorTransportWired && _host.capabilities.phasedUSBWheel) [self phasedWheel:event time:t];
        else [self wheelDrag:event time:t];
        return;
    }
    if(_input->scroll.timer) mirrorReleaseScroll(_input,t);
    if(_input->pointer.wheelDragging) mirrorReleaseMouse(_input,t);

    Event input={.generation=atomic_load(&_input->generation),.kind=event.hasPreciseScrollingDeltas?ScrollPrecise:ScrollWheel,
        .submit=t,.mode=Scroll};
    double px=0,py=0;
    input.pointerValid=[self mapEvent:event x:&px y:&py pointer:YES];
    input.pointerX=px; input.pointerY=py;
    // Reject a new gesture outside the video, but allow an in-flight end.
    if(!input.pointerValid && !_input->scroll.active) return;
    if(_input->pointer.pressed){ _input->scroll.momentumAllowed=NO; return; }
    ScrollConversion result=convertScroll(event,&input.scroll);
    if(result!=ScrollOK){
        if(result!=ScrollStationary) mirrorReleaseScroll(_input,t);
        return;
    }
    BOOL precise=event.hasPreciseScrollingDeltas && (event.phase || event.momentumPhase),momentum=input.scroll.momentum!=0;
    BOOL begin=input.scroll.phase==1 || input.scroll.phase==128 || input.scroll.momentum==2;
    if(_input->scroll.active && (_input->scroll.precise!=precise || _input->scroll.momentum!=momentum)){
        mirrorReleaseScroll(_input,t); // ordered END before any new source; continuations below are rejected
    }
    if(!_input->scroll.active){
        if((precise && !begin) || (momentum && !_input->scroll.momentumAllowed)){
            return;
        }
        _input->scroll.active=YES; _input->scroll.precise=precise; _input->scroll.momentum=momentum;
        _input->scroll.generation=input.generation; _input->scroll.gesture=++_input->gesture;
        input.scroll.starts=YES;
    }
    input.gesture=_input->scroll.gesture; input.generation=_input->scroll.generation;
    _input->scroll.momentumAllowed=precise && input.scroll.phase==4;
    if(input.scroll.ends) _input->scroll.active=NO;
    mirrorSubmitEvent(_input,input,nil);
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
    [_input->macros cancelModifierTap];
    double t=mirrorInputNow(_input),x,y; // real AppKit arrival, before conversion/submission
    if(_input->pointer.wheelDragging) mirrorReleaseMouse(_input,t);
    if(!_host.status.ready || _host.status.closing || _input->pointer.pressed || _host.status.failed) return;

    if([self startsWindowDrag:event]){
        mirrorReleaseScroll(_input,t);
        NSPoint cursor=[self.window convertPointToScreen:event.locationInWindow];
        [_bar showForWindow:self.window];
        [_bar beginDragAtScreenPoint:cursor];
        return;
    }
    if(![self mapEvent:event x:&x y:&y pointer:NO]) return;
    mirrorReleaseScroll(_input,t);
    CGPoint displayPoint=ipbRotateUnit(CGPointMake(x,y),_host.inputRotation);
    _input->pointer.mode=displayPoint.y>=1.0-BottomEdgeFraction?BottomEdge:Touch;
    _input->pointer.edgeQuarter=(-_host.inputRotation)&3;
    _input->pointer.pressed=YES; _input->gesture++; _input->pointer.generation=atomic_load(&_input->generation);
    _input->pointer.x=x; _input->pointer.y=y; mirrorSubmit(_input,Down,_input->gesture,_input->pointer.generation,x,y,t);
}
- (void)mouseDragged:(NSEvent*)event {
    if(_bar.dragging){ [_bar dragToScreenPoint:NSEvent.mouseLocation]; return; }
    double t=mirrorInputNow(_input),x,y;
    if(_input->pointer.wheelDragging || !_input->pointer.pressed || !_host.status.ready || _host.status.closing) return;

    if(![self mapEvent:event x:&x y:&y pointer:NO]) return;
    _input->pointer.x=x; _input->pointer.y=y; mirrorSubmit(_input,Move,_input->gesture,_input->pointer.generation,x,y,t);
}
- (void)mouseUp:(NSEvent*)event {
    if(_bar.dragging){ [_bar endDrag]; return; }
    double t=mirrorInputNow(_input),x,y;
    if(_input->pointer.wheelDragging || !_input->pointer.pressed) return;
    if([self mapEvent:event x:&x y:&y pointer:NO]){
        if(hypot(x-_input->pointer.x,y-_input->pointer.y)>.01) mirrorSubmit(_input,Move,_input->gesture,_input->pointer.generation,x,y,t);
        _input->pointer.x=x; _input->pointer.y=y;
    }
    // An outside UP is rejected as a position, then ends at the last valid point.
    mirrorReleaseMouse(_input,t);
}
