import AppKit

/// The active session owns the chosen target. A presenter can request a
/// switch, but never closes the engine or supplies its restart parameters.
@MainActor
protocol SessionEvents: AnyObject {
    func updateConnection(_ live: DeviceProfile)
    func beginSwitch(in window: NSWindow, active: DeviceProfile, separate: Bool,
                     onSelect: @escaping (String) -> Void)
    func finishHandoff()
}

/// One active device per process. A switch probes the next device without
/// attaching a second keyboard or starting a second set of media workers.
@MainActor
final class MirrorSession {
    private(set) var profile: DeviceProfile
    private let tunnel: Tunnel
    private let initialDisplay: MirrorInitialDisplay
    private let input: DeviceInput
    private let launch: LaunchRequest
    private var nextID: String?

    init(connection: DeviceConnection, input: DeviceInput, launch: LaunchRequest) {
        profile = connection.profile
        tunnel = connection.tunnel
        initialDisplay = connection.display
        self.input = input
        self.launch = launch
    }

    func run(events: any SessionEvents) -> (code: Int, next: LaunchRequest?) {
        let monitor = ConnectionMonitor(profile, tunnel: tunnel) { [weak self, weak events] live in
            guard let self else { return }
            self.profile = live
            MirrorUpdateTransport(live.id, live.transport, self.tunnel.carries(live))
            events?.updateConnection(live)
        }
        defer {
            monitor.cancel()
            events.finishHandoff()
            input.detachKeyboard()
        }

        let started = ProcessInfo.processInfo.systemUptime
        let id = profile.id
        let result = withExtendedLifetime(input) {
            MirrorRun(initialDisplay, tunnel.interface, tunnel.host, tunnel.peer, profile.name, profile.family.rawValue,
                      profile.transport, launch == .device(id, .standard), launch.videoMbps(for: id),
                      Unmanaged.passUnretained(input).toOpaque()) { [weak self, weak events] parent, separate in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    events?.beginSwitch(in: parent, active: self.profile, separate: separate) { [weak self] id in
                        guard let self else { return }
                        self.nextID = id
                        MirrorFinishSwitch()
                    }
                }
            }
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        let next = launch.next(after: Int(result.code), active: id, selected: nextID, uptime: elapsed,
                               rate: result.requestedMbps)
        return (Int(result.code), next)
    }
}
