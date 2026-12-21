import AppKit

/// One active device per process. A switch probes the next device without
/// attaching a second keyboard or starting a second set of media workers.
@MainActor
final class MirrorSession {
    private(set) var profile: DeviceProfile
    private let tunnel: Tunnel
    private let initialDisplay: MirrorInitialDisplay
    private let input: DeviceInput

    init(connection: DeviceConnection, input: DeviceInput) {
        profile = connection.profile
        tunnel = connection.tunnel
        initialDisplay = connection.display
        self.input = input
    }

    func run(with picker: DevicePicker) -> (code: Int, next: LaunchRequest?) {
        let monitor = ConnectionMonitor(profile, tunnel: tunnel) { [weak self, weak picker] live in
            guard let self else { return }
            self.profile = live
            MirrorUpdateTransport(live.id, live.transport, self.tunnel.carries(live))
            picker?.updateConnection(live)
        }
        defer {
            monitor.cancel()
            picker.finishHandoff()
            input.detachKeyboard()
        }

        let started = ProcessInfo.processInfo.systemUptime
        let launch = picker.launch
        let id = profile.id
        let code = withExtendedLifetime(input) {
            MirrorRun(initialDisplay, tunnel.interface, tunnel.host, tunnel.peer, profile.name, profile.family.rawValue,
                      profile.transport, launch == .device(id, .standard), launch.videoMbps(for: id),
                      Unmanaged.passUnretained(input).toOpaque()) { [weak picker] parent, separate in
                MainActor.assumeIsolated { picker?.beginSwitch(in: parent, separate: separate) }
            }
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        let next = launch.next(after: Int(code), active: id, selected: picker.nextID, uptime: elapsed,
                               rate: MirrorRequestedVideoMbps())
        return (Int(code), next)
    }
}
