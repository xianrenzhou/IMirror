#pragma once
#import <AppKit/AppKit.h>
@interface IMDirectPanel : NSView
+ (NSString *)playbackHint;
@property(nonatomic,copy) BOOL (^press)(uint32_t, dispatch_block_t);
@property(nonatomic,copy) void (^cancel)(void);
- (instancetype)initWithReceiver:(NSString *)receiver;
- (void)cancelFill;
- (void)showCode:(NSString *)code;
@end
