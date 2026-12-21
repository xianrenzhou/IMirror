import AppKit

@MainActor
enum MirrorWindows {
    static func focus(_ pid: pid_t) -> Bool {
        guard pid != getpid(), let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == Bundle.main.bundleIdentifier, !app.isTerminated else { return false }
        if app.isHidden { app.unhide() }
        return app.activate(options: [.activateAllWindows]) || app.isActive
    }

    static func open(_ id: String, beside window: NSWindow) async throws {
        guard let id = UUID(uuidString: id)?.uuidString else { throw MirrorError.newWindow }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = LaunchRequest.device(id, .select).arguments
        config.environment = ["IPADMIRROR_BESIDE": NSStringFromRect(window.frame)]
        let app = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
        guard app.processIdentifier != getpid() else { throw MirrorError.newWindow }
    }
}
