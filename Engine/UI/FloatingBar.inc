// Keep all chrome in a non-key child window. Showing controls must never
// resize the video, move the touch origin, or take over text input.
#include "WindowGeometry.h"

@interface MirrorBarPanel : NSPanel @end
@implementation MirrorBarPanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

// A non-key panel dims ordinary AppKit titlebar buttons even while its parent
// is active. Keep NSButton's target/action and accessibility, drawing only
// the surface and the symbols here.
@interface MirrorBarButton : NSButton
@property(nonatomic,strong) NSColor *lightColor;
@end
@implementation MirrorBarButton {
    BOOL _inside;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    self.bordered=NO; self.title=@""; self.refusesFirstResponder=YES;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect
        owner:self userInfo:nil]];
    return self;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseEntered:(NSEvent *)event { _inside=YES; self.needsDisplay=YES; }
- (void)mouseExited:(NSEvent *)event { _inside=NO; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)rect {
    BOOL light=self.lightColor!=nil;
    CGFloat d=light?13:MIN(28,NSWidth(self.bounds));
    NSRect circle=NSMakeRect(NSMidX(self.bounds)-d/2,NSMidY(self.bounds)-d/2,d,d);
    if(light || ((_inside || self.highlighted) && self.enabled)){
        NSColor *fill=self.lightColor ?: [NSColor.labelColor colorWithAlphaComponent:self.highlighted ? .19 : .10];
        [fill setFill];
        [[NSBezierPath bezierPathWithOvalInRect:circle] fill];
    }
    if(light && !_inside && !self.highlighted) return;
    NSColor *ink=light?[NSColor.blackColor colorWithAlphaComponent:.66]:NSColor.labelColor;
    NSImageSymbolConfiguration *size=[NSImageSymbolConfiguration configurationWithPointSize:light?8:15
        weight:light?NSFontWeightBold:NSFontWeightMedium];
    NSImage *icon=[self.image imageWithSymbolConfiguration:[size configurationByApplyingConfiguration:
        [NSImageSymbolConfiguration configurationWithPaletteColors:@[ink]]]];
    NSRect target=NSMakeRect(round(NSMidX(self.bounds)-icon.size.width/2),
        round(NSMidY(self.bounds)-icon.size.height/2),icon.size.width,icon.size.height);
    [icon drawInRect:target fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
         fraction:self.enabled?1:.38 respectFlipped:YES hints:nil];
}
@end

@interface MirrorBar : NSView
@property(nonatomic,readonly) BOOL dragging;
@property(nonatomic) BOOL suspended;
@property(nonatomic,readonly) NSButton *speaker,*rotate,*home,*switcher;
@property(nonatomic,readonly) NSTextField *route;
- (instancetype)initWithTarget:(NSView *)target;
- (BOOL)availableForWindow:(NSWindow *)parent;
- (BOOL)showForWindow:(NSWindow *)parent;
- (void)reposition;
- (void)hide;
- (void)deferHide:(NSTimeInterval)delay;
- (void)keepVisible;
- (void)beginDragAtScreenPoint:(NSPoint)cursor;
- (void)dragToScreenPoint:(NSPoint)cursor;
- (void)endDrag;
@end

