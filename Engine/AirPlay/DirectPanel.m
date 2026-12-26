#import "DirectPanel.h"
#import "../Localization.h"

@implementation IMDirectPanel {
    NSImageView *_icon;
    NSTextField *_title,*_detail,*_code,*_hint;
    NSImageView *_info;
    NSButton *_back,*_fill;
    NSUInteger _codeRevision;
    double _fillUntil;
    NSArray<NSButton *> *_buttons;
}
+ (NSString *)playbackHint {
    return MirrorText(@"Some apps keep playback controls on your device. Switch to Standard Wi-Fi to use them on your Mac.");
}
- (BOOL)isFlipped { return YES; }
- (NSTextField *)label:(NSString *)text size:(CGFloat)size {
    NSTextField *label=[NSTextField wrappingLabelWithString:text];
    label.font=[NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    label.alignment=NSTextAlignmentCenter;
    [self addSubview:label];
    return label;
}
- (instancetype)initWithReceiver:(NSString *)receiver {
    if((self=[super initWithFrame:NSZeroRect])){
        self.wantsLayer=YES;
        self.layer.backgroundColor=[NSColor colorWithSRGBRed:.06 green:.077 blue:.11 alpha:1].CGColor;
        self.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        _icon=[NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"airplayvideo" accessibilityDescription:nil]];
        _icon.symbolConfiguration=[NSImageSymbolConfiguration configurationWithPointSize:34 weight:NSFontWeightRegular];
        _icon.contentTintColor=NSColor.systemTealColor;
        [self addSubview:_icon];
        _title=[self label:receiver size:20];
        _title.font=[NSFont systemFontOfSize:20 weight:NSFontWeightSemibold];
        _detail=[self label:MirrorText(@"On your device, open Control Center → Screen Mirroring and select the name above.") size:13];
        _detail.textColor=NSColor.secondaryLabelColor;
        _info=[NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"info.circle" accessibilityDescription:nil]];
        _info.contentTintColor=NSColor.systemTealColor;
        _info.accessibilityElement=NO;
        [self addSubview:_info];
        _hint=[self label:IMDirectPanel.playbackHint size:12];
        _hint.alignment=NSTextAlignmentNatural;
        _hint.textColor=NSColor.secondaryLabelColor;
        _code=[self label:@"" size:25];
        _code.font=[NSFont monospacedDigitSystemFontOfSize:25 weight:NSFontWeightSemibold];
        NSMutableArray *keys=[NSMutableArray array];
        for(unsigned i=0;i<12;i++){
            NSString *text=i<10?[NSString stringWithFormat:@"%u",(i+1)%10]:i==10?@"⌫":@"↵";
            NSButton *button=[NSButton buttonWithTitle:text target:self action:@selector(digit:)];
            button.tag=i<10?30+i:i==10?42:40;
            button.bezelStyle=NSBezelStyleRegularSquare;
            button.refusesFirstResponder=YES;
            button.hidden=YES;
            [self addSubview:button];[keys addObject:button];
        }
        _buttons=keys;
        _fill=[NSButton buttonWithTitle:MirrorText(@"Autofill Code") target:self action:@selector(autofill:)];
        _fill.refusesFirstResponder=YES;
        _fill.hidden=YES;
        [self addSubview:_fill];
        _back=[NSButton buttonWithTitle:MirrorText(@"Use Standard Wi-Fi") target:self action:@selector(cancelDirect:)];
        [self addSubview:_back];
    }
    return self;
}
- (void)cancelDirect:(id)sender { if(self.cancel) self.cancel(); }
- (void)digit:(NSButton *)sender {
    if(_code.stringValue.length==4 && sender.enabled && self.press && self.press((uint32_t)sender.tag,nil))
        _fill.enabled=NO; // Never append an entire code after manual entry.
}
- (void)fillDigit:(NSUInteger)index revision:(NSUInteger)revision {
    if(revision!=_codeRevision || _code.stringValue.length!=4) return;
    if(index<4 && self.press && NSProcessInfo.processInfo.systemUptime<_fillUntil){
        unichar digit=[_code.stringValue characterAtIndex:index];
        uint32_t usage=digit=='0'?39:30+(digit-'1');
        __weak IMDirectPanel *panel=self;
        if(self.press(usage,^{ [panel fillDigit:index+1 revision:revision]; })) return;
        if(!index) _fill.enabled=YES;
    }
    for(NSButton *b in _buttons) b.enabled=YES;
}
- (void)cancelFill {
    _codeRevision++;
    for(NSButton *b in _buttons) b.enabled=YES;
}
- (void)autofill:(id)sender {
    if(_fill.hidden || !_fill.enabled || _code.stringValue.length!=4) return;
    _fill.enabled=NO;
    for(NSButton *b in _buttons) b.enabled=NO;
    _fillUntil=NSProcessInfo.processInfo.systemUptime+4;
    [self fillDigit:0 revision:_codeRevision];
}
- (void)showCode:(NSString *)code {
    if(code && (code.length!=4 || ![code canBeConvertedToEncoding:NSASCIIStringEncoding] ||
       [code rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound)) code=nil;
    if(code && [code isEqualToString:_code.stringValue]) return;
    _codeRevision++;
    _fill.hidden=!code;
    _fill.enabled=code!=nil;
    // Only the initial discovery screen needs the hint. Leave the keypad
    // and its safety instructions unobstructed during code entry.
    _hint.hidden=YES;
    _info.hidden=YES;
    _code.stringValue=code?:@"";
    for(NSButton *b in _buttons){b.hidden=!code;b.enabled=YES;}
    _detail.stringValue=code?MirrorText(@"Before autofilling, check that the AirPlay code field is open and empty on your device."):MirrorText(@"Connecting via AWDL…");
    self.needsLayout=YES;
}
- (void)layout {
    [super layout];
    CGFloat w=NSWidth(self.bounds),h=NSHeight(self.bounds),width=MIN(380,w-20),x=(w-width)/2;
    BOOL pin=_code.stringValue.length!=0;
    if(!_hint.hidden){
        [_back sizeToFit];
        _code.hidden=YES;
        CGFloat hintWidth=width-28;
        CGFloat detailHeight=ceil([_detail.cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height)+2;
        CGFloat hintHeight=ceil([_hint.cell cellSizeForBounds:NSMakeRect(0,0,hintWidth,CGFLOAT_MAX)].height)+2;
        CGFloat gap=h<230?7:14;
        CGFloat total=26+4+detailHeight+gap+hintHeight+gap+NSHeight(_back.frame);
        _icon.hidden=h<total+74;
        if(!_icon.hidden) total+=56;
        CGFloat y=MAX(2,floor((h-total)/2));
        if(!_icon.hidden){_icon.frame=NSMakeRect(x,y,width,46);y+=56;}
        _title.frame=NSMakeRect(x,y,width,26);y+=30;
        _detail.frame=NSMakeRect(x,y,width,detailHeight);y+=detailHeight+gap;
        _info.frame=NSMakeRect(x+3,y,16,16);
        _hint.frame=NSMakeRect(x+24,y,hintWidth,hintHeight);y+=hintHeight+gap;
        _back.frameOrigin=NSMakePoint(round((w-NSWidth(_back.frame))/2),y);
        return;
    }
    [_back sizeToFit];
    [_fill sizeToFit];
    BOOL compact=h<240;
    _title.font=[NSFont systemFontOfSize:compact?15:20 weight:NSFontWeightSemibold];
    _detail.font=[NSFont systemFontOfSize:compact?11:13];
    CGFloat titleH=compact?20:28,step=compact?25:32,rowH=MAX(30,NSHeight(_fill.frame));
    CGFloat detailH=ceil([_detail.cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height)+2;
    CGFloat total=titleH+detailH+NSHeight(_back.frame)+(pin?rowH+2*step:0)+(compact?10:23);
    _icon.hidden=h<total+70;
    if(!_icon.hidden) total+=53;
    CGFloat y=MAX(2,floor((h-total)/2));
    if(!_icon.hidden){_icon.frame=NSMakeRect(x,y,width,46);y+=53;}
    _title.frame=NSMakeRect(x,y,width,titleH);y+=titleH+2;
    _detail.frame=NSMakeRect(x,y,width,detailH);y+=detailH+(compact?2:6);
    _code.hidden=!pin;
    if(pin){
        _code.font=[NSFont monospacedDigitSystemFontOfSize:compact?20:24 weight:NSFontWeightSemibold];
        CGFloat groupX=round((w-81-NSWidth(_fill.frame))/2);
        _code.frame=NSMakeRect(groupX,y+2,72,rowH-2);
        _fill.frameOrigin=NSMakePoint(groupX+81,y+floor((rowH-NSHeight(_fill.frame))/2));
        y+=rowH+(compact?2:7);
        for(int i=0;i<12;i++){
            int k=i<5?i:i<10?i+1:i==10?5:11;
            _buttons[i].frame=NSMakeRect(x+(k%6)*width/6,y+(k/6)*step,width/6-2,step-2);
        }
        y+=step*2;
    }
    _back.frameOrigin=NSMakePoint(round((w-NSWidth(_back.frame))/2),y+(compact?3:8));
}
@end
