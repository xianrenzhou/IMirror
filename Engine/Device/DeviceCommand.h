#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
enum { MirrorDevicePayloadLimit=2*1024*1024 };
BOOL MirrorDeviceToolAvailable(void);
NSData * _Nullable MirrorQueryDevices(NSArray<NSString *> *arguments);

// A session owns its serial control client. Discovery uses a short-lived
// client for each independent request, so shutdown never cancels a scan.
@interface MirrorDeviceCommand : NSObject
- (instancetype)initWithIdentifier:(NSString *)identifier;
- (nullable NSDictionary *)control:(NSArray<NSString *> *)arguments failure:(NSString * _Nullable * _Nonnull)failure;
- (nullable NSData *)clipboard:(NSArray<NSString *> *)arguments input:(nullable NSData *)input
                      failure:(NSString * _Nullable * _Nonnull)failure;
- (nullable NSDictionary *)displayInfo:(NSString * _Nullable * _Nonnull)failure;
- (void)cancel;
@end

// Immutable JSON from a single device. The picker can await this read on a
// background executor and keep its window responsive during service outages.
NS_SWIFT_SENDABLE
@interface MirrorInitialDisplay : NSObject
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSDictionary *metadata;
- (nullable instancetype)initWithIdentifier:(NSString *)identifier;
- (instancetype)init NS_UNAVAILABLE;
@end
NS_ASSUME_NONNULL_END
