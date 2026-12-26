// Both editors use the device's logical points, independent of Mac window size.
@implementation IMMacroRadiusControl {
    NSSlider *_slider;
    NSTextField *_value;
}
- (instancetype)initWithRadius:(double)radius {
    if(!(self=[super initWithFrame:NSZeroRect])) return nil;
    self.orientation=NSUserInterfaceLayoutOrientationHorizontal;
    self.alignment=NSLayoutAttributeCenterY;
    self.spacing=8;
    _slider=[NSSlider sliderWithValue:radius minValue:0 maxValue:IMMacroMaxJitterRadius target:self action:@selector(adjust:)];
    _slider.continuous=YES;
    _slider.accessibilityLabel=MirrorText(@"Random offset");
    _slider.toolTip=MirrorText(@"Maximum radius in device points. A drag keeps the same offset from start to finish.");
    _value=[NSTextField labelWithString:@""];
    _value.font=[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    _value.alignment=NSTextAlignmentRight;
    [self addArrangedSubview:_slider]; [self addArrangedSubview:_value];
    [_slider.widthAnchor constraintEqualToConstant:142].active=YES;
    [_value.widthAnchor constraintEqualToConstant:54].active=YES;
    self.radius=radius;
    return self;
}
- (void)setRadius:(double)radius {
    _radius=MAX(0,MIN(IMMacroMaxJitterRadius,radius));
    _slider.doubleValue=_radius;
    _value.stringValue=_radius>0?[NSString stringWithFormat:MirrorText(@"%@ pt"),@(_radius)]:MirrorText(@"Off");
    if(_onChange) _onChange(_radius);
}
- (void)adjust:(NSSlider *)sender { self.radius=round(sender.doubleValue); }
@end
