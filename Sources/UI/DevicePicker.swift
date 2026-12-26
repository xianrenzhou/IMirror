import AppKit
import SwiftUI

@MainActor
final class DevicePicker: NSObject, NSApplicationDelegate, NSWindowDelegate, SelectionPresentation, SessionEvents {
    let coordinator = SessionCoordinator()
    private var panel: NSWindow?
    private var reconnectWindow: NSWindow?
    private weak var parentWindow: NSWindow?
    private var picker: DevicePicker?
    private var completion: ((String?) -> Void)?

    override init() {
        super.init()
        coordinator.presentation = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        let arguments = Array(CommandLine.arguments.dropFirst())
        coordinator.start(.parse(arguments, optionHeld: arguments.isEmpty && NSEvent.modifierFlags.contains(.option)))
    }

    func showReconnect(_ target: String) {
        guard let window = MirrorReconnectWindow(target) else { return }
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

    func finishHandoff() {
        reconnectWindow?.delegate = nil
        reconnectWindow?.orderOut(nil)
        reconnectWindow = nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !coordinator.launching && panel != nil { showPanel(); coordinator.search() }
        return true
    }

    func updateConnection(_ live: DeviceProfile) {
        picker?.coordinator.updateCurrent(live)
    }

    func beginSwitch(in window: NSWindow, active: DeviceProfile, separate: Bool,
                     onSelect: @escaping (String) -> Void) {
        guard picker == nil, window.attachedSheet == nil else { return }
        let child = DevicePicker()
        picker = child
        child.parentWindow = window
        child.completion = { [weak self] selected in
            self?.picker = nil
            if let selected { onSelect(selected) }
        }
        child.coordinator.startSwitch(from: active, separate: separate)
    }

    func dismiss(_ id: String?) {
        guard let finish = completion else {
            if coordinator.current == nil { NSApp.terminate(nil) }
            return
        }
        completion = nil
        if let window = panel, let parent = window.sheetParent { parent.endSheet(window) }
        panel = nil
        finish(id)
    }

    func windowWillClose(_ notification: Notification) {
        coordinator.cancel()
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

    var panelVisible: Bool { panel?.isVisible == true }

    func showPanel() {
        let switching = coordinator.current != nil
        if panel == nil {
            let controller = NSHostingController(rootView: SelectionView(model: coordinator))
            let window = NSWindow(contentViewController: controller)
            window.title = MirrorApplicationName()
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask = switching ? [.titled, .fullSizeContentView] : [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.delegate = self
            if !switching { window.center() }
            panel = window
        }
        guard let window = panel, !window.isVisible, window.sheetParent == nil else { return }
        if switching {
            parentWindow?.beginSheet(window)
        } else {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    func focusWindow(_ owner: pid_t) -> Bool {
        MirrorWindows.focus(owner)
    }

    func openWindow(_ id: String) async throws {
        guard let parentWindow else { coordinator.cancel(); return }
        try await MirrorWindows.open(id, beside: parentWindow)
    }

    func sessionReady() {
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel = nil
        NSApp.stop(nil)
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(event, atStart: true) }
    }
}
