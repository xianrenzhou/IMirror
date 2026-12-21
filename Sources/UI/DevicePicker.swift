import AppKit
import SwiftUI

@MainActor
final class DevicePicker: NSObject, NSApplicationDelegate, ObservableObject, NSWindowDelegate {
    @Published private(set) var devices: [DeviceProfile] = []
    @Published private(set) var scanning = true
    @Published private(set) var error: MirrorError?
    @Published private(set) var editing: DeviceProfile?
    @Published private(set) var wirelessStatus: WirelessDiscovery.Status?
    private let wireless = WirelessDiscovery()
    private var quickPolls = 0
    private var failedOpens = 0
    private(set) var launch = LaunchRequest.automatic
    private let manager = MirrorDeviceManager()
    private(set) var selection: MirrorSession?
    private var panel: NSWindow?
    private var reconnectWindow: NSWindow?
    private var handoff: HandoffPolicy?
    private var retryDelay: Int? {
        handoff?.retryDelay(at: ProcessInfo.processInfo.systemUptime)
    }
    @Published private(set) var launching = false
    private weak var parentWindow: NSWindow?
    private var picker: DevicePicker?
    private(set) var current: DeviceProfile?
    private(set) var newWindow = false
    @Published private(set) var otherWindows: Set<String> = []
    private let reservations = DeviceReservations.shared
    private var reservedID: String?
    private(set) var nextID: String?
    private var completion: ((String?) -> Void)?
    private var request = 0
    private var refresh: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        let arguments = Array(CommandLine.arguments.dropFirst())
        launch = .parse(arguments, optionHeld: arguments.isEmpty && NSEvent.modifierFlags.contains(.option))
        reservations.restoreAfterRestart(launch.target)
        if let target = launch.target, !prepare(target, separate: false) { return }
        if launch.isReconnecting, let target = launch.target {
            beginHandoff(target)
        }
        search()
    }

    private func beginHandoff(_ target: String) {
        handoff = HandoffPolicy(started: ProcessInfo.processInfo.systemUptime)
        if let window = MirrorReconnectWindow(target) {
            reconnectWindow = window
            window.delegate = self
            window.title = MirrorText("Reconnecting")
            let bounds = window.frame
            let view = NSHostingView(rootView: ReconnectView())
            view.sizingOptions = []
            window.contentView = view
            window.setFrame(bounds, display: true)
            window.makeKeyAndOrderFront(nil)
        }
        NSLog("Mirror reconnect begin")
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(HandoffPolicy.duration))
            guard let self, handoff != nil, selection == nil else { return }
            showPanel(force: true)
        }
    }

    func finishHandoff() {
        handoff = nil
        reconnectWindow?.delegate = nil
        reconnectWindow?.orderOut(nil)
        reconnectWindow = nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !launching && panel != nil { showPanel(); search() }
        return true
    }

    func updateConnection(_ live: DeviceProfile) {
        if let picker {
            picker.current = live
            if let index = picker.devices.firstIndex(where: { $0.id == live.id }) {
                picker.devices[index] = live
            }
        }
    }

    func beginSwitch(in window: NSWindow, separate: Bool) {
        guard let active = selection?.profile, picker == nil, window.attachedSheet == nil else { return }
        let child = DevicePicker()
        picker = child
        child.parentWindow = window
        child.current = active
        child.newWindow = separate
        child.launch = .choose
        child.devices = [active]
        child.completion = { [weak self] selected in
            self?.picker = nil
            if let selected {
                self?.nextID = selected
                MirrorFinishSwitch()
            }
        }
        child.search()
    }

    private func invalidateSearch() {
        request += 1
        scanning = false
        refresh?.cancel()
        wireless.stop()
    }

    private func dismiss(_ id: String?) {
        invalidateSearch()
        if id == nil { releaseReservation() }
        guard let finish = completion else { return }
        completion = nil
        if let window = panel, let parent = window.sheetParent { parent.endSheet(window) }
        panel = nil
        finish(id)
    }

    func cancel() {
        if current != nil { dismiss(nil) }
        else { NSApp.terminate(nil) }
    }

    func windowWillClose(_ notification: Notification) {
        cancel()
    }

    private func installMenu() {
        let menu = NSMenu()
        let appItem = menu.addItem(withTitle: MirrorApplicationName(), action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(format: MirrorText("About %@"), MirrorApplicationName()), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(format: MirrorText("Quit %@"), MirrorApplicationName()), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = menu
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
            try? await Task.sleep(for: .milliseconds(1000))
            if request == token && scanning && !launching { showPanel() }
        }
        Task { [self] in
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
                if ready.count > 1 { launch = .choose }
                findWireless()
                if !devices.contains(where: \.canRequestTunnel) { failedOpens = 0 }
            }
            showPanel()
            scheduleSearch(after: retryDelay ?? (quickPolls > 0 ? 750 : 3000))
            quickPolls = max(quickPolls - 1, 0)
        }
    }

    private func findWireless() {
        var excluded = otherWindows
        if let current { excluded.insert(current.id) }
        wirelessStatus = wireless.search(devices, excluding: excluded, previous: wirelessStatus,
                                         expired: quickPolls == 0, onStart: { quickPolls = 5 },
                                         onFailure: { [weak self] in self?.wirelessStatus = .denied })
        if wirelessStatus == nil { quickPolls = 0 }
        if wirelessStatus == .denied { showPanel(force: true) }
    }

    private func scheduleSearch(after milliseconds: Int) {
        refresh?.cancel()
        refresh = Task {
            do { try await Task.sleep(for: .milliseconds(milliseconds)) } catch { return }
            if !Task.isCancelled && !launching && (handoff != nil || panel?.isVisible == true) { search() }
        }
    }

    private func connectionFailed(_ profile: DeviceProfile) {
        launching = false
        error = .tunnel
        if let retryDelay {
            scheduleSearch(after: retryDelay)
            return
        }
        showPanel()
        // During a cable handoff CoreDevice can publish the old tunnel for
        // several seconds. Recheck only the selected device, never replay input.
        if launch == .choose { releaseReservation(); scheduleSearch(after: 3000); return }
        guard failedOpens < 3 else { return }
        failedOpens += 1
        if launch.target == nil { launch = .device(profile.id, .select) }
        scheduleSearch(after: 2500 * failedOpens)
    }

    func chooseAnother() {
        invalidateSearch()
        releaseReservation()
        launching = false
        error = nil
        failedOpens = 0
        wirelessStatus = nil
        launch = .choose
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
            if !address.isEmpty && current == nil {
                launch = .device(profile.id, .select)
            }
        }
        editing = nil
        failedOpens = 0
        wirelessStatus = nil
        quickPolls = 0
        search()
    }

    private func showPanel(force: Bool = false) {
        if handoff != nil {
            if !force && retryDelay != nil && error != .reservation { return }
            finishHandoff()
        }
        if panel == nil {
            let controller = NSHostingController(rootView: SelectionView(model: self))
            let window = NSWindow(contentViewController: controller)
            window.title = MirrorApplicationName()
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask = current == nil ? [.titled, .closable, .miniaturizable, .fullSizeContentView] : [.titled, .fullSizeContentView]
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.delegate = self
            if current == nil { window.center() }
            panel = window
        }
        guard let window = panel, !window.isVisible, window.sheetParent == nil else { return }
        if current != nil {
            parentWindow?.beginSheet(window)
        } else {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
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
    // The child process, not this picker, reserves a separate window's device.
    private func prepare(_ id: String, separate: Bool) -> Bool {
        do {
            if let owner = try reservations.otherOwner(id, reserve: !separate) {
                guard MirrorWindows.focus(owner) else { throw MirrorError.reservation }
                if current != nil { dismiss(nil) }
                else { NSApp.terminate(nil) }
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
            guard let parentWindow else { dismiss(nil); return }
            Task {
                guard request == token else { return }
                do {
                    try await MirrorWindows.open(profile.id, beside: parentWindow)
                    if request == token { dismiss(nil) }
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
        let fast = retryDelay != nil && launch.target == profile.id
        Task {
            do {
                let connection = try await manager.connect(profile, freshlyDiscovered: fast)
                guard token == request else { return }
                let live = connection.profile
                let input = try await DeviceInput(for: live, attachKeyboard: current == nil)
                guard token == request else { input.detachKeyboard(); return }
                if current != nil {
                    dismiss(live.id)
                    return
                }
                selection = MirrorSession(connection: connection, input: input)
                if handoff != nil { NSLog("Mirror reconnect tunnel ready usb=%d", live.wired ? 1 : 0) }
                panel?.delegate = nil
                panel?.orderOut(nil)
                panel = nil
                NSApp.stop(nil)
                if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero,
                    modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(event,atStart:true) }
            } catch {
                if token == request { connectionFailed(profile) }
            }
        }
    }
}
