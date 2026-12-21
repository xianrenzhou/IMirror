import Foundation
@preconcurrency import CoreDevice
import CoreDeviceUtilities
import UniversalHID

// Created once per launch, retained until all senders are drained. The AppKit
// worker serializes calls to each service and never retries an uncertain event.
final class DeviceInput: @unchecked Sendable {
    let hid: any UniversalHIDService
    let buttons: ButtonController

    private let keyboardID: UInt64?

    init(for profile: DeviceProfile, attachKeyboard: Bool = false) async throws {
        let manager = DeviceManager.shared
        await manager.waitForPostPluginLoadCheckIn()
        guard let key = UUID(uuidString:profile.id), let device = manager.devices[key] else {
            throw MirrorError.tunnel
        }
        hid = try await device.getImplementation(for: CapabilityStaticMember<UniversalHIDServiceCapability>.universalHidService)
        let service = try await device.getImplementation(for: CapabilityStaticMember<HIDDeviceCapability>.button)
        buttons = ButtonController(service: service)
        if attachKeyboard && profile.capabilities.deviceKeyboard {
            keyboardID = await Self.attach(to: hid)
            NSLog("Mirror hardware keyboard %@", keyboardID == nil ? "unavailable" : "attached")
        } else {
            keyboardID = nil
        }
    }

    // Leave the shared software keyboard and other clients' devices untouched.
    static func keyboardDescriptor(excluding occupied: Set<UInt64>) -> HIDServiceDescriptor? {
        for slot in 1...15 {
            let id = HIDServiceID.keyboard(identifier: UInt64(slot))
            guard id.isKeyboard, id.id != HIDServiceID.mainKeyboard.id,
                  !occupied.contains(id.id) else { continue }
            var descriptor = HIDServiceDescriptor.mainKeyboard()
            descriptor.serviceID = id
            _ = descriptor.setSoftwareKeyboard(false)
            guard descriptor.isBackBoardHardwareKeyboard && !descriptor.isBackBoardSoftwareKeyboard,
                  descriptor.serviceID.id == id.id else { return nil }
            return descriptor
        }
        return nil
    }

    private static func attach(to hid: any UniversalHIDService) async -> UInt64? {
        do {
            let existing = try await hid.fetchConnectedServiceDescriptors()
            let occupied = Set(existing.map { $0.serviceID.id })
            guard let keyboard = keyboardDescriptor(excluding: occupied) else { return nil }
            let id = try await hid.createService(descriptor: keyboard)
            guard id.id == keyboard.serviceID.id, !occupied.contains(id.id) else { return nil }
            if let active = try? await hid.fetchConnectedServiceDescriptors(),
               active.contains(where: { $0.serviceID.id == id.id && $0.isBackBoardHardwareKeyboard }) {
                return id.id
            }
            try? await hid.removeService(id)
        } catch {}
        return nil
    }

    var keyboardService: HIDServiceID {
        if let keyboardID { return HIDServiceID(id: keyboardID) }
        return .mainKeyboard
    }

    // Called only after the engine has drained key releases. Keep termination
    // bounded when USB or Wi-Fi disappeared during a session.
    func detachKeyboard() {
        guard let keyboardID else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) { [self] in
            defer { done.signal() }
            do {
                try await hid.removeService(HIDServiceID(id: keyboardID))
                NSLog("Mirror hardware keyboard detached")
            } catch {
                NSLog("Mirror hardware keyboard unavailable during detach")
            }
        }
        if done.wait(timeout: .now() + 1.5) == .timedOut {
            NSLog("Mirror hardware keyboard detach timeout")
        }
    }

    static func report(_ bytes: UnsafeBufferPointer<UInt8>) -> HIDReport {
        var report = HIDReport(bitCount: bytes.count * 8, id: ReportID(rawValue:bytes[0]))
        for (i,byte) in bytes.enumerated() where i > 0 && byte != 0 {
            for b in 0..<8 where (byte >> b) & 1 == 1 { report[i*8 + b] = 1 }
        }
        return report
    }
}

func deviceInput(_ handle: UnsafeRawPointer) -> DeviceInput {
    Unmanaged<DeviceInput>.fromOpaque(handle).takeUnretainedValue()
}

@_cdecl("MirrorSendReport")
func sendReport(_ handle: UnsafeRawPointer, _ bytes: UnsafePointer<UInt8>, _ display: UInt32) -> Int32 {
    let size = Int(mirrorReportLength(bytes[0]))
    guard size > 0 else { return -1 }
    let service: HIDServiceID
    switch Int(bytes[0]) {
    case MirrorTouchReport: service = .touchscreen(displayID: display)
    case MirrorKeyboardReport: service = deviceInput(handle).keyboardService
    case MirrorScrollReport, MirrorPointerReport: service = .touchscreenGesture
    default: return -1
    }
    do {
        let report = DeviceInput.report(UnsafeBufferPointer(start:bytes, count:size))
        try deviceInput(handle).hid.sendReport(report, to: service)
        return 0
    } catch { return -1 }
}

@_cdecl("MirrorBarrier")
func barrier(_ handle: UnsafeRawPointer) -> Int32 {
    deviceInput(handle).hid.sendBarrier()
    return 0
}
