import Foundation

// Spend a few seconds looking for only the active device. Keep slow retries
// and the ordinary chooser available if the phone stays offline.
struct HandoffPolicy {
    static let duration: TimeInterval = 9
    let started: TimeInterval

    func retryDelay(at now: TimeInterval) -> Int? {
        let elapsed = now - started
        guard elapsed < Self.duration else { return nil }
        if elapsed < 2 { return 180 }
        if elapsed < 5 { return 380 }
        return 750
    }
}

// Each tick is 125 ms. An attachment may precede the new CoreDevice record.
// Check promptly after the event, then go back to the two-second interval.
struct TransportPoll {
    private var generation: UInt64
    private var remaining = 0

    init(generation: UInt64) { self.generation = generation }
    var ticks: Int { remaining > 0 ? 2 : 16 }

    mutating func changed(to latest: UInt64) -> Bool {
        guard latest != generation else { return false }
        generation = latest
        remaining = 5
        return true
    }
    mutating func queried() { remaining = max(0, remaining - 1) }
    mutating func confirmed() { remaining = 0 }
}
