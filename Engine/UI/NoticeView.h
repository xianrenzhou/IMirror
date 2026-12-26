#pragma once
#import <AppKit/AppKit.h>

@interface MirrorVolumeTrack : NSView
@property(nonatomic) NSInteger percent;
@end

@interface MirrorNoticeView : NSGlassEffectView
- (void)showMessage:(NSString *)message symbol:(NSString *)symbol;
- (void)showVolume:(NSInteger)percent;
- (void)showPlaybackHintForDevice:(NSString *)family;
- (void)dismissPlaybackHint;
- (void)showComposition:(NSString *)text;
- (void)placeIn:(NSRect)content;
- (void)dismiss;
- (NSRect)candidateAnchor;
@end
