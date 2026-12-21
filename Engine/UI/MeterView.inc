#include "../Media/VideoMeter.h"
#include "../Media/WirelessHealth.h"

// This is a sibling of the video, so the overlay is neither rotated with the
// device nor included in the device screenshot. Only main-thread code updates it.
@interface MirrorMeterView : NSView
@property(copy) void (^onStall)(void);
- (void)resetHealth;
@end

@implementation MirrorMeterView {
    NSTextField *_framesLabel,*_rateLabel;
    MirrorVideoCounter *_counter;
    MirrorRateSample _frames,_bytes;
    WirelessHealth _health;
    NSTimer *_timer;
    NSUInteger _sequence;
}
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)resetHealth { _health=(WirelessHealth){0}; _sequence++; }

- (NSTextField *)metric:(NSString *)text frame:(NSRect)frame color:(NSColor *)color {
    NSTextField *label=[NSTextField labelWithString:text];
    label.font=[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightSemibold];
    label.textColor=color;
    label.alignment=NSTextAlignmentCenter;
    label.frame=frame;
    [self addSubview:label];
    return label;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    self.wantsLayer=YES;
    self.layer.cornerRadius=13;
    self.layer.backgroundColor=[NSColor colorWithSRGBRed:.035 green:.063 blue:.10 alpha:.82].CGColor;
    self.layer.borderColor=[NSColor colorWithWhite:1 alpha:.22].CGColor;
    self.layer.borderWidth=.5;
    _framesLabel=[self metric:@"— FPS" frame:NSMakeRect(4,5,67,16)
                        color:[NSColor colorWithSRGBRed:.54 green:.96 blue:.84 alpha:1]];
    _rateLabel=[self metric:@"— Mbps" frame:NSMakeRect(72,5,96,16) color:NSColor.whiteColor];
    CALayer *divider=[CALayer layer];
    divider.frame=CGRectMake(71,7,1,12);
    divider.backgroundColor=[NSColor colorWithWhite:1 alpha:.3].CGColor;
    [self.layer addSublayer:divider];
    return self;
}
- (void)refreshMeter {
    double time=nowSec();
    double fps=mirrorRate(&_frames,mirror.frames.displayed,time,YES);
    if(!self.hidden) _framesLabel.stringValue=!isfinite(fps)?@"— FPS":fps>0 && fps<.5?@"<1 FPS":
        [NSString stringWithFormat:@"%.0f FPS",fps];
    NSUInteger current=++_sequence;
    if(!self.hidden && (!_bytes.valid || time-_bytes.time>2.5)) _rateLabel.stringValue=@"— Mbps";
    __weak MirrorMeterView *weakSelf=self;
    [_counter sample:^(BOOL valid,uint64_t bytes){
        MirrorMeterView *meter=weakSelf;
        if(!meter || meter->_sequence!=current) return;
        double now=nowSec();
        double rate=mirrorRate(&meter->_bytes,bytes,now,valid);
        if(!meter.hidden) meter->_rateLabel.stringValue=mirrorVideoRateText(rate);
        if(!meter.onStall) return;
        if(!(meter.window.occlusionState & NSWindowOcclusionStateVisible) || meter.window.attachedSheet){
            [meter resetHealth];
            return;
        }
        pthread_mutex_lock(&mirror.frames.lock);
        uint64_t frames=mirror.frames.received,gaps=mirror.frames.longGaps;
        pthread_mutex_unlock(&mirror.frames.lock);
        if(mirrorSuggestSmooth(&meter->_health,now,rate,frames,gaps)) meter.onStall();
    }];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [_timer invalidate]; _timer=nil;
    [_counter invalidate]; _counter=nil;
    [self resetHealth];
    if(!self.window) return;
    _frames=(MirrorRateSample){0}; _bytes=(MirrorRateSample){0};
    _counter=[[MirrorVideoCounter alloc] initWithSocket:mirrorVideoSocket()];
    [self refreshMeter];
    __weak MirrorMeterView *weakSelf=self;
    _timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){
        MirrorMeterView *meter=weakSelf;
        if(!meter || mirror.closing){ [timer invalidate]; return; }
        [meter refreshMeter];
    }];
    _timer.tolerance=.04;
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}
- (void)dealloc { [_timer invalidate]; }
@end
