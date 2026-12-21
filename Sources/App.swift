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
        guard let session = delegate.selection else { return }
        let (code, next) = session.run(with: delegate)
        // The session delegate intercepts Quit to drain its input. It no
        // longer owns the application when a disconnection alert is visible.
        app.delegate = delegate
        if let next { relaunch(next) }
        if code != 0 {
            let alert = NSAlert()
            alert.messageText = "镜像已断开"
            let detail = switch code {
            case MirrorControlFailed: "无法读取屏幕方向或发送触控。"
            case MirrorRuntimeFailed: "当前开发者组件与镜像版本不兼容。"
            case MirrorServiceFailed: "无法连接设备的开发者服务。"
            case MirrorSocketFailed, MirrorNegotiationFailed, MirrorStreamFailed, MirrorFirstFrameTimeout: "未能接收实时画面。"
            case MirrorScreenshotTimeout: "等待截屏保存超时。"
            case MirrorShutdownTimeout: "镜像会话未能在规定时间内完成。"
            case MirrorConnectionLost: "连接已中断。"
            default: "设备连接中断。"
            }
            alert.informativeText = detail + "请解锁设备，确认连接后再试。（\(code)）"
            alert.addButton(withTitle:"重新连接")
            alert.addButton(withTitle:"选择其他设备")
            alert.addButton(withTitle:"关闭")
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
