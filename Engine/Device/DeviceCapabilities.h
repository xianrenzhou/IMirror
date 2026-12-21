#pragma once
#import <Foundation/Foundation.h>

// Swift discovery and the native engine use the same feature decisions.
// The keyboard policy is independent of physical keyboard attachment success:
// iPadOS interprets raw keys even when only the shared HID keyboard is available.
typedef struct {
    bool deviceKeyboard;
    bool phasedUSBWheel;
    bool interfaceRotation;
    bool migrateLegacySound;
    bool linkedSound;
    CGFloat radiusFraction, maximumRadius;
} MirrorDeviceCapabilities;

static inline MirrorDeviceCapabilities mirrorCapabilities(NSString * _Nonnull family) {
    BOOL tablet=[family isEqualToString:@"iPad"];
    BOOL phone=[family isEqualToString:@"iPhone"];
    return (MirrorDeviceCapabilities){
        .deviceKeyboard=tablet, .phasedUSBWheel=tablet, .interfaceRotation=phone,
        .migrateLegacySound=tablet, .linkedSound=tablet || phone,
        .radiusFraction=phone ? .12 : .044, .maximumRadius=phone ? 56 : 24
    };
}
