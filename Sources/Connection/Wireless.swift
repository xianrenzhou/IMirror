import Foundation
import Darwin
import dnssd

/// A remembered IPv4 address is a discovery hint only. The only device we can
/// open is the paired UUID returned by CoreDevice with its own verified tunnel.
struct WirelessRoute: Equatable, Sendable {
    let index: UInt32
    let local: UInt32
    let destination: UInt32

    static func parse(_ text: String) -> UInt32? {
        var value = in_addr()
        guard text.utf8.count <= 15, text.utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) }),
              inet_pton(AF_INET, text, &value) == 1 else { return nil }
        let ip = UInt32(bigEndian: value.s_addr)
        guard ip >> 24 == 10 || ip >> 20 == 0xac1 || ip >> 16 == 0xc0a8 || ip >> 16 == 0xa9fe
        else { return nil }
        return ip
    }

    static func onLink(_ address: UInt32, local: UInt32, mask: UInt32) -> Bool {
        let hosts = ~mask
        return mask != 0 && hosts >= 3 && hosts & (hosts &+ 1) == 0 &&
            address != local && (address & mask) == (local & mask) &&
            address & hosts != 0 && address & hosts != hosts
    }

    static func find(_ text: String) -> Self? {
        guard let target = parse(text) else { return nil }
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        var next = first
        var selected: Self?
        var bestMask: UInt32 = 0
        while let ptr = next {
            let item = ptr.pointee
            next = item.ifa_next
            guard let addr = item.ifa_addr, addr.pointee.sa_family == AF_INET,
                  let maskAddr = item.ifa_netmask else { continue }
            let local = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            if local == target { return nil }
            let required = UInt32(IFF_UP | IFF_RUNNING | IFF_BROADCAST)
            guard item.ifa_flags & required == required,
                  item.ifa_flags & UInt32(IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  String(cString: item.ifa_name).hasPrefix("en") else { continue }
            let mask = maskAddr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            let index = if_nametoindex(item.ifa_name)
            guard index != 0, mask > bestMask, onLink(target, local: local, mask: mask) else { continue }
            selected = Self(index: index, local: local, destination: target)
            bestMask = mask
        }
        return selected
    }

    enum Service: String, CaseIterable {
        case pairing = "_remotepairing._tcp"
        case mobileDevice = "_apple-mobdev2._tcp"

        // RFC 6762 §§5.4–5.5. A single PTR question, IN class with the QU bit.
        var query: [UInt8] {
            var packet: [UInt8] = [0,0, 0,0, 0,1, 0,0, 0,0, 0,0]
            for label in (rawValue + ".local").split(separator: ".") {
                packet.append(UInt8(label.utf8.count))
                packet.append(contentsOf: label.utf8)
            }
            packet.append(contentsOf: [0, 0,12, 0x80,1])
            return packet
        }
    }

    private func socketAddress(_ ip: UInt32) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(5353).bigEndian
        address.sin_addr.s_addr = ip.bigEndian
        return address
    }

    // Share the mDNS source port only for the send. Close immediately so the
    // system responder receives and validates the device's own answers.
    func ask(_ service: Service) -> Bool {
        let packet = service.query
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var one: Int32 = 1, ttl: Int32 = 255, interface = index
        let length = socklen_t(MemoryLayout<Int32>.size)
        guard setsockopt(fd,SOL_SOCKET,SO_REUSEPORT,&one,length) == 0,
              setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&one,length) == 0,
              setsockopt(fd,IPPROTO_IP,IP_BOUND_IF,&interface,length) == 0,
              setsockopt(fd,IPPROTO_IP,IP_TTL,&ttl,length) == 0 else { return false }
        var from = socketAddress(local), to = socketAddress(destination)
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &from) {
            $0.withMemoryRebound(to: sockaddr.self,capacity: 1) { Darwin.bind(fd,$0,size) }
        }
        guard bound == 0 else { return false }
        return withUnsafePointer(to: &to) {
            $0.withMemoryRebound(to: sockaddr.self,capacity: 1) { dest in
                packet.withUnsafeBytes { sendto(fd, $0.baseAddress, $0.count, MSG_DONTWAIT, dest, size) }
            }
        } == packet.count
    }
}

