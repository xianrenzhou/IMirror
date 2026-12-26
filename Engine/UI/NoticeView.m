#import "NoticeView.h"
#import "../Localization.h"

// Local feedback stays above the video without taking clicks or keyboard focus.
@implementation MirrorVolumeTrack
- (void)drawRect:(NSRect)dirty {
    NSRect fill=self.bounds;
    NSColor *ink=NSColor.labelColor;
    [[ink colorWithAlphaComponent:.2] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:fill xRadius:3 yRadius:3] fill];
    fill.size.width=round(NSWidth(fill)*_percent/100.);
    [ink setFill];
    [[NSBezierPath bezierPathWithRoundedRect:fill xRadius:3 yRadius:3] fill];
}
@end

@implementation MirrorNoticeView {
    NSImageView *_icon;
    NSTextField *_caption;
    MirrorVolumeTrack *_track;
    NSRect _content;
    NSUInteger _revision;
    BOOL _composing,_playbackHint;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    self.hidden=YES;
    NSView *row=[[NSView alloc] initWithFrame:self.bounds];
    self.contentView=row;
    _icon=[[NSImageView alloc] initWithFrame:NSZeroRect];
    _icon.symbolConfiguration=[NSImageSymbolConfiguration configurationWithPointSize:15 weight:NSFontWeightSemibold];
    _icon.contentTintColor=NSColor.labelColor;
    _icon.accessibilityElement=NO;
    _caption=[NSTextField wrappingLabelWithString:@""];
    _caption.textColor=NSColor.labelColor;
    _caption.alignment=NSTextAlignmentNatural;
    _track=[[MirrorVolumeTrack alloc] initWithFrame:NSZeroRect];
    [row addSubview:_icon];
    [row addSubview:_track];
    [row addSubview:_caption];
    return self;
}
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)dismiss {
    _revision++;
    _composing=_playbackHint=NO;
    self.hidden=YES;
    _caption.stringValue=@"";
}
- (void)placeIn:(NSRect)content {
    _content=content;
    if(self.hidden) return;
    // During rotation aspect fitting can temporarily produce a thin strip.
    if(NSWidth(content)<240 || NSHeight(content)<110) content=self.superview.bounds;
    CGFloat limit=MAX(1,MIN(_playbackHint?420:360,NSWidth(content)-28));
    CGFloat height=38,width=MIN(200,limit);
    CGFloat start=_icon.hidden ? 13 : 40;
    NSSize text=NSMakeSize(48,18);
    if(_track.hidden){
        CGFloat maxText=MAX(1,limit-start-14);
        text=[_caption.cell cellSizeForBounds:NSMakeRect(0,0,maxText,CGFLOAT_MAX)];
        text.width=MIN(maxText,ceil(text.width)+2);
        text.height=MIN(_playbackHint?MAX(42,NSHeight(content)-36):(_composing?22:60),ceil(text.height));
        width=MIN(limit,start+text.width+14);
        height=MAX(height,text.height+18);
    }
    // The parent is flipped. Keep the home indicator and video controls clear.
    CGFloat bottom=MIN(48,MAX(18,round(NSHeight(content)*.075)));
    CGFloat y=NSMaxY(content)-height-bottom;
    if(_playbackHint) y=NSMinY(content)+MIN(42,MAX(6,NSHeight(content)-height-12));
    self.frame=NSMakeRect(round(NSMidX(content)-width/2),round(y),width,height);
    self.cornerRadius=MIN(19,height/2);
    _icon.frame=NSMakeRect(13,_playbackHint?height-28:round((height-20)/2),20,20);
    if(!_track.hidden){
        CGFloat end=width-text.width-13;
        _track.frame=NSMakeRect(start+2,round((height-6)/2),MAX(1,end-start-9),6);
        start=end;
    }
    _caption.frame=NSMakeRect(start,round((height-text.height)/2),text.width,text.height);
}
- (NSRect)candidateAnchor {
    return self.hidden?NSMakeRect(12,MAX(8,NSHeight(self.superview.bounds)-34),1,22):
        [_caption convertRect:_caption.bounds toView:self.superview];
}
- (void)present:(NSString *)message symbol:(NSString *)symbol level:(NSInteger)level {
    [self present:message symbol:symbol level:level detail:nil];
}
- (void)present:(NSString *)message symbol:(NSString *)symbol level:(NSInteger)level detail:(NSString *)detail {
    _playbackHint=detail.length>0;
    NSUInteger revision=++_revision;
    BOOL volume=level>=0;
    _icon.image=symbol?[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]:nil;
    _icon.hidden=!_icon.image;
    _track.hidden=!volume;
    if(volume){ _track.percent=level; _track.needsDisplay=YES; }
    _caption.font=volume?[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightSemibold]:
        [NSFont systemFontOfSize:_composing?15:13 weight:NSFontWeightMedium];
    _caption.maximumNumberOfLines=_playbackHint?0:((_composing || volume)?1:3);
    _caption.lineBreakMode=_composing?NSLineBreakByTruncatingHead:NSLineBreakByWordWrapping;
    _caption.alignment=volume?NSTextAlignmentRight:NSTextAlignmentNatural;
    if(_playbackHint){
        NSMutableParagraphStyle *heading=[NSMutableParagraphStyle new];
        heading.paragraphSpacing=3;
        NSMutableAttributedString *copy=[[NSMutableAttributedString alloc] initWithString:[message stringByAppendingString:@"\n"]
            attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],
                         NSParagraphStyleAttributeName:heading,NSForegroundColorAttributeName:NSColor.labelColor}];
        [copy appendAttributedString:[[NSAttributedString alloc] initWithString:detail
            attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12],NSForegroundColorAttributeName:NSColor.labelColor}]];
        _caption.attributedStringValue=copy;
    }else _caption.stringValue=message;
    BOOL animate=!_composing && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    BOOL enter=self.hidden || self.alphaValue<1;
    self.hidden=NO;
    [self placeIn:_content];
    if(animate && enter){
        self.alphaValue=0;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx){
            ctx.duration=.13; self.animator.alphaValue=1;
        } completionHandler:nil];
    }else self.alphaValue=1;
    // A new key repeat replaces the current value and extends its lifetime.
    // Marked text stays visible until the input method commits or cancels it.
    if(_composing) return;
    NSTimeInterval duration=_playbackHint?6.5:volume?1.2:(NSHeight(self.frame)>40?3:1.8);
    __weak MirrorNoticeView *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(duration*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        MirrorNoticeView *view=weakSelf;
        if(!view || view->_revision!=revision) return;
        if(!animate){ [view dismiss]; return; }
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx){
            ctx.duration=.18; view.animator.alphaValue=0;
        } completionHandler:^{
            if(view->_revision==revision) [view dismiss];
        }];
    });
}
- (void)showPlaybackHintForDevice:(NSString *)family {
    if(_composing) return;
    NSString *detail=[NSString stringWithFormat:MirrorText(@"If you see only video, use playback controls on your %@. To control it on Mac, choose Controls → Wireless Mode → Standard Wi-Fi."),family];
    [self present:MirrorText(@"App may not mirror playback controls") symbol:@"info.circle.fill" level:-1 detail:detail];
}
- (void)dismissPlaybackHint {
    if(_playbackHint) [self dismiss];
}
- (void)showMessage:(NSString *)message symbol:(NSString *)symbol {
    if(!_composing) [self present:message symbol:symbol level:-1];
}
- (void)showVolume:(NSInteger)percent {
    if(_composing) return;
    NSString *symbol=percent<34?@"speaker.wave.1.fill":percent<67?@"speaker.wave.2.fill":@"speaker.wave.3.fill";
    [self present:[NSString stringWithFormat:@"%ld%%",(long)percent] symbol:symbol level:percent];
}
- (void)showComposition:(NSString *)text {
    if(!text.length){ [self dismiss]; return; }
    _composing=YES;
    [self present:text symbol:nil level:-1];
}
@end
