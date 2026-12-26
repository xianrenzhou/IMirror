#pragma once
#import <Foundation/Foundation.h>

// One local receiver per paired CoreDevice. A label is public, never an
// authentication token. UxPlay owns the receiver key and verifies the peer.
@interface IMDirectIdentity : NSObject
@property(nonatomic,readonly) NSURL *directory;
@property(nonatomic,readonly) NSString *label;
- (instancetype)initWithIdentifier:(NSString *)identifier root:(NSURL *)root;
+ (instancetype)forDevice:(NSString *)identifier;
- (BOOL)prepare;
- (BOOL)rememberClient:(NSData *)key;
- (BOOL)hasPairing;
- (BOOL)forget;
@end
