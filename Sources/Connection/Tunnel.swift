import Foundation
import Darwin

struct Tunnel: Sendable {
    let interface: String
    let interfaceIndex: UInt32
    let host: String
    let peer: String

    var stillBound: Bool {
        guard let current = Tunnel(peer: peer) else { return false }
        return current.interfaceIndex == interfaceIndex && current.interface == interface && current.host == host
    }

    func carries(_ device: DeviceProfile) -> Bool {
        guard device.ready, let address = device.address,
              Self.peerBytes(address) == Self.peerBytes(peer) else { return false }
        return stillBound
    }

    static func peerBytes(_ text: String) -> [UInt8]? {
        var a = in6_addr()
        guard text.allSatisfy({ $0.isHexDigit || $0 == ":" }), inet_pton(AF_INET6,text,&a) == 1 else { return nil }
        let bytes = withUnsafeBytes(of: a) { Array($0) }
        // CoreDevice allocates a private IPv6 /64. Device is ::1 and host is ::2.
        guard bytes[0] & 0xfe == 0xfc, bytes.suffix(8).elementsEqual([0,0,0,0,0,0,0,1]) else { return nil }
        return bytes
    }

    init?(peer: String) {
        guard let remote = Self.peerBytes(peer) else { return nil }
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let node = next {
            let iface = node.pointee
            next = iface.ifa_next
            guard let raw = iface.ifa_addr, raw.pointee.sa_family == AF_INET6,
                  iface.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            let name = String(cString: iface.ifa_name)
            guard name.hasPrefix("utun") else { continue }
            var addr = raw.withMemoryRebound(to: sockaddr_in6.self,capacity: 1) { $0.pointee.sin6_addr }
            let bytes = withUnsafeBytes(of: addr) { Array($0) }
            guard bytes.prefix(15).elementsEqual(remote.prefix(15)), bytes.last == 2 else { continue }
            var buf = [CChar](repeating:0,count:Int(INET6_ADDRSTRLEN))
            guard inet_ntop(AF_INET6, &addr, &buf, socklen_t(buf.count)) != nil else { continue }
            let index = if_nametoindex(iface.ifa_name)
            guard index != 0 else { continue }
            self.interface = name
            self.interfaceIndex = index
            self.host = buf.withUnsafeBufferPointer { String(cString:$0.baseAddress!) }
            self.peer = peer
            return
        }
        return nil
    }
}
