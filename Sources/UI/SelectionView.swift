import SwiftUI

struct ReconnectView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.small)
            Text("正在切换连接…").font(.body.weight(.medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 28))
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
    }
}

struct SelectionView: View {
    @ObservedObject var model: DevicePicker
    private var title: String {
        if model.launching { return "正在连接设备…" }
        if model.error != nil { return "暂时无法打开镜像" }
        if model.current != nil { return model.newWindow ? "在新窗口中镜像" : "切换设备" }
        if model.launch.target != nil { return model.launch.isRecovery ? "正在重新连接…" : "正在查找设备…" }
        if model.devices.isEmpty { return model.scanning ? "正在查找设备…" : "连接 iPhone 或 iPad" }
        return model.devices.contains(where: \.ready) ? "选择设备" : "等待设备就绪"
    }
    private var help: String {
        if let error = model.error { return error.localizedDescription }
        switch model.wirelessStatus {
        case .searching(let name): return "正在通过已保存的地址查找「\(name)」…"
        case .denied: return "请在 Mac「系统设置 → 隐私与安全性 → 本地网络」允许「\(MirrorApplicationName())」访问局域网。"
        case .offNetwork: return "保存的地址不在当前局域网。请检查 Wi‑Fi，或更新无线地址。"
        case .timedOut: return "请保持设备解锁，检查无线地址及 Mac 的本地网络权限。"
        case nil: break
        }
        if model.current != nil {
            if model.devices.count == 1 { return "连接另一台已配对的 iPhone 或 iPad，列表将自动刷新。" }
            return model.newWindow ? "选择另一台设备，当前镜像会继续运行。" :
                "点按设备切换镜像，或在新窗口中同时使用两台设备。"
        }
        if model.devices.contains(where: { $0.issue == .incompatible }) { return "当前 Mac 无法为标注「不支持控制」的设备建立镜像。" }
        if model.devices.contains(where: { $0.issue == .developer }) { return "请在对应设备的「设置 → 隐私与安全性」中开启开发者模式。" }
        if model.devices.contains(where: { $0.issue == .unpaired }) { return "新设备需先用 USB 连接，信任这台 Mac 并完成开发者配对。" }
        if model.devices.contains(where: \.ready) { return "选择要在这台 Mac 上镜像的 iPhone 或 iPad。" }
        if model.launch.target != nil || model.devices.contains(where: { $0.issue == .unavailable || $0.issue == .offline }) {
            return "请解锁设备并连接同一 Wi‑Fi。若自动发现失败，可填写设备的无线地址。"
        }
        return "首次使用请解锁设备，通过 USB 信任这台 Mac，完成配对并开启开发者模式。"
    }
    private var isSearching: Bool {
        model.launching || (model.scanning && model.devices.isEmpty && model.error == nil)
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                if model.current == nil {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 84, height: 84)
                        .accessibilityHidden(true)
                }
                Text(title).font(.system(size: model.current == nil ? 23 : 20, weight: .semibold))
                Text(help)
                    .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: 350).fixedSize(horizontal: false, vertical: true)
            }
            if isSearching {
                ProgressView().controlSize(.small).accessibilityLabel(title)
            } else if !model.devices.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.devices) { profile in
                            if profile.id != model.devices.first?.id { Divider().padding(.leading, 54) }
                            DeviceRow(model: model, profile: profile)
                        }
                    }.padding(4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(model.devices.count, 4)) * 63 + 8)
                .background(.background.opacity(0.6), in: .rect(cornerRadius: 21))
                .overlay(RoundedRectangle(cornerRadius: 21).stroke(.primary.opacity(0.08), lineWidth: 0.5))
            }
            HStack(spacing: 10) {
                Button(model.current == nil ? "关闭" : "取消") { model.cancel() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if model.launch.target != nil {
                    Button("选择其他设备") { model.chooseAnother() }
                }
                Button {
                    model.search()
                } label: {
                    Label("重新查找", systemImage: "arrow.clockwise").labelStyle(.titleAndIcon)
                }
                .disabled(model.scanning || model.launching)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 24).padding(.top, model.current == nil ? 30 : 25).padding(.bottom, 21)
        .frame(width: model.current == nil ? 460 : 488)
        .background {
            RadialGradient(colors: [Color.accentColor.opacity(0.13), .clear],
                           center: .top, startRadius: 0, endRadius: 255)
                .ignoresSafeArea()
        }
        .ignoresSafeArea(.container, edges: .top)
        .sheet(item: Binding(get: { model.editing }, set: { if $0 == nil { model.finishEditing() } })) { profile in
            WirelessEditor(model: model, profile: profile, address: WirelessDiscovery.hint(for: profile) ?? "")
        }
    }
}

