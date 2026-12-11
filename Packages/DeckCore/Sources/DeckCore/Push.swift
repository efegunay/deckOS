import Foundation

// MARK: - Pushed values (security.md 5.11, protocol.md 7.6 `push`)

/// A value a local script pushed to `POST /v1/push/<name>` on 127.0.0.1:4318. Display only: it
/// never reaches a command, a URL or an action (K3).
public struct PushValue: Equatable, Sendable {
    /// Large line, at most `maxText` characters.
    public var text: String?
    /// Small line, at most `maxText` characters.
    public var detail: String?
    /// 0...1 meter.
    public var value: Double?
    public var tint: TileTint?
    /// Unix seconds after which the value is dropped; nil keeps it until the next push or a
    /// DeckHost restart.
    public var expiresAt: Double?

    public static let maxText = 48
    public static let maxTTL = 86_400.0

    public init(text: String? = nil, detail: String? = nil, value: Double? = nil,
                tint: TileTint? = nil, expiresAt: Double? = nil) {
        self.text = text
        self.detail = detail
        self.value = value
        self.tint = tint
        self.expiresAt = expiresAt
    }

    public var isEmpty: Bool { text == nil && detail == nil && value == nil }

    /// Reads a push body. Only typed fields are kept; control characters are dropped, long text
    /// is cut, a field of the wrong type or out of range is ignored, unknown fields are ignored.
    /// Nil if the body is not a JSON object. An object with nothing usable gives an empty value
    /// (which clears the tile).
    public static func parse(_ data: Data, now: Double) -> PushValue? {
        guard data.count <= PushEndpoint.maxBodyBytes,
              let dict = try? JSONDecoder().decode([String: PushField].self, from: data) else { return nil }
        var v = PushValue()
        if case .string(let s)? = dict["text"] { v.text = cleanText(s) }
        if case .string(let s)? = dict["detail"] { v.detail = cleanText(s) }
        if case .number(let n)? = dict["value"], n.isFinite, (0...1).contains(n) { v.value = n }
        if case .string(let t)? = dict["tint"] { v.tint = TileTint.allCases.first { $0.rawValue == t } }
        if case .number(let ttl)? = dict["ttl"], ttl.isFinite, ttl >= 1, ttl <= maxTTL { v.expiresAt = now + ttl }
        return v
    }

    /// Printable text without control characters, trimmed, at most `maxText` characters.
    static func cleanText(_ s: String) -> String? {
        let kept = String(String.UnicodeScalarView(s.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar)
                && !CharacterSet.illegalCharacters.contains(scalar)
                && scalar.properties.generalCategory != .format
        })).trimmingCharacters(in: .whitespaces)
        let cut = String(kept.prefix(maxText))
        return cut.isEmpty ? nil : cut
    }

    /// The tile (protocol.md 7.6 `push`): `text` and `detail` as the subtitle's two lines.
    /// `hidden` (a `"vpn": "hide"` tile on a VPN connection) sends only the title.
    public static func state(_ value: PushValue?, title: String, hidden: Bool, now: Double) -> ControlState {
        guard !hidden else { return ControlState(title: title, subtitle: "Gizli") }
        guard let value, !value.isEmpty, value.expiresAt.map({ $0 > now }) ?? true else {
            return ControlState(title: title, subtitle: "Veri yok")
        }
        let main = value.text ?? value.value.map { "%\(Int(($0 * 100).rounded()))" } ?? ""
        let subtitle = value.detail.map { "\(main)\n\($0)" } ?? main
        var state = ControlState(title: title, value: value.value, subtitle: subtitle)
        state.tint = value.tint
        return state
    }
}

/// One field of a push body; anything but a string or a number is `.other` and ignored.
enum PushField: Decodable {
    case string(String)
    case number(Double)
    case other

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        // Bool first: a JSON `true` must not become the number 1.
        if (try? c.decode(Bool.self)) != nil {
            self = .other
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else {
            self = .other
        }
    }
}

