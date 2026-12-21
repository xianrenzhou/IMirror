#pragma once
#import <Foundation/Foundation.h>

// SwiftUI, AppKit and the native session share the main bundle's language.
// English keys also serve as fallback text in standalone test executables.
static inline NSString * _Nonnull MirrorText(NSString * _Nonnull key) {
    return [NSBundle.mainBundle localizedStringForKey:key value:key table:nil];
}