private struct DeviceRow: View {
    @ObservedObject var model: DevicePicker
    let profile: DeviceProfile
    @State private var hovered = false

    private var active: Bool { profile.id == model.current?.id }
    private var elsewhere: Bool { model.otherWindows.contains(profile.id) }
    private var selectable: Bool { !active && (profile.ready || elsewhere) }

    @ViewBuilder private var status: some View {
        if active {
            Label("镜像中 · " + profile.transport.label, systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
        } else if elsewhere {
            Label("前往窗口", systemImage: "macwindow.on.rectangle").foregroundStyle(Color.accentColor)
        } else if let issue = profile.issue {
            Text(issue.rawValue).foregroundStyle(.secondary)
        } else {
            Label(profile.transport.label, systemImage: profile.wired ? "cable.connector" : "wifi")
                .foregroundStyle(.secondary)
        }
    }

    private var subtitle: String {
        if profile.name == profile.model, !profile.version.isEmpty {
            return profile.family.system + " " + profile.version
        }
        return profile.subtitle
    }

    private var details: some View {
        HStack(spacing: 10) {
            Image(systemName: profile.family.symbol)
                .font(.system(size: 23, weight: .regular)).frame(width: 32)
                .foregroundStyle(profile.ready ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.listTitle(in: model.devices))
                    .font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 2)
            status.font(.callout).fixedSize()
            if selectable && !elsewhere {
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
        }
        .frame(height: 62).contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: 8) {
            if selectable {
                Button { model.open(profile) } label: { details }
                    .buttonStyle(.plain)
            } else {
                details
            }
            if model.current != nil && !model.newWindow && profile.ready && !active && !elsewhere {
                Button("新窗口") { model.open(profile, separately: true) }
                    .fixedSize().help("保留当前镜像，在新窗口中打开这台设备")
            }
            if profile.supportsWirelessHint && !active && !elsewhere {
                Button { model.editWireless(profile) } label: {
                    if profile.ready {
                        Image(systemName: "info.circle").font(.body).frame(width: 22, height: 28)
                    } else {
                        Text("无线地址").fixedSize()
                    }
                }
                .buttonStyle(.borderless).accessibilityLabel("无线地址")
                .help("查看或更新设备的无线地址")
            }
        }
        .padding(.horizontal, 12)
        .background(hovered && selectable ? Color.primary.opacity(0.065) : .clear, in: .rect(cornerRadius: 16))
        .onHover { hovered = $0 }
    }
}

private struct WirelessEditor: View {
    let model: DevicePicker
    let profile: DeviceProfile
    @State var address: String
    @FocusState private var focused: Bool
    private var ip: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("无线地址", systemImage: "wifi").font(.title2.bold())
            Text("在「\(profile.listTitle(in: model.devices))」上打开「设置 → 无线局域网」，轻点当前网络旁的 ⓘ，查看 IPv4 地址。")
                .fixedSize(horizontal: false, vertical: true)
            TextField("设备的局域网 IPv4 地址", text: $address)
                .textFieldStyle(.roundedBorder).focused($focused).onAppear { focused = true }
            if !ip.isEmpty && WirelessRoute.find(ip) == nil {
                Text("请输入与这台 Mac 同一网段的有效局域网地址。").foregroundStyle(.orange).font(.callout)
            } else {
                Text("用 USB 镜像时会自动更新地址。地址只保存在这台 Mac。").foregroundStyle(.secondary).font(.callout)
            }
            HStack {
                if WirelessDiscovery.hint(for: profile) != nil {
                    Button("忘记地址") { model.finishEditing("") }
                }
                Spacer()
                Button("取消") { model.finishEditing() }.keyboardShortcut(.cancelAction)
                Button(model.current == nil ? "保存并连接" : "保存") { model.finishEditing(ip) }
                    .disabled(WirelessRoute.find(ip) == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 400)
    }
}
