import Foundation

/// A slow CoreDevice query must not block tunnel loss detection, USB address
/// learning or cancellation. All three tasks belong to this session.
@MainActor
final class ConnectionMonitor {
    private let watcher: Task<Void, Never>
    private var polling: Task<Void, Never>?
    private var reader: Task<Void, Never>?

    init(_ selected: DeviceProfile, tunnel: Tunnel,
         onChange: @escaping @MainActor @Sendable (DeviceProfile) -> Void) {
        watcher = Task.detached(priority: .utility) {
            var missing = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                let gone = !tunnel.stillBound
                if gone && missing {
                    await MainActor.run {
                        if !Task.isCancelled { MirrorTunnelRemoved(selected.id) }
                    }
                    return
                }
                missing = gone
            }
        }
        learnAddress(for: selected)
        polling = Task.detached(priority: .utility) { [weak self] in
            let manager = MirrorDeviceManager()
            var cadence = TransportPoll(generation: MirrorUSBGeneration())
            var active = selected
            while !Task.isCancelled {
                for _ in 0..<cadence.ticks {
                    do { try await Task.sleep(for: .milliseconds(125)) } catch { return }
                    if cadence.changed(to: MirrorUSBGeneration()) { break }
                }
                cadence.queried()
                guard !Task.isCancelled else { return }
                let observed = try? manager.listed(only: selected.id).first
                guard let live = active.transportChange(observed) else { continue }
                active = live
                cadence.confirmed()
                await MainActor.run { [weak self] in
                    guard !Task.isCancelled, let self else { return }
                    onChange(live)
                    self.learnAddress(for: live)
                }
            }
        }
    }

    private func learnAddress(for profile: DeviceProfile) {
        reader?.cancel()
        reader = nil
        guard profile.wired else { return }
        reader = Task.detached(priority: .utility) {
            var policy = CablePolicy()
            while !Task.isCancelled && policy.shouldRead(profile) {
                if let ip = USBAddress.read(profile) {
                    await MainActor.run {
                        if !Task.isCancelled { WirelessDiscovery.saveLearned(ip, for: profile) }
                    }
                    return
                }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    func cancel() {
        polling?.cancel()
        watcher.cancel()
        reader?.cancel()
    }
}
