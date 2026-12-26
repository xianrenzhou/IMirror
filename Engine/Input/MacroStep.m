#import "MacroStep.h"
#import "../UI/DisplayGeometry.h"

// Device keys use HID usages. Convert them only for display or when the
// user explicitly replaces a recorded chord. Preserve repeated keys as-is.
static NSInteger shortcutForEvent(Event e){
    uint32_t usage=e.keyboardUsage;
    NSEventModifierFlags flags=0;
    if(e.kind==KeyboardState){
        IPBKeyboardState state=e.keyboardState;
        const NSEventModifierFlags modifiers[]={NSEventModifierFlagControl,NSEventModifierFlagShift,
            NSEventModifierFlagOption,NSEventModifierFlagCommand};
        for(unsigned i=0;i<8;i++) if(ipbKeyboardHas(state,0xe0+i)){
            flags|=modifiers[i%4]; ipbKeyboardSet(&state,0xe0+i,false);
        }
        uint32_t codes[232];
        // The virtual editor can also assign a standalone modifier explicitly.
        if(ipbKeyboardEmpty(state)) state=e.keyboardState;
        if(ipbKeyboardUsages(state,codes)!=1) return 0;
        usage=codes[0];
    }
    if(usage) for(unsigned k=0;k<128;k++) if(ipbKeyboardUsage(k)==usage) return IMShortcut(k,flags);
    return 0;
}
static IPBKeyboardState chordForKey(NSInteger key){
    IPBKeyboardState state={0};
    unsigned code=(unsigned short)(key-1);
    NSEventModifierFlags flags=IMShortcutModifiers(key);
    ipbKeyboardSet(&state,ipbKeyboardUsage(code),true);
    if(flags&NSEventModifierFlagControl) ipbKeyboardSet(&state,0xe0,true);
    if(flags&NSEventModifierFlagShift) ipbKeyboardSet(&state,0xe1,true);
    if(flags&NSEventModifierFlagOption) ipbKeyboardSet(&state,0xe2,true);
    if(flags&NSEventModifierFlagCommand) ipbKeyboardSet(&state,0xe3,true);
    return state;
}
static double bounded(double v,double limit){ return fmax(-limit,fmin(limit,v)); }
static double coordinate(double v){ return fmax(0,fmin(1,v)); }
static BOOL validPoint(CGPoint p){ return p.x>=0 && p.y>=0 && p.x<=1 && p.y<=1; }
static CGPoint displayPoint(Event e,int quarter){
    if(isScroll(e.kind)) return CGPointMake(e.pointerX,e.pointerY);
    return ipbRotateUnit(CGPointMake(e.x,e.y),quarter);
}
static double sampleProgress(const Event *events,NSUInteger n,NSUInteger i){
    double span=events[n-1].submit-events[0].submit;
    return span>0?(events[i].submit-events[0].submit)/span:(n>1?(double)i/(n-1):0);
}

