import Foundation

@main struct SessionPolicyTests {
    static func main() {
        let id = UUID().uuidString, other = UUID().uuidString
        let start = LaunchRequest.device(id, .select)
        let resume = LaunchRequest.device(id, .resume)
        let fallback = LaunchRequest.device(id, .standard)
        let handoff = LaunchRequest.device(id, .handoff)
        let smooth = LaunchRequest.videoRate(id, 6)
        for plan in [start, resume, handoff, fallback, smooth, .automatic, .choose] {
            precondition(LaunchRequest.parse(plan.arguments, optionHeld: false) == plan)
            precondition(LaunchRequest.parse(plan.arguments, optionHeld: true) == .choose)
        }
        precondition(LaunchRequest.parse(["--resume","wrong"], optionHeld: false) == .automatic)
        precondition(LaunchRequest.parse(["--bogus",id], optionHeld: false) == .automatic)
        precondition(LaunchRequest.parse(["--select",id.lowercased()], optionHeld: false) == start)
        for plan in [start, resume, handoff, fallback, smooth] {
            precondition(plan.next(after: 0, active: id, selected: nil, uptime: 1) == nil)
            for code in [0, MirrorConnectionLost] {
                precondition(plan.next(after: code, active: id, selected: other, uptime: 1) == .device(other, .select))
            }
            precondition(plan.next(after: MirrorReconnectTransport, active: id, selected: nil, uptime: 1) == handoff)
            precondition(plan.next(after: MirrorShutdownTimeout, active: id, selected: other, uptime: 60) == nil)
        }
        for rate: Int32 in [60,40,30,20,6,4,2] {
            let choice = LaunchRequest.videoRate(id, rate)
            precondition(start.next(after: MirrorReconnectRate, active: id, selected: nil, uptime: 10, rate: rate) == choice)
            precondition(LaunchRequest.parse(choice.arguments, optionHeld: false) == choice)
            precondition(choice.isReconnecting && choice.target == id)
            precondition(choice.arguments == ["--video-mbps",String(rate),id])
            precondition(LaunchRequest.parse(["--wireless-mbps",String(rate),id], optionHeld: false) == choice)
            precondition(choice.videoMbps(for: id) == rate)
            precondition(choice.videoMbps(for: other) == 0)
        }
        for bad in ["0","-1","10","61","2147483649","4.2"] {
            precondition(LaunchRequest.parse(["--video-mbps",bad,id], optionHeld: false) == .choose)
            precondition(LaunchRequest.parse(["--wireless-mbps",bad,id], optionHeld: false) == .choose)
        }
        precondition(start.videoMbps(for: id) == 0)
        precondition(handoff.videoMbps(for: id) == 0)
        precondition(start.next(after: MirrorReconnectStandard, active: id, selected: nil, uptime: 1) == fallback)
        precondition(fallback.next(after: MirrorReconnectStandard, active: id, selected: nil, uptime: 1) == nil)
        precondition(start.next(after: MirrorConnectionLost, active: id, selected: nil, uptime: 1) == resume)
        precondition(resume.next(after: MirrorConnectionLost, active: id, selected: nil, uptime: 30) == nil)
        precondition(resume.next(after: MirrorConnectionLost, active: id, selected: nil, uptime: 31) == resume)
        precondition(handoff.isReconnecting && resume.isReconnecting && !start.isReconnecting && !fallback.isReconnecting)
        precondition(handoff.next(after: MirrorConnectionLost, active: id, selected: nil, uptime: 1) == resume)
        var cadence = TransportPoll(generation: 7)
        precondition(cadence.ticks == 16 && !cadence.changed(to: 7))
        precondition(cadence.changed(to: 8))
        for _ in 0..<5 {
            precondition(cadence.ticks == 2 && !cadence.changed(to: 8))
            cadence.queried()
        }
        precondition(cadence.ticks == 16 && cadence.changed(to: 9))
        cadence.confirmed()
        precondition(cadence.ticks == 16)
        let transition = HandoffPolicy(started: 42)
        precondition(transition.retryDelay(at: 42) == 180 && transition.retryDelay(at: 44) == 380)
        precondition(transition.retryDelay(at: 47) == 750 && transition.retryDelay(at: 51) == nil)
        print("启动参数、切换目标、断线重连限制和单次视频回退通过")
    }
}
