#import <Foundation/Foundation.h>
#include "Session/SessionResult.h"
#include "Media/QualityPolicy.h"
#include "Input/InputProtocol.h"
#import "Connection/Transport.h"
#import "Device/DeviceCapabilities.h"
#import "Device/DeviceCommand.h"
@class NSWindow;
NS_ASSUME_NONNULL_BEGIN
static inline NSString *MirrorApplicationName(void) {
    return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleDisplayName"] ?: @"IMirror";
}
NSWindow * _Nullable MirrorReconnectWindow(NSString *identifier);
void MirrorFinishSwitch(void);
void MirrorTunnelRemoved(NSString *identifier);
void MirrorUpdateTransport(NSString *identifier, MirrorTransport transport, BOOL sameTunnel);
uint32_t MirrorReadWiFiIPv4(int fd);
uint64_t MirrorUSBGeneration(void);
// Both fields cross the Swift boundary together. No session data has to be
// queried after shutdown to determine the next launch.
typedef struct { int code; int32_t requestedMbps; } MirrorRunResult;
MirrorRunResult MirrorRun(MirrorInitialDisplay *initial, NSString *interface, NSString *host, NSString *peer, NSString *displayName, NSString *family, MirrorTransport transport, BOOL compatibleVideo, int32_t videoMbps, const void *input, void (^choose)(NSWindow *, BOOL));
NS_ASSUME_NONNULL_END