@MainActor
final class WirelessDiscovery {
    private var requests: [DNSServiceRef] = []
    private var task: Task<Void, Never>?
    private var lastAttempt: [String: TimeInterval] = [:]
    private static func key(_ profile: DeviceProfile) -> String { "WirelessIPv4." + profile.id.uppercased() }
    static func hint(for profile: DeviceProfile) -> String? {
        UserDefaults.standard.string(forKey: key(profile))
    }
    static func saveLearned(_ address: String, for profile: DeviceProfile) {
        guard profile.wired, profile.ready, WirelessRoute.find(address) != nil else { return }
        UserDefaults.standard.set(address, forKey: key(profile))
        NSLog("Mirror wireless address learned via USB")
    }
    func remember(_ address: String?, for profile: DeviceProfile) {
        UserDefaults.standard.set(address, forKey: Self.key(profile))
        lastAttempt[profile.id] = nil
    }

    func stop() {
        task?.cancel()
        task = nil
        requests.forEach { DNSServiceRefDeallocate($0) }
        requests.removeAll()
    }

    enum Status: Equatable {
        case searching(String), denied, offNetwork, timedOut
    }

    private var lastProbe: String?

    // Rotate over eligible devices and keep at most one Bonjour query active.
    static func candidates(in devices: [DeviceProfile], excluding reserved: Set<String>,
                           after previous: String?, hasHint: (DeviceProfile) -> Bool) -> [DeviceProfile] {
        let eligible = devices.filter { !reserved.contains($0.id) && $0.needsWirelessHint && hasHint($0) }
        let start = eligible.firstIndex { $0.id == previous }.map { $0 + 1 } ?? 0
        return Array(eligible.dropFirst(start) + eligible.prefix(start))
    }

    func search(_ devices: [DeviceProfile], excluding reserved: Set<String>,
                previous: Status?, expired: Bool, onStart: () -> Void,
                onFailure: @escaping @MainActor () -> Void) -> Status? {
        let candidates = Self.candidates(in: devices, excluding: reserved, after: lastProbe) {
            Self.hint(for: $0) != nil
        }
        guard !candidates.isEmpty else { stop(); return nil }
        var stale = 0
        for profile in candidates {
            switch refresh(profile, onFailure: onFailure) {
            case .started:
                lastProbe = profile.id
                onStart()
                return .searching(profile.name)
            case .offNetwork: stale += 1
            case .denied: return .denied
            case .waiting: continue
            }
        }
        if stale == candidates.count { return .offNetwork }
        if expired, case .searching = previous { return .timedOut }
        return previous
    }

    private enum ProbeResult { case waiting, started, offNetwork, denied }

    private func refresh(_ profile: DeviceProfile, onFailure: @escaping @MainActor () -> Void) -> ProbeResult {
        guard profile.needsWirelessHint, let hint = Self.hint(for: profile) else { return .waiting }
        guard let route = WirelessRoute.find(hint) else { return .offNetwork }
        let now = ProcessInfo.processInfo.systemUptime
        guard task == nil, now - (lastAttempt[profile.id] ?? -.infinity) > 15 else { return .waiting }
        lastAttempt[profile.id] = now
        // Only keep the two service questions open. We never parse device names,
        // TXT records or other devices' addresses from Bonjour.
        for service in WirelessRoute.Service.allCases {
            var ref: DNSServiceRef?
            let result = DNSServiceBrowse(&ref, 0, route.index, service.rawValue, "local.",
                { _,_,_,_,_,_,_,_ in }, nil)
            guard result == 0, let ref else { continue }
            if DNSServiceSetDispatchQueue(ref, .main) == 0 { requests.append(ref) }
            else { DNSServiceRefDeallocate(ref) }
        }
        guard !requests.isEmpty else { return .denied }
        task = Task { [weak self] in
            var sent = false
            for delay in [150, 1000, 2100] {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                guard !Task.isCancelled else { return }
                guard WirelessRoute.find(hint) == route else { break }
                for service in WirelessRoute.Service.allCases {
                    if route.ask(service) { sent = true }
                }
            }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.stop()
            if !sent { onFailure() }
        }
        return .started
    }
}

struct CablePolicy {
    private var attempts = 0
    mutating func shouldRead(_ profile: DeviceProfile?) -> Bool {
        guard let profile else { return false }
        guard profile.wired else { attempts = 0; return false }
        guard profile.ready, attempts < 2 else { return false }
        attempts += 1
        return true
    }
    mutating func didLearn() { attempts = 2 }
}
