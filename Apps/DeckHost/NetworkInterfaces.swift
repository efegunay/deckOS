import DeckCore
import Darwin
import Network

/// The Mac's interface prefixes for the source address filter (security.md 7, 9).
enum NetworkInterfaces {
    struct Snapshot {
        /// Wi-Fi, Ethernet and bridges: prefixes directly attached to the Mac.
        var physical: [IPPrefix] = []
        /// `utun*`, `ipsec*`, `ppp*`: VPN interfaces (Tailscale, WireGuard, …).
        var vpn: [IPPrefix] = []
        /// The Mac's own addresses inside Tailscale's ranges, for the pairing QR and the menu.
        var tailscaleAddresses: [InetAddress] = []
    }

    static func current() -> Snapshot {
        var out = Snapshot()
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return out }
        defer { freeifaddrs(list) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            let flags = Int32(ifa.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let address = ipAddress(ifa.ifa_addr),
                  let mask = ipAddress(ifa.ifa_netmask, family: Int32(ifa.ifa_addr.pointee.sa_family)),
                  let prefix = IPPrefix(address: address, netmask: mask) else { continue }
            let name = String(cString: ifa.ifa_name)
            if ["utun", "ipsec", "ppp", "tun", "tap", "wg"].contains(where: name.hasPrefix) {
                out.vpn.append(prefix)
                if SourceAddressFilter.tailscalePrefixes.contains(where: { $0.contains(address) }) {
                    out.tailscaleAddresses.append(address)
                }
            } else if name.hasPrefix("en") || name.hasPrefix("bridge") {
                // AWDL, llw, gif, stf and other virtual interfaces are left out.
                out.physical.append(prefix)
            }
        }
        // IPv4 first: easier to type on the iPad.
        out.tailscaleAddresses.sort { $0.isIPv4 && !$1.isIPv4 }
        return out
    }

    static func filter(allowVPN: Bool) -> SourceAddressFilter {
        let s = current()
        return SourceAddressFilter(physicalPrefixes: s.physical, vpnInterfacePrefixes: s.vpn, allowVPN: allowVPN)
    }

    /// The peer's IP, or nil for a name or unknown endpoint (refused by the filter).
    static func peerAddress(_ endpoint: NWEndpoint) -> InetAddress? {
        guard case .hostPort(let host, _) = endpoint else { return nil }
        switch host {
        case .ipv4(let a): return InetAddress(bytes: [UInt8](a.rawValue))
        case .ipv6(let a): return InetAddress(bytes: [UInt8](a.rawValue))
        default: return nil
        }
    }

    /// Reads the address bytes of a sockaddr of `family` (the interface address's family:
    /// netmask sockaddrs may carry no family, and BSD shortens them, so missing bytes are 0).
    private static func ipAddress(_ sa: UnsafeMutablePointer<sockaddr>?, family: Int32? = nil) -> InetAddress? {
        guard let sa else { return nil }
        let fam = family ?? Int32(sa.pointee.sa_family)
        let (offset, count): (Int, Int)
        switch fam {
        case AF_INET: (offset, count) = (MemoryLayout<sockaddr_in>.offset(of: \.sin_addr)!, 4)
        case AF_INET6: (offset, count) = (MemoryLayout<sockaddr_in6>.offset(of: \.sin6_addr)!, 16)
        default: return nil
        }
        let length = Int(sa.pointee.sa_len)
        let raw = UnsafeRawPointer(sa)
        let bytes = (0..<count).map { i -> UInt8 in
            offset + i < length ? raw.load(fromByteOffset: offset + i, as: UInt8.self) : 0
        }
        return InetAddress(bytes: bytes)
    }
}
