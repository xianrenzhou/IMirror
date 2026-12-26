#import <AppKit/AppKit.h>
#import "MacroEditor.h"
#import "DisplayGeometry.h"
#import "../Localization.h"

// Local editor only. Coordinates are in the recorded display orientation,
// with (0,0) at the top left. A drag updates a preview until mouse-up.
enum { IMCanvasLabelLimit=80 };

static BOOL canvasHasPoint(IMMacroStep *step){
    return step && (step.kind==IMTap || step.kind==IMDrag || step.kind==IMScroll);
}
static CGPoint canvasPoint(CGPoint p,NSRect screen){
    return CGPointMake(NSMinX(screen)+p.x*NSWidth(screen),NSMinY(screen)+p.y*NSHeight(screen));
}
static CGPoint canvasUnit(NSPoint p,NSRect screen){
    return CGPointMake(fmin(1,fmax(0,(p.x-NSMinX(screen))/NSWidth(screen))),
                       fmin(1,fmax(0,(p.y-NSMinY(screen))/NSHeight(screen))));
}
static NSBezierPath *canvasCircle(CGPoint center,CGFloat radius){
    return [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x-radius,center.y-radius,radius*2,radius*2)];
}
static void canvasLabel(NSString *label,NSPoint center,CGFloat size,NSColor *color){
    NSDictionary *style=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:size weight:NSFontWeightSemibold],
                          NSForegroundColorAttributeName:color};
    NSSize extent=[label sizeWithAttributes:style];
    [label drawAtPoint:NSMakePoint(center.x-extent.width/2,center.y-extent.height/2) withAttributes:style];
}