/// Pushed values by name, kept in memory only (security.md 5.11).
public struct PushStore: Equatable, Sendable {
    public private(set) var values: [String: PushValue] = [:]
    /// Accepted updates per name in the current second, for the 10/s limit.
    private var window: [String: (second: Int, count: Int)] = [:]

    public static let maxPerSecond = 10

    public init() {}

    /// Stores a parsed body for `name`; an empty value clears it. Returns the HTTP status:
    /// 200, or 429 past 10 updates a second for that name.
    public mutating func apply(_ value: PushValue, name: String, now: Double) -> Int {
        let second = Int(now.rounded(.down))
        let count = window[name].map { $0.second == second ? $0.count : 0 } ?? 0
        guard count < Self.maxPerSecond else { return 429 }
        window[name] = (second, count + 1)
        values[name] = value.isEmpty ? nil : value
        return 200
    }

    public func value(_ name: String) -> PushValue? { values[name] }

    /// Drops expired values and names no tile shows any more. True if anything was removed.
    @discardableResult
    public mutating func prune(now: Double, keep names: Set<String>) -> Bool {
        let before = values.count
        values = values.filter { names.contains($0.key) && ($0.value.expiresAt.map { $0 > now } ?? true) }
        window = window.filter { names.contains($0.key) }
        return values.count != before
    }

    /// The earliest expiry, so DeckHost can refresh the tile when it passes.
    public var nextExpiry: Double? { values.values.compactMap(\.expiresAt).min() }

    public static func == (a: PushStore, b: PushStore) -> Bool { a.values == b.values }
}

/// The `POST /v1/push/<name>` endpoint on the local listener (security.md 5.11).
public enum PushEndpoint {
    public static let pathPrefix = "/v1/push/"
    public static let maxBodyBytes = 4 * 1024
    /// Bytes of random token.
    public static let tokenBytes = 32

    /// `<name>`: lowercase letters, digits and `-`, 1...32 characters.
    public static func isValidName(_ name: String) -> Bool {
        (1...32).contains(name.utf8.count)
            && name.utf8.allSatisfy { (0x61...0x7a).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2d }
    }

    /// The name in a push path, or nil if `path` is not one (any query string is refused).
    public static func name(fromPath path: String) -> String? {
        guard path.hasPrefix(pathPrefix) else { return nil }
        return String(path.dropFirst(pathPrefix.count))
    }

    /// The token as written to `push-auth`: base64url without padding.
    public static func encodeToken(_ bytes: Data) -> String {
        bytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The `push-auth` file: one header line for `curl -H @file`, so the token stays off the
    /// command line.
    public static func authFileContents(token: String) -> String {
        "Authorization: Bearer \(token)\n"
    }

    /// The token in a `push-auth` file, or nil if the file is not one this host wrote.
    public static func token(fromAuthFile text: String) -> String? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "Authorization: Bearer "
        guard line.hasPrefix(prefix) else { return nil }
        let token = String(line.dropFirst(prefix.count))
        guard token.utf8.count >= 32, token.utf8.allSatisfy(isTokenByte) else { return nil }
        return token
    }

    private static func isTokenByte(_ b: UInt8) -> Bool {
        (0x41...0x5a).contains(b) || (0x61...0x7a).contains(b) || (0x30...0x39).contains(b)
            || b == 0x2d || b == 0x5f
    }

    /// Checks a push request in the order of security.md 5.11: Host, method, content type and
    /// size (via `LocalHTTP.checkLocalRequest`), then the token (401), then the name (404).
    /// Nil means accept; then `name` is valid and configured.
    public static func check(_ r: LocalHTTPRequest, port: UInt16, token: String?,
                             configured: Set<String>) -> Int? {
        guard let name = name(fromPath: r.path) else { return 404 }
        if let status = LocalHTTP.checkLocalRequest(r, port: port, paths: [r.path]) { return status }
        guard r.body.count <= maxBodyBytes else { return 413 }
        guard let token, let header = r.headers["authorization"], header.hasPrefix("Bearer "),
              DeckCrypto.constantTimeEquals(Data(header.dropFirst(7).utf8), Data(token.utf8)) else {
            return 401
        }
        guard isValidName(name), configured.contains(name) else { return 404 }
        return nil
    }
}
