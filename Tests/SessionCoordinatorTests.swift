import Foundation

// Run the selection coordinator's timing and recovery decisions without
// sleeping, launching AppKit, querying CoreDevice or opening a device lock.
@main struct SessionCoordinatorTests {
    static func main() {
        let device = UUID().uuidString
        let other = UUID().uuidString

        var automatic = SessionPlan()
        precondition(automatic.scanDelay(at: 0) == 3000)
        precondition(automatic.failedToOpen(device, at: 1) == .retryTarget(2500))
        precondition(automatic.launch == .device(device, .select))
        precondition(automatic.failedToOpen(device, at: 4) == .retryTarget(5000))
        precondition(automatic.failedToOpen(device, at: 9) == .retryTarget(7500))
        precondition(automatic.failedToOpen(device, at: 17) == .stop)
        automatic.clearFailures()
        precondition(automatic.failedToOpen(device, at: 18) == .retryTarget(2500))

        var chooser = SessionPlan(.choose)
        for _ in 0..<5 {
            precondition(chooser.failedToOpen(other, at: 1) == .choose)
            precondition(chooser.launch == .choose)
        }
        chooser.startedProbe()
        for _ in 0..<5 {
            precondition(!chooser.probeExpired)
            precondition(chooser.scanDelay(at: 1) == 750)
        }
        precondition(chooser.probeExpired && chooser.scanDelay(at: 5) == 3000)
        chooser.startedProbe()
        chooser.clearedProbe()
        precondition(chooser.scanDelay(at: 6) == 3000)

        for launch in [LaunchRequest.device(device, .handoff), .device(device, .resume), .videoRate(device, 20)] {
            var reconnect = SessionPlan(launch, at: 10)
            precondition(reconnect.failedToOpen(device, at: 10) == .handoff(180))
            precondition(reconnect.failedToOpen(device, at: 12) == .handoff(380))
            precondition(reconnect.failedToOpen(device, at: 15) == .handoff(750))
            precondition(reconnect.failedToOpen(device, at: 19) == .retryTarget(2500))
            precondition(reconnect.launch == launch)
            reconnect.finishHandoff()
            precondition(reconnect.scanDelay(at: 20) == 3000)
        }
        var interrupted = SessionPlan(.device(device, .handoff), at: 100)
        interrupted.startedProbe()
        precondition(interrupted.scanDelay(at: 101) == 180)
        interrupted.finishHandoff()
        precondition(interrupted.scanDelay(at: 101) == 750)
        interrupted.launch = .choose
        precondition(interrupted.failedToOpen(other, at: 101) == .choose)
        print("设备选择、自动重试上限、无线探测和重连优先级通过")
    }
}
