import SwiftUI

struct ReconnectView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.small)
            Text(MirrorText("Switching connections…")).font(.body.weight(.medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 28))
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
    }
}

struct SelectionView: View {
    @ObservedObject var model: SessionCoordinator
    private var title: String {
        if model.launching { return MirrorText("Connecting to Device…") }
        if model.error != nil { return MirrorText("Can’t Start Mirroring") }
        if model.current != nil { return model.newWindow ? MirrorText("Mirror in a New Window") : MirrorText("Switch Device") }
        if model.launch.target != nil { return model.launch.isRecovery ? MirrorText("Reconnecting…") : MirrorText("Looking for Devices…") }
        if model.devices.isEmpty { return model.scanning ? MirrorText("Looking for Devices…") : MirrorText("Connect an iPhone or iPad") }
        return model.devices.contains(where: \.ready) ? MirrorText("Choose a Device") : MirrorText("Waiting for Device")
    }
    private var help: String {
        if let error = model.error { return error.localizedDescription }
        switch model.wirelessStatus {
        case .searching(let name): return String(format: MirrorText("Looking for “%@” at its saved address…"), name)
        case .denied: return String(format: MirrorText("Allow %@ access in System Settings → Privacy & Security → Local Network."), MirrorApplicationName())
        case .offNetwork: return MirrorText("The saved address is on another network. Check Wi-Fi or update the address.")
        case .timedOut: return MirrorText("Keep the device unlocked. Check its Wi-Fi address and Local Network access on this Mac.")
        case nil: break
        }
        if model.current != nil {
            if model.devices.count == 1 { return MirrorText("Connect another paired iPhone or iPad. This list updates automatically.") }
            return model.newWindow ? MirrorText("Keep mirroring while you connect another device.") :
                MirrorText("Switch devices or open a new window to use both at once.")
        }
        if model.devices.contains(where: { $0.issue == .incompatible }) { return MirrorText("This Mac can’t mirror devices marked “Control unavailable”.") }
        if model.devices.contains(where: { $0.issue == .developer }) { return MirrorText("Enable Developer Mode in Settings → Privacy & Security on the device.") }
        if model.devices.contains(where: { $0.issue == .unpaired }) { return MirrorText("Connect via USB, trust this Mac and complete developer pairing.") }
        if model.devices.contains(where: \.ready) { return MirrorText("Select an iPhone or iPad to mirror on this Mac.") }
        if model.launch.target != nil || model.devices.contains(where: { $0.issue == .unavailable || $0.issue == .offline }) {
            return MirrorText("Unlock the device and join the same Wi-Fi network. If discovery fails, enter its Wi-Fi address.")
        }
        return MirrorText("Unlock the device, connect via USB, trust this Mac, finish pairing and enable Developer Mode.")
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
                Button(model.current == nil ? MirrorText("Close") : MirrorText("Cancel")) { model.cancel() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if model.launch.target != nil {
                    Button(MirrorText("Choose Another Device")) { model.chooseAnother() }
                }
                Button {
                    model.search()
                } label: {
                    Label(MirrorText("Refresh"), systemImage: "arrow.clockwise").labelStyle(.titleAndIcon)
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
    @ObservedObject var model: SessionCoordinator
    let profile: DeviceProfile
    @State private var hovered = false

    private var active: Bool { profile.id == model.current?.id }
    private var elsewhere: Bool { model.otherWindows.contains(profile.id) }
    private var selectable: Bool { !active && (profile.ready || elsewhere) }

    @ViewBuilder private var status: some View {
        if active {
            Label(String(format: MirrorText("Mirroring · %@"), profile.transport.label), systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
        } else if elsewhere {
            Label(MirrorText("Show Window"), systemImage: "macwindow.on.rectangle").foregroundStyle(Color.accentColor)
        } else if let issue = profile.issue {
            Text(MirrorText(issue.rawValue)).foregroundStyle(.secondary)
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
                Button(MirrorText("New Window")) { model.open(profile, separately: true) }
                    .fixedSize().help(MirrorText("Keep this mirror open and connect the other device in a new window"))
            }
            if profile.supportsWirelessHint && !active && !elsewhere {
                Button { model.editWireless(profile) } label: {
                    if profile.ready {
                        Image(systemName: "info.circle").font(.body).frame(width: 22, height: 28)
                    } else {
                        Text(MirrorText("Wi-Fi Address")).fixedSize()
                    }
                }
                .buttonStyle(.borderless).accessibilityLabel(MirrorText("Wi-Fi Address"))
                .help(MirrorText("View or update the device’s Wi-Fi address"))
            }
        }
        .padding(.horizontal, 12)
        .background(hovered && selectable ? Color.primary.opacity(0.065) : .clear, in: .rect(cornerRadius: 16))
        .onHover { hovered = $0 }
    }
}

private struct WirelessEditor: View {
    let model: SessionCoordinator
    let profile: DeviceProfile
    @State var address: String
    @FocusState private var focused: Bool
    private var ip: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(MirrorText("Wi-Fi Address"), systemImage: "wifi").font(.title2.bold())
            Text(String(format: MirrorText("On “%@”, go to Settings → Wi-Fi. Tap ⓘ next to the current network to find its IPv4 address."), profile.listTitle(in: model.devices)))
                .fixedSize(horizontal: false, vertical: true)
            TextField(MirrorText("Device’s local IPv4 address"), text: $address)
                .textFieldStyle(.roundedBorder).focused($focused).onAppear { focused = true }
            if !ip.isEmpty && WirelessRoute.find(ip) == nil {
                Text(MirrorText("Enter a valid local address on the same subnet as this Mac.")).foregroundStyle(.orange).font(.callout)
            } else {
                Text(MirrorText("USB mirroring updates this address automatically. It stays on this Mac.")).foregroundStyle(.secondary).font(.callout)
            }
            HStack {
                if WirelessDiscovery.hint(for: profile) != nil {
                    Button(MirrorText("Forget Address")) { model.finishEditing("") }
                }
                Spacer()
                Button(MirrorText("Cancel")) { model.finishEditing() }.keyboardShortcut(.cancelAction)
                Button(model.current == nil ? MirrorText("Save and Connect") : MirrorText("Save")) { model.finishEditing(ip) }
                    .disabled(WirelessRoute.find(ip) == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 432)
    }
}
