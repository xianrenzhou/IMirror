import Foundation
import Darwin
@preconcurrency import CoreDevice

/// Short-lived child of the mirror itself. A stalled or incompatible
/// Instruments service must never keep a USB mirror from opening.
enum USBAddress {
    static let argument = "--read-usb-wifi"

    static func runHelper(_ identifier: String) -> Never {
        signal(SIGPIPE, SIG_IGN)
        signal(SIGALRM, SIG_DFL)
        alarm(6)
        guard let id = UUID(uuidString: identifier),
              let profile = try? MirrorDeviceManager().listed(only: identifier).first,
              profile.wired, profile.ready else { exit(1) }
        Task { @MainActor in
            let manager = DeviceManager.shared
            await manager.waitForPostPluginLoadCheckIn()
            guard let device = manager.devices[id] else { exit(1) }
            do {
                let socket: FileHandle = try await withCheckedThrowingContinuation { sink in
                    device.createSocket(toServiceNamed: "com.apple.instruments.dtservicehub", completingOn: nil) { @Sendable result in
                        sink.resume(with: result)
                    }
                }
                let value = withExtendedLifetime(socket) { MirrorReadWiFiIPv4(socket.fileDescriptor) }
                try? socket.close()
                guard value != 0 else { exit(1) }
                let bytes = withUnsafeBytes(of: value.bigEndian) { Data($0) }
                try FileHandle.standardOutput.write(contentsOf: bytes)
                exit(0)
            } catch { exit(1) }
        }
        dispatchMain()
    }

    static func read(_ profile: DeviceProfile) -> String? {
        let task = Process(), pipe = Pipe()
        task.executableURL = Bundle.main.executableURL
        task.arguments = [argument, profile.id]
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.standardOutput = pipe
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, data.count == 4 else { return nil }
        let ip = data.map(String.init).joined(separator: ".")
        guard WirelessRoute.find(ip) != nil,
              let current = try? MirrorDeviceManager().listed(only: profile.id).first,
              current.ready, current.wired else { return nil }
        return ip
    }
}
