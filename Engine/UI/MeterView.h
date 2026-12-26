#pragma once
#import <AppKit/AppKit.h>

// Main-thread snapshot. The socket is borrowed only to bind the counter.
// Direct streams supply their cumulative byte count instead.
typedef struct {
    BOOL closing,direct;
    uint64_t displayed,received,longGaps,bytes;
    int socket;
} MirrorMeterSnapshot;
typedef MirrorMeterSnapshot (^MirrorMeterSource)(void);

@interface MirrorMeterView : NSView
- (instancetype)initWithFrame:(NSRect)frame source:(MirrorMeterSource)source;
@property(copy) void (^onStall)(void);
- (void)resetHealth;
@end