@implementation IMMacroStep {
    NSData *_samples;
    CGPoint _from,_to;
    int _sampleQuarter;
    BOOL _generated;
}
+ (BOOL)canSendKey:(NSInteger)key {
    return key && IMShortcutValid(key) && !(IMShortcutModifiers(key)&NSEventModifierFlagFunction) &&
        ipbKeyboardUsage((unsigned short)(key-1))!=0;
}
- (BOOL)expandKeypad {
    return _kind==IMKeys && _duration>0 && _samples.length==sizeof(Event) &&
        ((const Event *)_samples.bytes)->kind==KeyKeyboard;
}
- (NSUInteger)count {
    if(_generated){
        // A swipe always reaches its last point while the finger is down.
        if(_kind==IMTap) return 2;
        return 2+(NSUInteger)fmin(IMMacroMaxSteps-2,fmax(1,ceil(_duration*60)));
    }
    return (_replacementKey || self.expandKeypad)?2:_samples.length/sizeof(Event);
}
- (id)copyWithZone:(NSZone *)zone {
    IMMacroStep *s=[[IMMacroStep allocWithZone:zone] init];
    s->_samples=_samples; s->_kind=_kind; s->_originalKey=_originalKey;
    s->_from=_from; s->_to=_to; s->_sampleQuarter=_sampleQuarter; s->_generated=_generated;
    s.delay=_delay; s.duration=_duration; s.scrollScale=_scrollScale;
    s.start=_start; s.end=_end; s.replacementKey=_replacementKey;
    return s;
}
+ (instancetype)fromEvents:(const Event *)events count:(NSUInteger)count quarter:(int)q previous:(double)previous {
    IMMacroStep *s=[self new];
    Event first=events[0],last=events[count-1];
    s->_samples=[NSData dataWithBytes:events length:count*sizeof(Event)];
    s->_sampleQuarter=q;
    s.delay=first.submit-previous;
    s.duration=last.submit-first.submit;
    s.scrollScale=1;
    if(first.kind==Down){
        s->_kind=IMTap;
        s->_from=s.start=displayPoint(first,q);
        s->_to=s.end=displayPoint(last,q);
        for(NSUInteger i=1;i<count;i++){
            CGPoint p=displayPoint(events[i],q);
            if(hypot(p.x-s.start.x,p.y-s.start.y)>.005){ s->_kind=IMDrag; break; }
        }
    }else if(isScroll(first.kind)){
        s->_kind=IMScroll;
        s->_from=s.start=displayPoint(first,q);
    }else{
        s->_kind=IMKeys; s->_originalKey=shortcutForEvent(first);
        for(NSUInteger i=1;i<count;i++){
            if(events[i].kind<=ScrollEnd){ s->_kind=IMMixed; break; }
            if(!isEnd(events[i]) && shortcutForEvent(events[i])!=s->_originalKey) s->_originalKey=0;
        }
    }
    return s;
}
+ (IMMacroStep *)tap {
    return [self tapAt:CGPointMake(.5,.5)];
}
+ (instancetype)tapAt:(CGPoint)point {
    IMMacroStep *s=[self new];
    s->_generated=YES; s->_kind=IMTap;
    s.start=point; s.end=point; s.duration=.08; s.scrollScale=1;
    return s;
}
+ (instancetype)longPressAt:(CGPoint)point {
    IMMacroStep *s=[self tapAt:point];
    s.duration=.65;
    return s;
}
+ (instancetype)dragFrom:(CGPoint)start to:(CGPoint)end {
    IMMacroStep *s=[self tapAt:start];
    s->_kind=IMDrag; s.end=end; s.duration=.35;
    return s;
}
+ (instancetype)keyAtUsage:(uint16_t)usage modifiers:(uint8_t)modifiers {
    if(usage<4 || usage>0xe7) return nil;
    IPBKeyboardState state={0};
    ipbKeyboardSet(&state,usage,true);
    for(unsigned i=0;i<8;i++) if(modifiers&(1<<i)) ipbKeyboardSet(&state,0xe0+i,true);
    Event actions[]={{.kind=KeyboardState,.keyboardUsage=usage,.keyboardState=state},
                     {.kind=KeyboardState,.submit=.08}};
    return [self fromEvents:actions count:2 quarter:0 previous:0];
}
// Apply the same endpoint edits in the canvas and in the saved event stream.
- (CGPoint)editedPoint:(Event)e progress:(double)t {
    if(_generated){
        if(_kind==IMTap) return _start;
        return CGPointMake(_start.x*(1-t)+_end.x*t,_start.y*(1-t)+_end.y*t);
    }
    CGPoint p=displayPoint(e,_sampleQuarter);
    double weight=_kind==IMDrag?t:0;
    p.x=coordinate(p.x+(_start.x-_from.x)*(1-weight)+(_end.x-_to.x)*weight);
    p.y=coordinate(p.y+(_start.y-_from.y)*(1-weight)+(_end.y-_to.y)*weight);
    return p;
}
- (NSArray<NSValue *> *)displayPath {
    if(_kind==IMTap || _kind==IMScroll) return @[[NSValue valueWithPoint:_start]];
    if(_kind!=IMDrag) return @[];
    if(_generated) return @[[NSValue valueWithPoint:_start],[NSValue valueWithPoint:_end]];
    const Event *events=_samples.bytes;
    NSUInteger n=_samples.length/sizeof(Event);
    NSMutableArray *path=[NSMutableArray arrayWithCapacity:n];
    for(NSUInteger i=0;i<n;i++){
        CGPoint p=[self editedPoint:events[i] progress:sampleProgress(events,n,i)];
        [path addObject:[NSValue valueWithPoint:p]];
    }
    return path;
}
+ (NSMutableArray<IMMacroStep *> *)stepsForMacro:(IMActionMacro *)macro {
    NSMutableArray *result=[NSMutableArray array];
    NSMutableData *block=[NSMutableData data];
    BOOL keys=NO,contact=NO;
    double previous=0;
    for(NSUInteger i=0;i<macro.count;i++){
        Event e=[macro step:i];
        [block appendBytes:&e length:sizeof e];
        if(e.kind<=ScrollEnd) contact=!isEnd(e);
        else keys=e.kind==KeyboardState && !ipbKeyboardEmpty(e.keyboardState);
        // A key held over a gesture and a flick followed by inertia must
        // stay together when deleting, copying or reordering.
        if(keys || contact) continue;
        if(isScroll(e.kind) && i+1<macro.count){
            Event next=[macro step:i+1];
            if(isScroll(next.kind) && next.scroll.starts && next.scroll.momentum) continue;
        }
        [result addObject:[self fromEvents:block.bytes count:block.length/sizeof(Event)
                                  quarter:(int)macro.quarter previous:previous]];
        previous=e.submit;
        block.length=0;
    }
    return block.length?nil:result;
}
- (BOOL)writeTo:(Event *)out at:(double)at quarter:(int)q {
    if(!(_delay>=0) || !(_duration>=0) || !(at+_duration<=IMMacroMaxSeconds+1e-8) ||
       !validPoint(_start) || !validPoint(_end) || !(fabs(_scrollScale)<=10)) return NO;
    if(self.expandKeypad && !_replacementKey){
        IPBKeyboardState state={0};
        ipbKeyboardSet(&state,((const Event *)_samples.bytes)->keyboardUsage,true);
        out[0]=(Event){.kind=KeyboardState,.submit=at,.keyboardState=state};
        out[1]=(Event){.kind=KeyboardState,.submit=MIN(IMMacroMaxSeconds,at+_duration)};
        return YES;
    }
    if(_replacementKey){
        if(_kind!=IMKeys || ![IMMacroStep canSendKey:_replacementKey]) return NO;
        out[0]=(Event){.kind=KeyboardState,.submit=at,.keyboardState=chordForKey(_replacementKey)};
        out[1]=(Event){.kind=KeyboardState,.submit=MIN(IMMacroMaxSeconds,at+_duration)};
        return YES;
    }
    const Event *events=_samples.bytes;
    NSUInteger n=self.count;
    if(!n) return NO;
    BOOL moved=_generated || !CGPointEqualToPoint(_start,_from) || (_kind==IMDrag && !CGPointEqualToPoint(_end,_to));
    for(NSUInteger i=0;i<n;i++){
        Event e;
        double t;
        if(_generated){
            e=(Event){.kind=i==0?Down:i==n-1?Up:Move};
            if(_kind==IMTap) t=i;
            else t=i==n-1?1:(double)i/(n-2);
        }else{
            e=events[i]; t=sampleProgress(events,n,i);
        }
        e.submit=MIN(IMMacroMaxSeconds,at+_duration*t);
        if((moved || q!=_sampleQuarter) && (_kind==IMTap || _kind==IMDrag)){
            CGPoint native=ipbRotateUnit([self editedPoint:e progress:t],-q);
            e.x=native.x; e.y=native.y;
            e.mode=_start.y>=1-BottomEdgeFraction?BottomEdge:Touch; e.edgeQuarter=(-q)&3;
        }
        if(_kind==IMScroll){
            if(moved && e.pointerValid){
                e.pointerX=coordinate(e.pointerX+_start.x-_from.x);
                e.pointerY=coordinate(e.pointerY+_start.y-_from.y);
            }
            if(_scrollScale!=1){
                e.scroll.rawX=(int)round(bounded(e.scroll.rawX*_scrollScale,127));
                e.scroll.rawY=(int)round(bounded(e.scroll.rawY*_scrollScale,127));
                e.scroll.accelX=bounded(e.scroll.accelX*_scrollScale,32767.999);
                e.scroll.accelY=bounded(e.scroll.accelY*_scrollScale,32767.999);
            }
        }
        out[i]=e;
    }
    return YES;
}
+ (IMActionMacro *)apply:(NSArray<IMMacroStep *> *)steps toMacro:(IMActionMacro *)macro {
    NSUInteger count=0;
    for(IMMacroStep *step in steps){
        count+=step.count;
        if(!step.count || count>IMMacroMaxSteps) return nil;
    }
    if(!count) return nil;
    NSMutableData *buffer=[NSMutableData dataWithLength:count*sizeof(Event)];
    Event *dest=buffer.mutableBytes;
    double time=0;
    for(IMMacroStep *step in steps){
        time+=step.delay;
        if(![step writeTo:dest at:time quarter:(int)macro.quarter]) return nil;
        dest+=step.count; time+=step.duration;
    }
    return [macro replacingEvents:buffer.bytes count:count];
}
@end
