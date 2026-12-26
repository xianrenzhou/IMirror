#pragma once
#import "DirectDecoder.h"
#import "DirectIdentity.h"
typedef NS_ENUM(NSInteger,IMDirectEvent) {
    IMDirectReady, IMDirectPIN, IMDirectVideo, IMDirectEnded, IMDirectFailed, IMDirectWrongDevice
};

@interface IMDirectStream : NSObject
@property(nonatomic,readonly) NSString *receiverName;
@property(nonatomic,readonly) uint64_t bytes;
@property(nonatomic,copy) void (^event)(IMDirectEvent,NSString *);
+ (BOOL)installed;
- (instancetype)initWithFamily:(NSString *)family name:(NSString *)name identifier:(NSString *)identifier frame:(MirrorFrameHandler)frame;
- (void)start;
- (void)stop;
@end
