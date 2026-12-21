import Foundation

enum MirrorError: Error, LocalizedError {
    case missingService, discovery, tunnel, reservation, newWindow
    var errorDescription: String? {
        switch self {
        case .missingService: return MirrorText("CoreDevice is missing. Install the device support components in Xcode 27.")
        case .discovery: return MirrorText("Couldn’t list devices. Check Apple CoreDevice and the device connection.")
        case .reservation: return MirrorText("Couldn’t identify this device’s window. Try selecting the device again.")
        case .newWindow: return MirrorText("Couldn’t open a new window. Check that IMirror is still in its original location and try again.")
        case .tunnel: return MirrorText("Unlock the device and connect it to the same Wi-Fi network as this Mac, or connect over USB.")
        }
    }
}

struct DeviceConnection: Sendable {
    let profile: DeviceProfile
    let tunnel: Tunnel
    let display: MirrorInitialDisplay

    // CoreDevice may keep reporting a usable tunnel while the remote
    // display service is still down. Keep retries in the picker in that case.
    fileprivate init(_ profile: DeviceProfile, _ tunnel: Tunnel) throws {
        guard let display = MirrorInitialDisplay(identifier: profile.id), tunnel.carries(profile) else {
            throw MirrorError.tunnel
        }
        self.profile = profile
        self.tunnel = tunnel
        self.display = display
    }
}

struct MirrorDeviceManager: Sendable {
    // A scan may complete after a handoff. The active session owns its row.
    static func rows(_ found: [DeviceProfile], active: DeviceProfile?) -> [DeviceProfile] {
        guard let active else { return found }
        return [active] + found.filter { $0.id != active.id }
    }

    private func query(_ arguments: [String]) throws -> [DeviceProfile] {
        guard MirrorDeviceToolAvailable() else { throw MirrorError.missingService }
        guard let data = MirrorQueryDevices(arguments) else { throw MirrorError.discovery }
        return try DeviceProfile.parse(data)
    }

    @concurrent func connect(_ profile: DeviceProfile, freshlyDiscovered: Bool = false) async throws -> DeviceConnection {
        // A pinned automatic reconnect just queried CoreDevice. Require the
        // matching host interface too. Clicked rows may be stale, so requery.
        if freshlyDiscovered, profile.ready, profile.transport != .unknown,
           let peer = profile.address, let tunnel = Tunnel(peer: peer) {
            return try DeviceConnection(profile, tunnel)
        }
        let result = try query(["device", "info", "details", "--device", profile.id])
        guard let current = result.first(where: { $0.id == profile.id && $0.ready }),
              let peer = current.address, let tunnel = Tunnel(peer: peer) else { throw MirrorError.tunnel }
        return try DeviceConnection(current, tunnel)
    }

    func listed(only identifier: String? = nil) throws -> [DeviceProfile] {
        var devices = try query(["list", "devices"])
        if let identifier { devices.removeAll { $0.id.caseInsensitiveCompare(identifier) != .orderedSame } }
        return devices
    }

    @concurrent func discover(only identifier: String? = nil) async throws -> [DeviceProfile] {
        var devices = try listed(only: identifier)
        // A paired device may be visible over Bonjour or USB with no active
        // tunnel. Only ask CoreDevice to connect when it reports a live route.
        // A USB record can also cache disabled mode across a device reboot.
        for i in devices.indices where devices[i].canRequestTunnel {
            let id = devices[i].id
            if let live = try? query(["device", "info", "details", "--device", id]),
               let fresh = live.first(where: { $0.id == id }) {
                devices[i] = fresh
            }
        }
        return devices
    }
}