@implementation IMMacroCanvas {
    NSTrackingArea *_tracking;
    BOOL _hovering,_pressed,_movingEnd,_dragging;
    NSInteger _hit;
    NSPoint _anchor,_mouse;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    _enabled=YES;
    _selectedIndex=-1;
    self.accessibilityElement=YES;
    self.accessibilityRole=NSAccessibilityGroupRole;
    self.accessibilityLabel=MirrorText(@"Virtual screen");
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)setSteps:(NSArray<IMMacroStep *> *)steps {
    _steps=[steps copy]; _pressed=NO; self.needsDisplay=YES;
}
- (void)setSelectedIndex:(NSInteger)index { _selectedIndex=index; self.needsDisplay=YES; }
- (void)setBackgroundImage:(NSImage *)image { _backgroundImage=image; self.needsDisplay=YES; }
- (void)setJitterRadius:(CGFloat)radius { _jitterRadius=radius; self.needsDisplay=YES; }
- (void)setEnabled:(BOOL)enabled {
    if(_enabled==enabled) return;
    _enabled=enabled; _pressed=_hovering=NO; self.needsDisplay=YES;
    [self.window invalidateCursorRectsForView:self];
}
- (void)setScreenSize:(CGSize)size {
    if(CGSizeEqualToSize(size,_screenSize)) return;
    _screenSize=size; _pressed=_hovering=NO; self.needsDisplay=YES;
    [self.window invalidateCursorRectsForView:self];
}
- (NSRect)screenRect {
    // Leave room for pins at 0% and 100%, and for a live coordinate readout.
    NSRect area=NSInsetRect(self.bounds,16,16);
    area.size.height-=21;
    if(NSIsEmptyRect(area)) return NSZeroRect;
    CGSize size=(_screenSize.width>0 && _screenSize.height>0)?_screenSize:CGSizeMake(3,2);
    CGFloat scale=MIN(NSWidth(area)/size.width,NSHeight(area)/size.height);
    CGFloat w=size.width*scale,h=size.height*scale;
    return NSMakeRect(NSMidX(area)-w/2,NSMidY(area)-h/2,w,h);
}
- (void)resetCursorRects {
    if(_enabled) [self addCursorRect:self.screenRect cursor:NSCursor.crosshairCursor];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if(_tracking) [self removeTrackingArea:_tracking];
    _tracking=[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseMoved |
        NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseMoved:(NSEvent *)event {
    if(!_enabled || _pressed) return;
    _mouse=[self convertPoint:event.locationInWindow fromView:nil];
    _hovering=NSPointInRect(_mouse,self.screenRect);
    self.needsDisplay=YES;
}
- (void)mouseEntered:(NSEvent *)event { [self mouseMoved:event]; }
- (void)mouseExited:(NSEvent *)event { _hovering=NO; self.needsDisplay=YES; }
- (void)mouseDown:(NSEvent *)event {
    NSRect screen=self.screenRect;
    if(!_enabled || NSIsEmptyRect(screen)) return;
    _mouse=_anchor=[self convertPoint:event.locationInWindow fromView:nil];
    _hit=-1; _movingEnd=_dragging=NO;
    // Option bypasses handles, so repeated taps can occupy the same point.
    if(!(event.modifierFlags&NSEventModifierFlagOption)){
        CGFloat nearest=CGFLOAT_MAX;
        for(NSInteger i=0;i<(NSInteger)_steps.count;i++){
            IMMacroStep *step=_steps[i];
            if(!canvasHasPoint(step)) continue;
            BOOL compact=_steps.count>IMCanvasLabelLimit && i!=_selectedIndex;
            for(int end=0;end<=(step.kind==IMDrag && !compact);end++){
                NSPoint p=canvasPoint(end?step.end:step.start,screen);
                CGFloat d=hypot(p.x-_anchor.x,p.y-_anchor.y);
                if(d>(compact?5:end?9:12) || d>nearest || (d==nearest && _hit==_selectedIndex)) continue;
                nearest=d; _hit=i; _movingEnd=end;
            }
        }
    }
    _pressed=_hit>=0 || NSPointInRect(_anchor,screen);
    self.needsDisplay=YES;
}
- (void)mouseDragged:(NSEvent *)event {
    if(!_pressed) return;
    _mouse=[self convertPoint:event.locationInWindow fromView:nil];
    if(hypot(_mouse.x-_anchor.x,_mouse.y-_anchor.y)>=3) _dragging=YES;
    self.needsDisplay=YES;
}
- (CGPoint)destination:(NSRect)screen {
    if(_hit<0) return canvasUnit(_dragging?_mouse:_anchor,screen);
    IMMacroStep *step=_steps[_hit];
    NSPoint p=canvasPoint(_movingEnd?step.end:step.start,screen);
    // Keep the grab offset, including for pins straddling the screen edge.
    if(_dragging){ p.x+=_mouse.x-_anchor.x; p.y+=_mouse.y-_anchor.y; }
    return canvasUnit(p,screen);
}
- (void)mouseUp:(NSEvent *)event {
    if(!_pressed) return;
    [self mouseDragged:event];
    _pressed=NO; self.needsDisplay=YES;
    NSRect screen=self.screenRect;
    if(NSIsEmptyRect(screen)) return;
    _hovering=NSPointInRect(_mouse,screen);
    CGPoint p=[self destination:screen];
    if(_hit<0){
        if(_onInsert) _onInsert(canvasUnit(_anchor,screen),p,_dragging);
    }else if(!_dragging){
        if(_onSelect) _onSelect(_hit);
    }else if(_onEdit){
        IMMacroStep *step=_steps[_hit];
        _onEdit(_hit,_movingEnd?step.start:p,_movingEnd?p:step.end);
    }
}

- (void)drawScreen:(NSRect)screen {
    NSBezierPath *frame=[NSBezierPath bezierPathWithRoundedRect:screen xRadius:9 yRadius:9];
    [NSGraphicsContext saveGraphicsState];
    [frame addClip];
    NSColor *blue=[NSColor colorWithSRGBRed:.13 green:.20 blue:.30 alpha:1];
    NSColor *navy=[NSColor colorWithSRGBRed:.055 green:.085 blue:.16 alpha:1];
    [[[NSGradient alloc] initWithStartingColor:blue endingColor:navy] drawInRect:screen angle:70];
    if(_backgroundImage){
        [_backgroundImage drawInRect:screen fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                            fraction:.88 respectFlipped:YES hints:nil];
    }else{
        NSBezierPath *grid=[NSBezierPath bezierPath];
        for(int i=1;i<10;i++){
            CGFloat t=i/10.;
            [grid moveToPoint:canvasPoint(CGPointMake(t,0),screen)];
            [grid lineToPoint:canvasPoint(CGPointMake(t,1),screen)];
            [grid moveToPoint:canvasPoint(CGPointMake(0,t),screen)];
            [grid lineToPoint:canvasPoint(CGPointMake(1,t),screen)];
        }
        [[NSColor colorWithWhite:1 alpha:.12] setStroke]; grid.lineWidth=.65; [grid stroke];
    }
    if(_pressed || _hovering){
        CGPoint p=canvasPoint(_pressed?[self destination:screen]:canvasUnit(_mouse,screen),screen);
        NSBezierPath *guides=[NSBezierPath bezierPath];
        [guides moveToPoint:NSMakePoint(p.x,NSMinY(screen))]; [guides lineToPoint:NSMakePoint(p.x,NSMaxY(screen))];
        [guides moveToPoint:NSMakePoint(NSMinX(screen),p.y)]; [guides lineToPoint:NSMakePoint(NSMaxX(screen),p.y)];
        [guides setLineDash:(CGFloat[]){3,3} count:2 phase:0];
        [[NSColor colorWithWhite:1 alpha:.56] setStroke]; [guides stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
    [[NSColor colorWithWhite:0 alpha:.25] setStroke]; [frame stroke];
}
- (void)drawPath:(NSArray<NSValue *> *)points screen:(NSRect)screen color:(NSColor *)color {
    if(points.count<2) return;
    NSBezierPath *path=[NSBezierPath bezierPath];
    path.lineJoinStyle=NSLineJoinStyleRound; path.lineCapStyle=NSLineCapStyleRound;
    NSPoint tip=canvasPoint(points.lastObject.pointValue,screen),back=tip;
    [path moveToPoint:canvasPoint(points.firstObject.pointValue,screen)];
    for(NSValue *value in points){
        NSPoint p=canvasPoint(value.pointValue,screen);
        if(hypot(p.x-tip.x,p.y-tip.y)>=15) back=p;
        [path lineToPoint:p];
    }
    if(!NSEqualPoints(tip,back)){
        CGFloat angle=atan2(back.y-tip.y,back.x-tip.x);
        for(int side=-1;side<=1;side+=2){
            [path moveToPoint:tip];
            [path lineToPoint:NSMakePoint(tip.x+13*cos(angle+side*.42),tip.y+13*sin(angle+side*.42))];
        }
    }
    [[NSColor colorWithWhite:0 alpha:.50] setStroke]; path.lineWidth=4; [path stroke];
    [color setStroke]; path.lineWidth=2; [path stroke];
    NSBezierPath *handle=canvasCircle(tip,5);
    [NSColor.blackColor setFill]; [handle fill];
    handle.lineWidth=2.5; [handle stroke];
}
- (void)drawPin:(NSPoint)p number:(NSInteger)number active:(BOOL)active color:(NSColor *)color {
    CGFloat radius=active?11:9;
    BOOL touch=(_pressed && _hit<0) || (number>0 && number<=(NSInteger)_steps.count && _steps[number-1].kind!=IMScroll);
    touch=touch && canvasUnit(p,self.screenRect).y<1-BottomEdgeFraction;
    if(active && touch && _jitterRadius>0 && _screenSize.width>0){
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(self.screenRect);
        CGFloat spread=_jitterRadius*NSWidth(self.screenRect)/_screenSize.width;
        NSBezierPath *range=canvasCircle(p,spread);
        [[color colorWithAlphaComponent:.22] setFill]; [range fill];
        [range setLineDash:(CGFloat[]){2,2} count:2 phase:0]; [color setStroke]; [range stroke];
        [NSGraphicsContext restoreGraphicsState];
    }
    if(active && _pressed && !_movingEnd){
        // Lift the label while placing the pin, keeping the exact target
        // and small offset radius visible against the reference image.
        NSBezierPath *dot=canvasCircle(p,2);
        [color setFill]; [dot fill]; [NSColor.blackColor setStroke]; [dot stroke];
        p.y+=p.y<NSMinY(self.screenRect)+28 ? 23 : -23;
    }
    NSBezierPath *pin=canvasCircle(p,radius);
    [color setFill]; [pin fill];
    [[NSColor colorWithWhite:0 alpha:.70] setStroke]; pin.lineWidth=1.5; [pin stroke];
    NSString *label=@(number).stringValue;
    canvasLabel(label,p,MIN(active?11:10,radius*2.7/label.length),NSColor.blackColor);
}
- (void)drawRect:(NSRect)dirty {
    NSRect screen=self.screenRect;
    if(NSIsEmptyRect(screen)) return;
    NSBezierPath *panel=[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:13 yRadius:13];
    [[NSColor.labelColor colorWithAlphaComponent:.055] setFill]; [panel fill];
    [self drawScreen:screen];
    NSInteger active=_pressed?_hit:_selectedIndex;
    NSColor *accent=[NSColor colorWithSRGBRed:.23 green:.90 blue:1 alpha:1];
    NSColor *ink=[NSColor colorWithWhite:1 alpha:.92];
    // A long recording can have thousands of taps. Keep them selectable
    // without obscuring the background or repeatedly laying out their labels.
    NSBezierPath *dots=_steps.count>IMCanvasLabelLimit?[NSBezierPath bezierPath]:nil;
    for(NSInteger i=0;i<(NSInteger)_steps.count;i++){
        IMMacroStep *step=_steps[i];
        if(i==active || !canvasHasPoint(step)) continue;
        NSPoint pin=canvasPoint(step.start,screen);
        if(dots){
            [dots appendBezierPathWithOvalInRect:NSMakeRect(pin.x-2.5,pin.y-2.5,5,5)];
        }else{
            if(step.kind==IMDrag) [self drawPath:step.displayPath screen:screen color:ink];
            [self drawPin:pin number:i+1 active:NO color:ink];
        }
    }
    if(dots){ [ink setFill]; [dots fill]; }
    IMMacroStep *step=(active>=0 && active<(NSInteger)_steps.count)?_steps[active]:nil;
    CGPoint p=step.start;
    if(_pressed) p=[self destination:screen];
    else if(_hovering) p=canvasUnit(_mouse,screen);
    if(_pressed && _hit<0){
        NSPoint start=canvasUnit(_anchor,screen);
        if(_dragging) [self drawPath:@[[NSValue valueWithPoint:start],[NSValue valueWithPoint:p]] screen:screen color:accent];
        [self drawPin:_anchor number:_selectedIndex+2 active:YES color:accent];
    }else if(canvasHasPoint(step)){
        if(_pressed && _dragging){
            step=[step copy];
            if(_movingEnd) step.end=p; else step.start=p;
        }
        if(step.kind==IMDrag) [self drawPath:step.displayPath screen:screen color:accent];
        [self drawPin:canvasPoint(step.start,screen) number:active+1 active:YES color:accent];
    }
    NSString *readout=(_pressed || _hovering || canvasHasPoint(step))?
        [NSString stringWithFormat:@"X  %.1f%%     Y  %.1f%%",p.x*100,p.y*100]:@"X  —     Y  —";
    canvasLabel(readout,NSMakePoint(NSMidX(self.bounds),NSMaxY(self.bounds)-13),11,NSColor.secondaryLabelColor);
    if(!_enabled){ [[NSColor.windowBackgroundColor colorWithAlphaComponent:.55] setFill]; [panel fill]; }
}
@end
