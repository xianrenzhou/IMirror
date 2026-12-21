import Foundation

@main struct DiscoveryTests {
    static func main() async throws {
        let id = UUID().uuidString
        let address = "fd01:2:3:4::1"
        func sample(family: String = "iPad", kind: String = "physical", paired: Bool = true,
                    connected: Bool = true, developer: Bool = true, ip: String? = nil,
                    identifier:String? = nil, details:Bool = false, route:String = "wired", status:String? = nil) throws -> [DeviceProfile] {
            let props: [String:Any] = [
                "hardware": ["productFamily": family, "reality": kind],
                "connection": ["state": status ?? (connected ? "connected" : "disconnected"),
                               "transportType": route, "pairingState": paired ? "paired" : "unpaired",
                               "tunnelIPAddressString": ip ?? address,
                               "screenViewingURL":["relative":"https://example.invalid/ignored"]] as [String:Any],
                "state": ["name":"Mini","developerModeStatus":[developer ? "enabled" : "disabled":["mode":1]]] as [String:Any]]
            let row: [String:Any] = ["identifier":identifier ?? id, "properties":props]
            let result: [String:Any] = details ? row : ["devices":[row,row]]
            return try DeviceProfile.parse(JSONSerialization.data(withJSONObject:["result":result]))
        }
        let valid = try sample()
        let live = try sample(details:true)
        precondition(valid.count == 1 && valid == live && valid[0].ready && valid[0].address == address)
        let wireless = try sample(route:"localNetwork")[0]
        let idle = try sample(connected:false,route:"localNetwork")[0]
        let gone = try sample(route:"",status:"unavailable")[0]
        let stranger = try sample(paired:false,connected:false,route:"localNetwork")[0]
        precondition(wireless.ready && wireless.transport == .network && !wireless.canRequestTunnel)
        precondition(!idle.ready && idle.canRequestTunnel && idle.transport == .network)
        precondition(gone.issue == .unavailable && !gone.canRequestTunnel && !stranger.canRequestTunnel)
        precondition(gone.needsWirelessHint && idle.needsWirelessHint && !stranger.needsWirelessHint)
        precondition(!wireless.needsWirelessHint && !valid[0].needsWirelessHint)
        let disabled = try sample(developer:false,route:"localNetwork")[0]
        precondition(!disabled.needsWirelessHint)
        var active = valid[0]
        let other = try sample(identifier:UUID().uuidString,route:"localNetwork")[0]
        let staleScan = [other, wireless]
        precondition(MirrorDeviceManager.rows(staleScan, active: active) == [active, other])
        precondition(MirrorDeviceManager.rows([], active: active) == [active])
        precondition(MirrorDeviceManager.rows(staleScan, active: nil) == staleScan)
        let uncertain = try sample(route:"")[0]
        let mismatched = try sample(family:"iPhone",route:"localNetwork")[0]
        for observation in [nil, active, gone, idle, stranger, disabled, uncertain, other, mismatched] {
            precondition(active.transportChange(observation) == nil)
        }
        active = active.transportChange(wireless)!
        precondition(active.transport.label == MirrorText("Wi-Fi") && active.transportChange(wireless) == nil)
        precondition(active.transportChange(gone) == nil && active.transportChange(nil) == nil)
        active = active.transportChange(valid[0])!
        precondition(active.transport.label == "USB")
        print("同一会话 USB → 无线 → USB 切换、短暂掉线和其他设备隔离通过")
        let offlinePhone = try sample(family: "iPhone", connected: false, identifier: UUID().uuidString,
                                      route: "localNetwork")[0]
        let candidates = [other, idle, offlinePhone, stranger]
        let rotated = WirelessDiscovery.candidates(in: candidates, excluding: [], after: idle.id) { _ in true }
        precondition(rotated == [offlinePhone, idle])
        let remaining = WirelessDiscovery.candidates(in: candidates, excluding: [offlinePhone.id], after: nil) { _ in true }
        precondition(remaining == [idle])
        precondition(WirelessDiscovery.candidates(in: candidates, excluding: [], after: nil) { _ in false }.isEmpty)
        print("多设备无线轮询、窗口占用排除和地址提示过滤通过")
        var cable = CablePolicy()
        precondition(!cable.shouldRead(wireless) && !cable.shouldRead(stranger))
        precondition(cable.shouldRead(valid[0]))
        cable.didLearn()
        precondition(!cable.shouldRead(nil) && !cable.shouldRead(valid[0]))
        precondition(!cable.shouldRead(gone) && cable.shouldRead(valid[0]))
        precondition(cable.shouldRead(valid[0]) && !cable.shouldRead(valid[0]))
        for bad in ["", "localhost", "127.0.0.1", "1.1.1.1", "224.0.0.251", "255.255.255.255",
                    "10.0.0.2\u{0}z", "10.0.0.3:5353", "10.1", "172.15.0.1", "172.32.0.1", "192.169.1.1"] {
            precondition(WirelessRoute.parse(bad) == nil)
        }
        for good in ["172.16.0.5", "172.31.255.1", "192.168.0.10", "169.254.10.1"] {
            precondition(WirelessRoute.parse(good) != nil)
        }
        func allowed(_ input: String) -> Bool {
            WirelessRoute.onLink(WirelessRoute.parse(input)!, local:0x0a030801, mask:0xffff0000)
        }
        precondition(allowed("10.3.1.7") && allowed("10.3.1.255"))
        precondition(!allowed("10.3.8.1") && !allowed("10.3.0.0") && !allowed("10.3.255.255") && !allowed("10.4.1.2"))
        for service in WirelessRoute.Service.allCases {
            let packet = service.query
            precondition(packet.prefix(12).elementsEqual([0,0,0,0,0,1,0,0,0,0,0,0]))
            precondition(packet.suffix(5).elementsEqual([0,0,12,128,1]))
            precondition(packet.count == 18 + service.rawValue.utf8.count + 6)
        }
        print("无线地址范围、配对限制、Bonjour 定向查询通过")
        let phone = try sample(family:"iPhone",identifier:id.lowercased())[0]
        precondition(!phone.capabilities.deviceKeyboard && !phone.capabilities.phasedUSBWheel)
        precondition(phone.capabilities.interfaceRotation && phone.capabilities.linkedSound)
        precondition(valid[0].capabilities.deviceKeyboard && valid[0].capabilities.phasedUSBWheel)
        precondition(!valid[0].capabilities.interfaceRotation && valid[0].capabilities.linkedSound)
        precondition(phone.id == id && phone.family == .iPhone && phone.ready && phone.family.system == "iOS")
        let otherID = UUID().uuidString
        let oldID = UUID().uuidString
        func row(_ id: String, _ product: String, _ state: String, _ paired: Bool) -> [String: Any] {
            var hw: [String: Any] = ["productType":product,"ecid":42]
            if paired { hw["reality"] = "physical" }
            return ["identifier":id,"hardwareProperties":hw,
                    "deviceProperties":["name":"同名设备","osVersionNumber":"27.3"],
                    "connectionProperties":["pairingState":paired ? "paired" : "unsupported",
                                            "tunnelState":state,"transportType":"wired","tunnelIPAddress":address]]
        }
        let mixed = try DeviceProfile.parse(JSONSerialization.data(withJSONObject:["result":["devices":[
            row(id.lowercased(),"iPhone13,2","disconnected",true),
            row(otherID,"iPad16,2","connected",true),
            row(id,"iPhone13,2","connected",true),
            row(oldID,"iPad8,9","connected",false)]]]))
        precondition(mixed.count == 3 && Set(mixed.filter(\.ready).map(\.id)) == Set([id,otherID]))
        precondition(mixed.first { $0.id == id }?.subtitle == "iPhone13,2 · iOS 27.3")
        precondition(mixed.first { $0.id == otherID }?.subtitle == "iPad16,2 · iPadOS 27.3")
        precondition(mixed[2].issue == .incompatible && !mixed[2].canRequestTunnel && !mixed[2].supportsWirelessHint)
        let twins = try sample(identifier:otherID) + valid
        precondition(twins[0].listTitle(in:twins) != twins[1].listTitle(in:twins))
        precondition(valid[0].listTitle(in:valid) == valid[0].name)
        let stale = try sample(family:"iPhone", developer:false)[0]
        precondition(stale.canRequestTunnel && !stale.ready && !stale.needsWirelessHint)
        print("同名设备、iPhone 与 iPad 混合列表、旧系统状态和设备去重通过")
        for bad in try [sample(family:"AppleTV"), sample(family:"iPhone",kind:"simulated"), sample(kind:"simulated"), sample(connected:false),
                        sample(paired:false), sample(developer:false), sample(ip:"127.0.0.1"),
                        sample(ip:"fd01:2::2"),sample(ip:"2001:db8::1"),sample(ip:"fd01::1%en0"),
                        sample(ip:"fd01::1\u{0}x"), sample(identifier:"--device")] {
            if bad.contains(where: { $0.ready }) { throw NSError(domain: "Unexpected ready fixture \(bad)",code: 1) }
        }
        print("设备筛选、配对、重复项、地址校验通过")
        if CommandLine.arguments.contains("--connected") {
            let scanner = MirrorDeviceManager()
            let devices = try await scanner.discover().filter(\.ready)
            precondition(!devices.isEmpty, "实机检查需要至少一台已配对且可用的 iPhone 或 iPad")
            for profile in devices {
                let connection = try await scanner.connect(profile)
                let live = connection.profile, tunnel = connection.tunnel
                precondition(connection.display.identifier == live.id && connection.display.metadata["displays"] != nil)
                precondition(live.id == profile.id && live.family == profile.family && live.address == tunnel.peer)
                let fast = try await scanner.connect(live, freshlyDiscovered: true).tunnel
                precondition(fast.peer == tunnel.peer && fast.interfaceIndex == tunnel.interfaceIndex)
                let pinned = try scanner.listed(only: profile.id)
                precondition(pinned.count == 1 && pinned[0].id == profile.id)
                print("实机连接通过",live.model,live.version,live.transport.label)
            }
        }
    }
}
