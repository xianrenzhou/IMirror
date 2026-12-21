#pragma once
#include <stdint.h>

// Shared by the report encoder, Swift HID bridge and the button controller.
enum {
    MirrorConsumerPage=0x0c, MirrorVolumeUp=0xe9, MirrorVolumeDown=0xea, MirrorMediaMute=0xe2,
    MirrorPressMS=80, MirrorReleaseMS=120,
    MirrorTouchReport=9, MirrorKeyboardReport=1, MirrorScrollReport=7, MirrorPointerReport=19,
    MirrorMaxReportBytes=58
};
static inline int mirrorReportLength(uint8_t report){
    switch(report){
        case MirrorTouchReport: return MirrorMaxReportBytes;
        case MirrorKeyboardReport: return 39;
        case MirrorScrollReport: return 21;
        case MirrorPointerReport: return 19;
        default: return 0;
    }
}
