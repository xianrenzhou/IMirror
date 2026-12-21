import Foundation

/// Only the device ID, launch mode and optional rate cross a restart.
/// Input, sockets and buffers stay behind.
enum LaunchRequest: Equatable {
    enum Mode: String {
        case select = "--select", resume = "--resume", handoff = "--handoff"
        case standard = "--standard-video"
    }
    case automatic, choose
    case device(String, Mode)
    case videoRate(String, Int32)

    static func parse(_ arguments: [String], optionHeld: Bool) -> Self {
        if optionHeld || arguments.contains("--choose") { return .choose }
        if arguments.first == "--video-mbps" || arguments.first == "--wireless-mbps" {
            guard arguments.count == 3, let rate = Int32(arguments[1]), mirrorVideoRateSupported(rate),
                  let id = UUID(uuidString: arguments[2]) else { return .choose }
            return .videoRate(id.uuidString, rate)
        }
        guard arguments.count == 2, let mode = Mode(rawValue: arguments[0]),
              let id = UUID(uuidString: arguments[1]) else { return .automatic }
        return .device(id.uuidString, mode)
    }

    var arguments: [String] {
        switch self {
        case .automatic: []
        case .choose: ["--choose"]
        case let .device(id, mode): [mode.rawValue, id]
        case let .videoRate(id, rate): ["--video-mbps", String(rate), id]
        }
    }

    var target: String? {
        if case let .videoRate(id, _) = self { return id }
        if case let .device(id, _) = self { return id }
        return nil
    }

    var isRecovery: Bool {
        if case .device(_, .resume) = self { return true }
        return false
    }

    var isReconnecting: Bool {
        if case .device(_, .handoff) = self { return true }
        if case .videoRate = self { return true }
        return isRecovery
    }

    // The same device may switch between USB and Wi-Fi while reopening.
    func videoMbps(for id: String) -> Int32 {
        guard case let .videoRate(target, rate) = self, target == id,
              mirrorVideoRateSupported(rate) else { return 0 }
        return rate
    }

    func next(after code: Int, active: String, selected: String?, uptime: TimeInterval, rate: Int32 = 0) -> Self? {
        if let selected, code == 0 || code == MirrorConnectionLost {
            return .device(selected, .select)
        }
        switch code {
        case MirrorReconnectRate where mirrorVideoRateSupported(rate): return .videoRate(active, rate)
        case MirrorReconnectTransport: return .device(active, .handoff)
        case MirrorReconnectStandard where self != .device(active, .standard):
            return .device(active, .standard)
        case MirrorConnectionLost where !isRecovery || uptime > 30:
            return .device(active, .resume)
        default: return nil
        }
    }
}
