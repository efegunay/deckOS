import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// An IPv4 or IPv6 address as raw bytes (4 or 16). IPv4-mapped IPv6 (`::ffff:a.b.c.d`) is
/// stored as IPv4, so one rule covers both spellings.
public struct InetAddress: Hashable, Sendable, CustomStringConvertible {
    public let bytes: [UInt8]

    public var isIPv4: Bool { bytes.count == 4 }

    public init?(bytes: [UInt8]) {
        if bytes.count == 16, bytes[0..<10].allSatisfy({ $0 == 0 }), bytes[10] == 0xff, bytes[11] == 0xff {
            self.bytes = Array(bytes[12...])
        } else if bytes.count == 4 || bytes.count == 16 {
            self.bytes = bytes
        } else {
            return nil
        }
    }

    /// Parses dotted IPv4 or textual IPv6. A zone (`fe80::1%en0`) is dropped; brackets are not
    /// accepted. Host names are not resolved.
    public init?(_ text: String) {
        let plain = text.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init) ?? text
        guard !plain.isEmpty, plain.utf8.count <= 45 else { return nil }
        var v4 = [UInt8](repeating: 0, count: 4)
        if inet_pton(AF_INET, plain, &v4) == 1 {
            self.init(bytes: v4)
            return
        }
        var v6 = [UInt8](repeating: 0, count: 16)
        if inet_pton(AF_INET6, plain, &v6) == 1 {
            self.init(bytes: v6)
            return
        }
        return nil
    }

    public var description: String {
        if isIPv4 { return bytes.map(String.init).joined(separator: ".") }
        return stride(from: 0, to: 16, by: 2)
            .map { String(UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]), radix: 16) }
            .joined(separator: ":")
    }
}

/// An address prefix such as `100.64.0.0/10`.
public struct IPPrefix: Hashable, Sendable, CustomStringConvertible {
    public let address: InetAddress
    public let length: Int

    public init?(address: InetAddress, length: Int) {
        guard (0...(address.bytes.count * 8)).contains(length) else { return nil }
        self.address = address
        self.length = length
    }

    /// `a.b.c.d/n` or `x::y/n`.
    public init?(_ text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let a = InetAddress(String(parts[0])), let n = Int(parts[1]) else { return nil }
        // An IPv4-mapped prefix keeps only its IPv4 part.
        let length = (a.isIPv4 && parts[0].contains(":")) ? n - 96 : n
        self.init(address: a, length: length)
    }

    /// The prefix of an interface address and its netmask (as `getifaddrs` gives them).
    public init?(address: InetAddress, netmask: InetAddress) {
        guard address.bytes.count == netmask.bytes.count else { return nil }
        let length = netmask.bytes.reduce(0) { $0 + $1.nonzeroBitCount }
        self.init(address: address, length: length)
    }

    public func contains(_ other: InetAddress) -> Bool {
        guard other.bytes.count == address.bytes.count else { return false }
        var remaining = length
        for i in 0..<address.bytes.count where remaining > 0 {
            let bits = min(8, remaining)
            let mask = UInt8(truncatingIfNeeded: 0xff << (8 - bits))
            if address.bytes[i] & mask != other.bytes[i] & mask { return false }
            remaining -= bits
        }
        return true
    }

    public var description: String { "\(address)/\(length)" }
}

/// The source address filter (security.md 7, 9). Defence in depth only: auth decides who may
/// act (security.md 4). A refused connection is closed before TLS.
public struct SourceAddressFilter: Equatable, Sendable {
    public enum Verdict: Equatable, Sendable {
        /// Loopback, link-local or a prefix of a physical interface (Wi-Fi, Ethernet).
        case local
        /// A VPN address, accepted because "Allow access over VPN" is on (security.md 9).
        case vpn
        case refused
    }

    /// Tailscale's ranges (security.md 7, 9): CGNAT space and its IPv6 ULA prefix.
    public static let tailscalePrefixes: [IPPrefix] = [IPPrefix("100.64.0.0/10")!,
                                                       IPPrefix("fd7a:115c:a1e0::/48")!]
    public static let alwaysLocal: [IPPrefix] = [IPPrefix("127.0.0.0/8")!, IPPrefix("::1/128")!,
                                                 IPPrefix("169.254.0.0/16")!, IPPrefix("fe80::/10")!]

    /// Prefixes directly attached to the host's physical interfaces.
    public var physicalPrefixes: [IPPrefix]
    /// Prefixes of the host's VPN interfaces (`utun*`, `ipsec*`, `ppp*`).
    public var vpnInterfacePrefixes: [IPPrefix]
    /// "Allow access over VPN" (security.md 9). Off by default.
    public var allowVPN: Bool

    public init(physicalPrefixes: [IPPrefix] = [], vpnInterfacePrefixes: [IPPrefix] = [],
                allowVPN: Bool = false) {
        self.physicalPrefixes = physicalPrefixes
        self.vpnInterfacePrefixes = vpnInterfacePrefixes
        self.allowVPN = allowVPN
    }

    /// VPN ranges win over a physical prefix that happens to overlap them, so a VPN address is
    /// never treated as local (and never gets script rights meant for the home network).
    public func verdict(for address: InetAddress) -> Verdict {
        if Self.alwaysLocal.contains(where: { $0.contains(address) }) { return .local }
        let isVPN = (Self.tailscalePrefixes + vpnInterfacePrefixes).contains { $0.contains(address) }
        if isVPN { return allowVPN ? .vpn : .refused }
        if physicalPrefixes.contains(where: { $0.contains(address) }) { return .local }
        return .refused
    }

    /// An address that does not parse (e.g. a name instead of an IP) is refused.
    public func verdict(for text: String) -> Verdict {
        InetAddress(text).map(verdict(for:)) ?? .refused
    }
}

/// A host address the iPad keeps for remote access (protocol.md 10): a DNS name such as a
/// Tailscale MagicDNS name, or an IP. Comes from the pairing QR (`a`) or the user.
public enum RemoteHostAddress {
    public static let maxLength = 253

    /// Letters, digits, `.` and `-`, or an IPv6 address: no scheme, port, path or spaces.
    public static func isValid(_ text: String) -> Bool {
        guard (1...maxLength).contains(text.utf8.count), !text.hasPrefix("-"), !text.hasPrefix(".") else {
            return false
        }
        // A colon only in an IPv6 address, so `name:port` is refused.
        if text.contains(":") { return InetAddress(text) != nil && !text.contains("%") }
        return text.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static let allowed = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:")
}
