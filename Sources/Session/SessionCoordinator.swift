import Combine
import Foundation

@MainActor
protocol SelectionPresentation: AnyObject {
    var panelVisible: Bool { get }
    func showPanel()
    func showReconnect(_ target: String)
    func finishHandoff()
    func focusWindow(_ owner: pid_t) -> Bool
    func openWindow(_ id: String) async throws
    func dismiss(_ id: String?)
    func sessionReady()
}

/// One independent selection flow per initial window or switch sheet.
/// Invalidate the generation on every change of intent so late discovery or
/// input setup cannot commit a superseded selection.
@MainActor
final class SessionCoordinator: ObservableObject {
    weak var presentation: (any SelectionPresentation)?
    @Published private(set) var devices: [DeviceProfile] = []
    @Published private(set) var scanning = true
    @Published private(set) var launching = false
    @Published private(set) var error: MirrorError?
    @Published private(set) var editing: DeviceProfile?
    @Published private(set) var wirelessStatus: WirelessDiscovery.Status?
    @Published private(set) var otherWindows: Set<String> = []
    private(set) var selection: MirrorSession?
    private(set) var current: DeviceProfile?
    private(set) var newWindow = false
    var launch: LaunchRequest { plan.launch }

    private let manager = MirrorDeviceManager()
    private let wireless = WirelessDiscovery()
    private let reservations = DeviceReservations.shared
    private var reservedID: String?
    private var request = 0
    private var refresh: Task<Void, Never>?
    private var plan = SessionPlan()
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start(_ launch: LaunchRequest) {
        reservations.restoreAfterRestart(launch.target)
        plan = SessionPlan(launch, at: now)
        if let target = launch.target, !prepare(target, separate: false) { return }
        if plan.handoff != nil, let target = launch.target {
            presentation?.showReconnect(target)
            NSLog("Mirror reconnect begin")
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(HandoffPolicy.duration))
                guard let self, plan.handoff != nil, selection == nil else { return }
                showPanel(force: true)
            }
        }
        search()
    }

    func startSwitch(from active: DeviceProfile, separate: Bool) {
        current = active
        newWindow = separate
        plan = SessionPlan(.choose)
        devices = [active]
        search()
    }

    func updateCurrent(_ live: DeviceProfile) {
        guard live.id == current?.id else { return }
        current = live
        if let index = devices.firstIndex(where: { $0.id == live.id }) { devices[index] = live }
    }

    private func showPanel(force: Bool = false) {
        if let handoff = plan.handoff {
            if !force && handoff.retryDelay(at: now) != nil && error != .reservation { return }
            plan.finishHandoff()
            presentation?.finishHandoff()
        }
        presentation?.showPanel()
    }

    private func invalidateSearch() {
        request += 1
        scanning = false
        refresh?.cancel()
        wireless.stop()
    }

    func cancel() {
        invalidateSearch()
        releaseReservation()
        presentation?.dismiss(nil)
    }

    func search() {
        guard !launching, editing == nil else { return }
        refresh?.cancel()
        request += 1
        let token = request
        scanning = true
        let target = launch.target
        if launch == .choose { showPanel() }
        Task {
            try? await Task.sleep(for: .seconds(1))
            if request == token && scanning && !launching { showPanel() }
        }
        Task {
            let result: Result<[DeviceProfile], Error>
            do { result = .success(try await manager.discover(only: target)) }
            catch { result = .failure(error) }
            guard token == request, !launching else { return }
            scanning = false
            switch result {
            case .failure(let problem):
                devices = []
                error = (problem as? MirrorError) ?? .discovery
            case .success(let list):
                if error != .tunnel { error = nil }
                otherWindows = Set(list.compactMap { profile in
                    (try? reservations.otherOwner(profile.id)) == nil ? nil : profile.id
                })
                devices = MirrorDeviceManager.rows(list, active: current)
                let ready = devices.filter(\.ready)
                if launch != .choose, ready.count == 1 { open(ready[0]); return }
                if ready.count > 1 { plan.launch = .choose }
                findWireless()
                if !devices.contains(where: \.canRequestTunnel) { plan.clearFailures() }
            }
            showPanel()
            scheduleSearch(after: plan.scanDelay(at: now))
        }
    }

    private func findWireless() {
        var excluded = otherWindows
        if let current { excluded.insert(current.id) }
        wirelessStatus = wireless.search(devices, excluding: excluded, previous: wirelessStatus,
                                         expired: plan.probeExpired, onStart: { plan.startedProbe() },
                                         onFailure: { [weak self] in self?.wirelessStatus = .denied })
        if wirelessStatus == nil { plan.clearedProbe() }
        if wirelessStatus == .denied { showPanel(force: true) }
    }

    private func scheduleSearch(after milliseconds: Int) {
        refresh?.cancel()
        refresh = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(milliseconds)) } catch { return }
            guard let self, !Task.isCancelled, !launching else { return }
            if plan.handoff != nil || presentation?.panelVisible == true { search() }
        }
    }

    private func connectionFailed(_ profile: DeviceProfile) {
        launching = false
        error = .tunnel
        switch plan.failedToOpen(profile.id, at: now) {
        case .handoff(let delay): scheduleSearch(after: delay)
        case .choose:
            showPanel()
            releaseReservation()
            scheduleSearch(after: 3000)
        case .retryTarget(let delay):
            showPanel()
            scheduleSearch(after: delay)
        case .stop: showPanel()
        }
    }

    func chooseAnother() {
        invalidateSearch()
        releaseReservation()
        launching = false
        error = nil
        wirelessStatus = nil
        plan.clearFailures()
        plan.launch = .choose
        search()
    }

    func editWireless(_ profile: DeviceProfile) {
        guard profile.supportsWirelessHint, !launching else { return }
        invalidateSearch()
        editing = profile
    }

    func finishEditing(_ address: String? = nil) {
        guard let profile = editing else { return }
        if let address {
            wireless.remember(address.isEmpty ? nil : address, for: profile)
            if !address.isEmpty && current == nil { plan.launch = .device(profile.id, .select) }
        }
        editing = nil
        plan.clearFailures()
        wirelessStatus = nil
        plan.clearedProbe()
        search()
    }

    private func releaseReservation() {
        if let reservedID { reservations.release(reservedID) }
        reservedID = nil
    }

    private func showWindowError(_ problem: MirrorError) {
        launching = false
        error = problem
        showPanel()
    }

    // Check again at click time. A device can become busy between two scans.
    // A separate window reserves its own device in the child process.
    private func prepare(_ id: String, separate: Bool) -> Bool {
        do {
            if let owner = try reservations.otherOwner(id, reserve: !separate) {
                guard presentation?.focusWindow(owner) == true else { throw MirrorError.reservation }
                cancel()
                return false
            }
            if !separate { reservedID = id }
            return true
        } catch {
            showWindowError(.reservation)
            return false
        }
    }

    func open(_ profile: DeviceProfile, separately: Bool = false) {
        guard !launching, profile.id != current?.id, profile.ready || otherWindows.contains(profile.id) else { return }
        invalidateSearch()
        wirelessStatus = nil
        error = nil
        let separate = current != nil && (newWindow || separately)
        guard prepare(profile.id, separate: separate) else { return }
        guard profile.ready else {
            releaseReservation()
            search()
            return
        }
        launching = true
        let token = request
        if separate {
            Task {
                guard request == token else { return }
                do {
                    try await presentation?.openWindow(profile.id)
                    if request == token { cancel() }
                } catch {
                    if request == token { showWindowError(.newWindow) }
                }
            }
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if request == token && launching && selection == nil { showPanel() }
        }
        let fast = plan.handoff?.retryDelay(at: now) != nil && launch.target == profile.id
        Task {
            do {
                let connection = try await manager.connect(profile, freshlyDiscovered: fast)
                guard token == request else { return }
                let live = connection.profile
                let input = try await DeviceInput(for: live, attachKeyboard: current == nil)
                guard token == request else { input.detachKeyboard(); return }
                if current != nil {
                    // Keep the new device's reservation until the process restarts.
                    invalidateSearch()
                    presentation?.dismiss(live.id)
                    return
                }
                selection = MirrorSession(connection: connection, input: input, launch: launch)
                if plan.handoff != nil { NSLog("Mirror reconnect tunnel ready usb=%d", live.wired ? 1 : 0) }
                presentation?.sessionReady()
            } catch {
                if token == request { connectionFailed(profile) }
            }
        }
    }
}
