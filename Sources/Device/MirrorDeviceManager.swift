import Foundation

enum MirrorError: Error, LocalizedError {
    case missingService, discovery, tunnel, reservation, newWindow
    var errorDescription: String? {
        switch self {
        case .missingService: return "此 Mac 缺少 CoreDevice。请使用 Xcode 27 完成开发者组件安装。"
        case .discovery: return "无法读取设备列表，请检查 Apple CoreDevice 服务和设备连接。"
        case .reservation: return "无法确认这台设备的镜像窗口。请稍后重新选择设备。"
        case .newWindow: return "无法打开新窗口。请确认应用仍在原位置，然后重试。"
        case .tunnel: return "请解锁目标设备，确认两台设备连接同一 Wi‑Fi，或用 USB 连接后重试。"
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
