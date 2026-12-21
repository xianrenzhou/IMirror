import Foundation

extension MirrorTransport {
    var label: String { mirrorTransportLabel(self) }

    init(_ type: String?) {
        switch type {
        case "wired": self = .wired
        case "localNetwork", "wireless", "wifi": self = .network
        default: self = .unknown
        }
    }
}

/// CoreDevice is the sole source of device identity and tunnel endpoints.
struct DeviceProfile: Identifiable, Equatable, Sendable {
    enum Family: String, Sendable {
        case iPad, iPhone
        var symbol: String { self == .iPhone ? "iphone" : "ipad.landscape" }
        var system: String { self == .iPhone ? "iOS" : "iPadOS" }
    }
    let id: String
    let family: Family
    let name: String
    let model: String
    let version: String
    var capabilities: MirrorDeviceCapabilities { mirrorCapabilities(family.rawValue) }
    let transport: MirrorTransport
    var wired: Bool { transport == .wired }
    let address: String?
    let issue: Issue?

    enum Issue: String, Sendable {
        case offline = "Disconnected"
        case unavailable = "Not found"
        case unpaired = "Pairing required"
        case pairing = "Pairing…"
        case incompatible = "Control unavailable"
        case developer = "Developer Mode required"
        case unsupported = "Check OS or connection"
    }
    var ready: Bool { issue == nil && address != nil }

    // CoreDevice can move an open tunnel without restarting the mirror.
    // During handoff, incomplete records must not replace the last known route.
    func transportChange(_ observation: DeviceProfile?) -> DeviceProfile? {
        guard let observation, observation.id == id, observation.family == family,
              observation.ready, observation.transport != .unknown,
              observation.transport != transport else { return nil }
        return observation
    }

    var supportsWirelessHint: Bool { ![.unpaired, .pairing, .developer, .incompatible].contains(issue) }
    var needsWirelessHint: Bool { supportsWirelessHint && !wired && !ready }
    var canRequestTunnel: Bool {
        transport != .unknown && (issue == .offline || issue == .unsupported || (wired && issue == .developer))
    }
    var subtitle: String {
        [model, version.isEmpty ? "" : family.system + " " + version].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    func listTitle(in devices: [DeviceProfile]) -> String {
        let duplicate = devices.contains { $0.id != id && $0.name == name && $0.model == model }
        return duplicate ? name + " · " + String(id.suffix(6)) : name
    }

    static func parse(_ data: Data) throws -> [DeviceProfile] {
        typealias Dict = [String: Any]
        let root = try JSONSerialization.jsonObject(with: data) as? Dict
        guard let result = root?["result"] as? Dict else { throw MirrorError.discovery }
        let rows: [Dict]
        if let items = result["devices"] as? [Dict] { rows = items }
        else if result["identifier"] is String { rows = [result] }
        else { throw MirrorError.discovery }
        var devices: [DeviceProfile] = []
        for row in rows {
            let p = row["properties"] as? Dict ?? [:]
            let hw = p["hardware"] as? Dict ?? row["hardwareProperties"] as? Dict ?? [:]
            let state = p["state"] as? Dict ?? row["deviceProperties"] as? Dict ?? [:]
            let connection = p["connection"] as? Dict ?? row["connectionProperties"] as? Dict ?? [:]
            let software = p["software"] as? Dict ?? row["deviceProperties"] as? Dict ?? [:]
            let product = hw["productType"] as? String ?? ""
            let familyName = hw["productFamily"] as? String ?? String(product.prefix(while: { $0.isLetter }))
            let reality = hw["reality"] as? String ?? hw["fidelity"] as? String
            let pairing = connection["pairingState"] as? String
            // Incomplete USB records can identify hardware before developer pairing.
            // Surface their status without granting access to a tunnel or input.
            let partial = reality == nil && hw["ecid"] != nil && pairing != "paired"
            guard let family = Family(rawValue: familyName), reality == "physical" || partial,
                  let rawID = row["identifier"] as? String, let uuid = UUID(uuidString: rawID)
            else { continue }

            let legacy = row["connectionProperties"] as? Dict
            let address = connection["tunnelIPAddressString"] as? String ?? legacy?["tunnelIPAddress"] as? String
            let devMode = state["developerModeStatus"]
            let connected = (connection["state"] as? String ?? connection["tunnelState"] as? String)
            let transport = MirrorTransport(connection["transportType"] as? String ?? legacy?["transportType"] as? String)
            let issue: Issue?
            if pairing == "unsupported" { issue = .incompatible }
            else if pairing == "pairingInProgress" { issue = .pairing }
            else if pairing != "paired" { issue = .unpaired }
            else if (devMode as? Dict)?["disabled"] != nil || (devMode as? String) == "disabled" { issue = .developer }
            else if connected == "unavailable" && transport == .unknown { issue = .unavailable }
            else if !["connected", "available", "ready"].contains(connected ?? "") { issue = .offline }
            else if address.flatMap(Tunnel.peerBytes) == nil { issue = .unsupported }
            else { issue = nil }

            let os = software["osVersionNumber"]
            let version = (os as? Dict)?["stringValue"] as? String ?? os as? String ?? ""
            let model = hw["marketingName"] as? String ?? (product.isEmpty ? family.rawValue : product)
            let name = (state["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let profile = DeviceProfile(id: uuid.uuidString, family: family, name: name.isEmpty ? model : name, model: model, version: version,
                          transport: transport, address: address, issue: issue)
            if let old = devices.firstIndex(where: { $0.id == profile.id }) {
                if profile.ready && !devices[old].ready { devices[old] = profile }
            } else { devices.append(profile) }
        }
        return devices.sorted { a, b in
            if a.ready != b.ready { return a.ready }
            if a.wired != b.wired { return a.wired }
            let byName = a.name.localizedStandardCompare(b.name)
            return byName == .orderedSame ? a.id < b.id : byName == .orderedAscending
        }
    }

}
