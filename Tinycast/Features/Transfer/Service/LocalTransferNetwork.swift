import Darwin
import Foundation
import Network

struct LocalTransferNetwork: Hashable, Sendable {
    let interface: String
    let address: IPv4Address
    let netmask: UInt32

    var host: String { address.rawValue.map { String($0) }.joined(separator: ".") }

    func contains(_ peer: NWEndpoint?) -> Bool {
        guard case .hostPort(.ipv4(let peerAddress), _) = peer,
            address.isLoopback ? peerAddress.isLoopback : Self.isPrivate(peerAddress)
        else { return false }
        return Self.bits(address) & netmask == Self.bits(peerAddress) & netmask
    }

    static func available() -> [Self] {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return [] }
        defer { freeifaddrs(interfaces) }
        var result = Set<Self>()
        var current: UnsafeMutablePointer<ifaddrs>? = interfaces
        while let item = current {
            let interface = item.pointee
            current = interface.ifa_next
            guard interface.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                let socket = interface.ifa_addr, socket.pointee.sa_family == AF_INET,
                let mask = interface.ifa_netmask, mask.pointee.sa_family == AF_INET
            else { continue }
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge"),
                let address = Self.address(from: socket), let netmask = Self.address(from: mask),
                isPrivate(address), bits(netmask) != 0
            else { continue }
            result.insert(Self(interface: name, address: address, netmask: bits(netmask)))
        }
        return result.sorted {
            if $0.address.isLinkLocal != $1.address.isLinkLocal { return !$0.address.isLinkLocal }
            return ($0.interface, $0.host) < ($1.interface, $1.host)
        }
    }

    private static func address(from socket: UnsafePointer<sockaddr>) -> IPv4Address? {
        socket.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            withUnsafeBytes(of: $0.pointee.sin_addr.s_addr) { IPv4Address(Data($0)) }
        }
    }

    private static func bits(_ address: IPv4Address) -> UInt32 {
        address.rawValue.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func isPrivate(_ address: IPv4Address) -> Bool {
        let value = bits(address)
        return value >> 24 == 10 || value >> 20 == 0xAC1
            || value >> 16 == 0xC0A8 || address.isLinkLocal
    }
}
