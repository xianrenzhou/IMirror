import Foundation

/// Startup and retry decisions use the caller's monotonic clock. No timers,
/// device services, reservation locks or windows are needed to evaluate them.
struct SessionPlan {
    enum Recovery: Equatable {
        case handoff(Int)
        case choose
        case retryTarget(Int)
        case stop
    }

    var launch: LaunchRequest
    private(set) var handoff: HandoffPolicy?
    private var failedOpens = 0
    private var quickPolls = 0

    init(_ launch: LaunchRequest = .automatic, at now: TimeInterval = 0) {
        self.launch = launch
        if launch.isReconnecting, launch.target != nil { handoff = HandoffPolicy(started: now) }
    }

    mutating func finishHandoff() { handoff = nil }

    var probeExpired: Bool { quickPolls == 0 }
    mutating func startedProbe() { quickPolls = 5 }
    mutating func clearedProbe() { quickPolls = 0 }
    mutating func clearFailures() { failedOpens = 0 }

    mutating func scanDelay(at now: TimeInterval) -> Int {
        defer { quickPolls = max(quickPolls - 1, 0) }
        return handoff?.retryDelay(at: now) ?? (quickPolls > 0 ? 750 : 3000)
    }

    // CoreDevice may publish the old tunnel for several seconds. Keep the
    // active target pinned in automatic mode. A chooser never auto-opens it.
    mutating func failedToOpen(_ id: String, at now: TimeInterval) -> Recovery {
        if let delay = handoff?.retryDelay(at: now) { return .handoff(delay) }
        if launch == .choose { return .choose }
        guard failedOpens < 3 else { return .stop }
        failedOpens += 1
        if launch.target == nil { launch = .device(id, .select) }
        return .retryTarget(2500 * failedOpens)
    }
}
