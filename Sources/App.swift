import AppKit

@main
struct Main {
    @MainActor static func main() {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == USBAddress.argument {
            USBAddress.runHelper(CommandLine.arguments[2])
        }
        let app = NSApplication.shared
        let delegate = DevicePicker()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        app.run()
        guard let session = delegate.coordinator.selection else { return }
        let (code, next) = session.run(events: delegate)
        // The session delegate intercepts Quit to drain its input. It no
        // longer owns the application when a disconnection alert is visible.
        app.delegate = delegate
        if let next { relaunch(next) }
        if code != 0 {
            let alert = NSAlert()
            alert.messageText = MirrorText("Mirroring Disconnected")
            let detail = switch code {
            case MirrorControlFailed: MirrorText("Couldn’t read screen orientation or send touch input.")
            case MirrorRuntimeFailed: MirrorText("The installed developer components are incompatible with this version of IMirror.")
            case MirrorServiceFailed: MirrorText("Couldn’t reach the device’s developer services.")
            case MirrorSocketFailed, MirrorNegotiationFailed, MirrorStreamFailed, MirrorFirstFrameTimeout: MirrorText("No live video received.")
            case MirrorScreenshotTimeout: MirrorText("Saving the screenshot timed out.")
            case MirrorShutdownTimeout: MirrorText("The mirroring session timed out.")
            case MirrorConnectionLost: MirrorText("Connection interrupted.")
            default: MirrorText("Device disconnected.")
            }
            alert.informativeText = detail + "\n" + String(format: MirrorText("Unlock the device, check the connection and try again. (%@)"), String(code))
            alert.addButton(withTitle:MirrorText("Reconnect"))
            alert.addButton(withTitle:MirrorText("Choose Another Device"))
            alert.addButton(withTitle:MirrorText("Close"))
            switch alert.runModal() {
            case .alertFirstButtonReturn: relaunch(.device(session.profile.id, .resume))
            case .alertSecondButtonReturn: relaunch(.choose)
            default: break
            }
        }
    }

    @MainActor private static func relaunch(_ request: LaunchRequest) {
        guard let path = Bundle.main.executablePath else { return }
        let args = ([path] + request.arguments).map { strdup($0) } + [nil]
        defer { for arg in args { free(arg) } }
        DeviceReservations.shared.prepareRestart(request.target)
        _ = execv(path,args)
        DeviceReservations.shared.restoreAfterRestart(request.target)
    }
}
