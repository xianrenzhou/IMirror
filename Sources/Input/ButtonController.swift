import Foundation
@preconcurrency import CoreDevice

/// One tap owns its down, release and barrier on the bounded button worker.
/// A late or uncertain down must still get its matching release, never a retry.
struct ButtonController {
    let send: (Int, Int, Bool) throws -> Void
    let wait: (UInt32) -> Void
    let barrier: () -> Void

    func tap(_ code: Int, page: Int = MirrorConsumerPage) -> Bool {
        var failed = false
        do {
            try send(page, code, true)
            wait(UInt32(MirrorPressMS) * 1000)
        } catch { failed = true }
        do { try send(page, code, false) } catch { failed = true }
        wait(UInt32(MirrorReleaseMS) * 1000)
        barrier()
        return !failed
    }

    func setMediaMute(_ muted: Bool, allowed: () -> Bool) -> Int32 {
        guard allowed(), tap(MirrorVolumeUp) else { return -1 }
        // Normalize the toggle and balance an increment even during shutdown.
        guard tap(MirrorVolumeDown) else { return -2 }
        if muted {
            guard allowed(), tap(MirrorMediaMute) else { return -3 }
        }
        return 0
    }
}

extension ButtonController {
    init(service: any HIDButton) {
        self.init(send: { page, code, down in
            try service.sendCustomButton(usagePage: page, usageCode: code, state: down ? .down : .up)
        }, wait: { usleep($0) }, barrier: { service.sendBarrier() })
    }
}

@_cdecl("MirrorTapButton")
func tapButton(_ handle: UnsafeRawPointer, _ page: Int, _ code: Int) -> Int32 {
    deviceInput(handle).buttons.tap(code, page: page) ? 0 : -1
}

@_cdecl("MirrorSetDeviceMediaMute")
func setDeviceMute(_ handle: UnsafeRawPointer, _ muted: Int32, _ deadline: Double,
                   _ allowed: @convention(c) (Double) -> Int32) -> Int32 {
    deviceInput(handle).buttons.setMediaMute(muted != 0) { allowed(deadline) != 0 }
}
