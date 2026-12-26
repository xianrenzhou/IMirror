#pragma once
#import "../Media/MediaSession.h"

// The receiver provides one Annex B access unit per message. This decoder
// owns its VideoToolbox session on the reader queue.
@interface IMDirectDecoder : NSObject
- (instancetype)initWithFrames:(MirrorFrameHandler)frame;
- (BOOL)decode:(NSData *)unit hevc:(BOOL)hevc;
- (void)close;
@end