@implementation MirrorBar {
    __weak NSView *_target;
    NSButton *_devices,*_newWindow,*_more,*_macros;
    NSTextField *_name;
    NSTimer *_hideTimer;
    NSPoint _grab;
    NSRect _dragDisplay,_dragVisible;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)mouseDown:(NSEvent *)event {
    [self beginDragAtScreenPoint:[self.window convertPointToScreen:event.locationInWindow]];
}
- (void)mouseDragged:(NSEvent *)event {
    [self dragToScreenPoint:NSEvent.mouseLocation];
}
- (void)mouseUp:(NSEvent *)event { [self endDrag]; }
- (void)beginDragAtScreenPoint:(NSPoint)cursor {
    NSWindow *parent=self.window.parentWindow;
    if(mirror.closing || !parent.screen || parent.attachedSheet || ![self availableForWindow:parent]) return;
    [parent makeKeyAndOrderFront:nil];
    [self keepVisible];
    _grab=mirrorBarGrab(parent.frame,cursor);
    _dragDisplay=parent.screen.frame;
    _dragVisible=parent.screen.visibleFrame;
    _dragging=YES;
}
- (void)dragToScreenPoint:(NSPoint)cursor {
    NSWindow *parent=self.window.parentWindow;
    if(!_dragging || !parent || mirror.closing || parent.attachedSheet ||
       (parent.styleMask & NSWindowStyleMaskFullScreen)) return;
    // Keep the same limits while crossing the menu bar or revealing the
    // Dock. Only change work areas when the pointer enters another display.
    if(!NSPointInRect(cursor,_dragDisplay)){
        for(NSScreen *screen in NSScreen.screens){
            if(!NSPointInRect(cursor,screen.frame)) continue;
            _dragDisplay=screen.frame;
            _dragVisible=screen.visibleFrame;
            break;
        }
    }
    NSRect current=parent.frame;
    NSRect next=mirrorDraggedFrame(current.size,_grab,cursor,_dragVisible);
    if(NSEqualRects(current,next)) return;
    if(NSEqualSizes(current.size,next.size)) [parent setFrameOrigin:next.origin];
    else [parent setFrame:next display:YES];
}
- (void)endDrag {
    if(!_dragging) return;
    _dragging=NO;
    NSWindow *parent=self.window.parentWindow;
    if(parent.screen && !(parent.styleMask & NSWindowStyleMaskFullScreen)){
        NSRect final=mirrorWindowFrame(parent.frame,parent.screen.visibleFrame);
        if(!NSEqualRects(final,parent.frame)) [parent setFrame:final display:YES];
    }
    [self reposition];
    [self deferHide:.32];
}
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit=[super hitTest:point];
    return (hit==_name || hit==_route) ? self : hit;
}
- (NSButton *)button:(MirrorCommand)command {
    BOOL menu=command==MirrorCommandCount;
    NSString *title=menu?MirrorText(@"More Controls"):MirrorText(bindings[command].title);
    NSString *symbol=menu?@"ellipsis.circle":bindings[command].symbol;
    NSImage *image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title];
    MirrorBarButton *button=[[MirrorBarButton alloc] initWithFrame:NSZeroRect];
    button.image=image; button.target=_target;
    button.action=menu?@selector(showMore:):@selector(performControl:);
    button.tag=command;
    button.accessibilityLabel=title;
    button.toolTip=menu?title:[NSString stringWithFormat:@"%@  %@",title,mirrorShortcut(command)];
    [self addSubview:button];
    return button;
}
- (instancetype)initWithTarget:(NSView *)target {
    if(!(self=[super initWithFrame:NSMakeRect(0,0,400,barHeight)])) return nil;
    _target=target;
    NSWindow *parent=target.window;
    NSArray *symbols=@[@"xmark",@"minus",@"arrow.up.left.and.arrow.down.right"];
    NSArray *colors=@[NSColor.systemRedColor,NSColor.systemYellowColor,NSColor.systemGreenColor];
    SEL actions[]={@selector(performClose:),@selector(performMiniaturize:),@selector(toggleFullScreen:)};
    NSArray *titles=@[MirrorText(@"Close"),MirrorText(@"Minimize"),MirrorText(@"Toggle Full Screen")];
    for(int i=0;i<3;i++){
        MirrorBarButton *b=[[MirrorBarButton alloc] initWithFrame:NSMakeRect(11+i*19,12,18,18)];
        b.lightColor=colors[i];
        b.image=[NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:titles[i]];
        b.target=parent; b.action=actions[i]; b.toolTip=titles[i]; b.accessibilityLabel=titles[i];
        [self addSubview:b];
    }
    _devices=[self button:ChooseDevice];
    _newWindow=[self button:NewMirrorWindow];
    _home=[self button:HomeAction];
    _switcher=[self button:SwitcherAction];
    _rotate=[self button:RotateLeft];
    _speaker=[self button:MuteAction];
    _more=[self button:MirrorCommandCount];
    _macros=[self button:MirrorCommandCount];
    _macros.action=@selector(showMacros:);
    _macros.accessibilityLabel=MirrorText(@"Macros");
    _macros.toolTip=MirrorText(@"Macros");
    _macros.image=[NSImage imageWithSystemSymbolName:@"play.circle" accessibilityDescription:MirrorText(@"Macros")];
    _name=[NSTextField labelWithString:mirror.device.name ?: mirror.device.family];
    _name.font=[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    _name.lineBreakMode=NSLineBreakByTruncatingTail;
    _name.alignment=NSTextAlignmentCenter;
    _route=[NSTextField labelWithString:@""];
    _route.font=[NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
    _route.textColor=NSColor.secondaryLabelColor;
    _route.alignment=NSTextAlignmentCenter;
    _route.lineBreakMode=NSLineBreakByTruncatingTail;
    [self addSubview:_name]; [self addSubview:_route];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect
        owner:self userInfo:nil]];
    return self;
}
- (void)layout {
    [super layout];
    CGFloat width=self.bounds.size.width;
    CGFloat left=71,right=width-7;
    _newWindow.hidden=width<330;
    _rotate.hidden=width<456;
    // Keep the transport label and a usable drag region even on narrow phones.
    CGFloat slots=6+!_newWindow.hidden+!_rotate.hidden;
    CGFloat step=MIN(34,MAX(25,floor((width-140)/slots)));
    for(NSButton *button in @[_devices,_newWindow]){
        if(button.hidden) continue;
        button.frame=NSMakeRect(left,6,step,30); left+=step;
    }
    for(NSButton *button in @[_switcher,_home,_more,_macros,_speaker,_rotate]){
        if(button.hidden) continue;
        right-=step;
        button.frame=NSMakeRect(right,6,step,30);
    }
    CGFloat space=MAX(0,right-left-4);
    _name.hidden=space<54;
    _name.frame=NSMakeRect(left+2,21,space,17);
    _route.frame=NSMakeRect(left+2,_name.hidden?14:5,space,15);
}
- (void)mouseEntered:(NSEvent *)event { [self keepVisible]; }
- (void)mouseExited:(NSEvent *)event { [self deferHide:.32]; }
- (void)keepVisible { [_hideTimer invalidate]; _hideTimer=nil; }
- (void)deferHide:(NSTimeInterval)delay {
    [self keepVisible];
    if(_dragging || !self.window.parentWindow) return;
    __weak MirrorBar *weakBar=self;
    _hideTimer=[NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer){
        MirrorBar *bar=weakBar;
        if(!bar.window.parentWindow) return;
        NSRect parent=bar.window.parentWindow.frame;
        NSPoint cursor=NSEvent.mouseLocation;
        if(NSPointInRect(cursor,bar.window.frame) ||
           (NSPointInRect(cursor,parent) && cursor.y>=NSMaxY(parent)-barRevealDepth)) return;
        [bar hide];
    }];
}
// AppKit changes the style mask partway through the transition. Keep the
// panel detached for the whole transition as well as the full-screen Space.
- (BOOL)availableForWindow:(NSWindow *)parent {
    return parent && !_suspended && !(parent.styleMask & NSWindowStyleMaskFullScreen);
}
- (void)reposition {
    NSWindow *parent=self.window.parentWindow;
    if(!parent || !parent.screen) return;
    if(![self availableForWindow:parent]){ [self hide]; return; }
    NSRect frame=mirrorBarFrame(parent.frame,parent.screen.visibleFrame);
    if(!NSEqualRects(self.window.frame,frame)) [self.window setFrame:frame display:YES];
}
- (BOOL)showForWindow:(NSWindow *)parent {
    if(![self availableForWindow:parent] || mirror.closing || !parent.isVisible || parent.isMiniaturized || parent.attachedSheet) return NO;
    [self keepVisible];
    if(self.window.parentWindow==parent){ [self reposition]; return YES; }
    NSWindow *panel=self.window;
    panel.alphaValue=NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion?1:0;
    if(parent.screen)
        [panel setFrame:mirrorBarFrame(parent.frame,parent.screen.visibleFrame) display:NO];
    [parent addChildWindow:panel ordered:NSWindowAbove];
    [self reposition];
    [panel orderFront:nil];
    if(panel.alphaValue<1){
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx){
            ctx.duration=.14; panel.animator.alphaValue=1;
        } completionHandler:nil];
    }
    return YES;
}
- (void)hide {
    _dragging=NO;
    [self keepVisible];
    NSWindow *panel=self.window;
    [panel.parentWindow removeChildWindow:panel];
    [panel orderOut:nil];
}
@end
