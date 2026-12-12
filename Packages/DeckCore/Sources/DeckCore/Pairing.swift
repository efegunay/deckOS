import Foundation

// MARK: - QR invite (security.md 4.2 step 2)

/// What the Mac's pairing QR carries:
/// `deckos://pair?v=1&hid=<hostID>&fp=<fingerprint>&s=<secret>&exp=<unix seconds>&n=<host name>`.
/// The secret is only ever shown on screen; never log `uri` (security.md 11).
public struct PairingInvite: Equatable, Sendable {
    public static let scheme = "deckos"
    public static let version = 1
    public static let maxHostNameLength = 64

    public var hostID: String
    /// base64url SHA-256 of the host certificate's SPKI.
    public var fingerprint: String
    public var secret: Data
    /// Unix seconds after which the host no longer accepts this secret.
    public var expires: Int
    public var hostName: String

    public init(hostID: String, fingerprint: String, secret: Data, expires: Int, hostName: String) {
        self.hostID = hostID
        self.fingerprint = fingerprint
        self.secret = secret
        self.expires = expires
        self.hostName = String(sanitizedName(hostName).prefix(Self.maxHostNameLength))
    }

    public enum ParseError: Error, Equatable, Sendable {
        case notAnInvite, unsupportedVersion, badField(String)
    }

    public var uri: String { uri(address: nil) }

    /// The QR text. `address` is the optional `a` for remote access over the user's VPN
    /// (protocol.md 10), e.g. the Mac's Tailscale IP; an invalid one is left out. It only tells
    /// the iPad where to look: identity still comes from `fp` alone (security.md 9).
    public func uri(address: String?) -> String {
        var c = URLComponents()
        c.scheme = Self.scheme
        c.host = "pair"
        c.queryItems = [
            URLQueryItem(name: "v", value: String(Self.version)),
            URLQueryItem(name: "hid", value: hostID),
            URLQueryItem(name: "fp", value: fingerprint),
            URLQueryItem(name: "s", value: Base64URL.encode(secret)),
            URLQueryItem(name: "exp", value: String(expires)),
            URLQueryItem(name: "n", value: hostName),
        ]
        if let address, RemoteHostAddress.isValid(address) {
            c.queryItems?.append(URLQueryItem(name: "a", value: address))
        }
        return c.string ?? ""
    }

    /// Parses and checks every field. Unknown parameters are ignored, and so is `a`: read it
    /// with `address(in:)`.
    public static func parse(_ uri: String) throws -> PairingInvite {
        guard uri.utf8.count <= 1024, let c = URLComponents(string: uri),
              c.scheme?.lowercased() == scheme, c.host?.lowercased() == "pair" else {
            throw ParseError.notAnInvite
        }
        var q: [String: String] = [:]
        for item in c.queryItems ?? [] where q[item.name] == nil { q[item.name] = item.value }
        guard q["v"] == String(version) else { throw ParseError.unsupportedVersion }
        guard let hid = q["hid"], DeckCrypto.isValidHostID(hid) else { throw ParseError.badField("hid") }
        guard let fp = q["fp"], Base64URL.decode(fp)?.count == 32 else { throw ParseError.badField("fp") }
        guard let s = q["s"].flatMap(Base64URL.decode), s.count == DeckCrypto.secretLength else {
            throw ParseError.badField("s")
        }
        guard let exp = q["exp"].flatMap(Int.init), exp > 0 else { throw ParseError.badField("exp") }
        let name = q["n"] ?? ""
        return PairingInvite(hostID: hid, fingerprint: fp, secret: s, expires: exp, hostName: name)
    }

    /// The optional remote-access address `a` of a QR text (protocol.md 10), if it is a valid
    /// host name or IP (`RemoteHostAddress`). A malformed one is dropped: the iPad then finds
    /// the Mac over Bonjour only.
    public static func address(in uri: String) -> String? {
        guard uri.utf8.count <= 1024, let c = URLComponents(string: uri) else { return nil }
        guard let a = c.queryItems?.first(where: { $0.name == "a" })?.value else { return nil }
        return RemoteHostAddress.isValid(a) ? a : nil
    }
}

/// Drops control characters and trims, for names shown on the other screen.
func sanitizedName(_ s: String) -> String {
    String(String.UnicodeScalarView(s.unicodeScalars.filter {
        !$0.properties.generalCategory.isControlOrFormat
    })).trimmingCharacters(in: .whitespacesAndNewlines)
}

private extension Unicode.GeneralCategory {
    var isControlOrFormat: Bool {
        switch self {
        case .control, .format, .lineSeparator, .paragraphSeparator: return true
        default: return false
        }
    }
}

// MARK: - Paired devices (security.md 4.2 step 8, 4.4, 6)

/// One paired iPad. Only its public key is stored (`devices.json`, 0600).
public struct PairedDevice: Codable, Equatable, Sendable {
    public var deviceID: String
    public var name: String
    /// X9.63 public key, base64url.
    public var publicKey: String
    public var pairedAt: Date
    public var lastSeen: Date?
    /// "May answer Claude permission prompts" (security.md 5.5, 6): per device, off for a newly
    /// paired device (re-pairing too), turned on from the Mac menu.
    public var claudeApprovals: Bool
    /// "Can Type to Claude" (security.md 5.16 "Typed text"): free text from this device. Off for a
    /// new device; only counts while `claudeApprovals` is on too.
    public var claudeCompose: Bool
    /// "Confirm Typed Text on Mac": the text waits for "Send" on the Mac (K8). Off by default.
    public var claudeComposeConfirm: Bool

    public init(deviceID: String, name: String, publicKey: String, pairedAt: Date, lastSeen: Date? = nil,
                claudeApprovals: Bool = false, claudeCompose: Bool = false, claudeComposeConfirm: Bool = false) {
        self.deviceID = deviceID
        self.name = name
        self.publicKey = publicKey
        self.pairedAt = pairedAt
        self.lastSeen = lastSeen
        self.claudeApprovals = claudeApprovals
        self.claudeCompose = claudeCompose
        self.claudeComposeConfirm = claudeComposeConfirm
    }

    private enum CodingKeys: String, CodingKey {
        case deviceID, name, publicKey, pairedAt, lastSeen, claudeApprovals, claudeCompose, claudeComposeConfirm
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try c.decode(String.self, forKey: .deviceID)
        name = try c.decode(String.self, forKey: .name)
        publicKey = try c.decode(String.self, forKey: .publicKey)
        pairedAt = try c.decode(Date.self, forKey: .pairedAt)
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen)
        // Files written before this field: off.
        claudeApprovals = try c.decodeIfPresent(Bool.self, forKey: .claudeApprovals) ?? false
        claudeCompose = try c.decodeIfPresent(Bool.self, forKey: .claudeCompose) ?? false
        claudeComposeConfirm = try c.decodeIfPresent(Bool.self, forKey: .claudeComposeConfirm) ?? false
    }
}

public struct DeviceRegistry: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public var schemaVersion: Int
    public var devices: [PairedDevice]

    public init(devices: [PairedDevice] = []) {
        schemaVersion = Self.currentSchemaVersion
        self.devices = devices
    }

    public func device(id: String) -> PairedDevice? {
        devices.first { $0.deviceID == id }
    }

    /// Adds the device, replacing an earlier record of the same key (re-pairing).
    public mutating func add(_ device: PairedDevice) {
        devices.removeAll { $0.deviceID == device.deviceID }
        devices.append(device)
    }

    public mutating func remove(id: String) {
        devices.removeAll { $0.deviceID == id }
    }

    public mutating func touch(id: String, at date: Date) {
        if let i = devices.firstIndex(where: { $0.deviceID == id }) { devices[i].lastSeen = date }
    }

    /// The per-device "may answer Claude permission prompts" switch (security.md 5.5).
    public mutating func setClaudeApprovals(id: String, _ on: Bool) {
        if let i = devices.firstIndex(where: { $0.deviceID == id }) { devices[i].claudeApprovals = on }
    }

    /// The per-device "Can Type to Claude" switch (security.md 5.16 "Typed text").
    public mutating func setClaudeCompose(id: String, _ on: Bool) {
        if let i = devices.firstIndex(where: { $0.deviceID == id }) { devices[i].claudeCompose = on }
    }

    /// The per-device "Confirm Typed Text on Mac" switch (security.md 5.16, K8).
    public mutating func setClaudeComposeConfirm(id: String, _ on: Bool) {
        if let i = devices.firstIndex(where: { $0.deviceID == id }) { devices[i].claudeComposeConfirm = on }
    }

    public static func decode(_ data: Data) throws -> DeviceRegistry {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let registry = try decoder.decode(DeviceRegistry.self, from: data)
        guard registry.schemaVersion == currentSchemaVersion else {
            throw ConfigError.unsupportedSchemaVersion(registry.schemaVersion)
        }
        return registry
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

// MARK: - Host pairing window (security.md 4.2 steps 1, 6-8)

/// A device waiting for "Add" on the Mac.
public struct PendingPairing: Equatable, Sendable {
    public var deviceID: String
    public var deviceName: String
    public var publicKey: Data
    /// 6-digit code the Mac shows next to the name; the iPad shows the same one.
    public var sas: String
    public var requestedAt: Double
}

public enum PairDecision: Equatable, Sendable {
    /// Valid request: show name and code on the Mac and wait for "Add".
    case awaitingConfirmation(PendingPairing)
    /// `pairing_closed`: no window open (or it expired, or was closed by failures).
    case closed
    /// `busy`: another request is waiting for the Mac (security.md 4.2 step 6).
    case busy
    /// `pairing_rejected`: wrong proof, bad signature, malformed fields, or blocked address.
    case rejected
}

/// The Mac's pairing mode: one-use 32-byte secret, open 120 s (security.md 4.2).
/// Not thread-safe; the host drives it from one queue. Time is seconds on any monotonic clock.
public struct PairingWindow: Sendable {
    public static let duration: Double = 120
    public static let confirmTimeout: Double = 60
    public static let maxBadProofsPerAddress = 3
    public static let maxBadProofsTotal = 10

    public let secret: Data
    public let openedAt: Double
    public private(set) var isClosed = false
    public private(set) var pending: PendingPairing?
    private var badProofsByAddress: [String: Int] = [:]
    private var badProofsTotal = 0

    public init(secret: Data = DeckCrypto.randomBytes(DeckCrypto.secretLength), now: Double) {
        self.secret = secret
        self.openedAt = now
    }

    public var expiresAt: Double { openedAt + Self.duration }

    public func isOpen(now: Double) -> Bool { !isClosed && now < expiresAt }

    /// Checks a `pair.request` that arrived on a TLS session with channel binding `cb` from
    /// `address`. Proof is compared in constant time, then the device's signature is checked.
    public mutating func evaluate(_ request: PairRequestBody, hostID: String, channelBinding cb: Data,
                                  address: String, now: Double) -> PairDecision {
        guard isOpen(now: now) else { return .closed }
        guard (badProofsByAddress[address] ?? 0) < Self.maxBadProofsPerAddress else { return .rejected }
        if let p = pending {
            guard now - p.requestedAt >= Self.confirmTimeout else { return .busy }
            pending = nil   // the Mac never answered: the earlier request is rejected (step 7)
        }
        guard request.hostID == hostID,
              let publicKey = Base64URL.decode(request.publicKey),
              DeckCrypto.isValidP256PublicKey(publicKey),
              let proof = Base64URL.decode(request.proof),
              let signature = Base64URL.decode(request.signature) else { return .rejected }
        let transcript = Transcript.pair(hostID: hostID, publicKey: publicKey, channelBinding: cb)
        guard DeckCrypto.isValidPairingProof(proof, secret: secret, transcript: transcript) else {
            badProofsByAddress[address, default: 0] += 1
            badProofsTotal += 1
            if badProofsTotal >= Self.maxBadProofsTotal { isClosed = true }
            return .rejected
        }
        guard DeckCrypto.verify(signature: signature, of: transcript, publicKey: publicKey) else {
            return .rejected
        }
        let name = String(sanitizedName(request.deviceName).prefix(PairingInvite.maxHostNameLength))
        let p = PendingPairing(deviceID: DeckCrypto.deviceID(publicKey: publicKey),
                               deviceName: name.isEmpty ? "iPad" : name, publicKey: publicKey,
                               sas: DeckCrypto.sasCode(channelBinding: cb), requestedAt: now)
        pending = p
        return .awaitingConfirmation(p)
    }

    /// The Mac pressed "Add". Returns the device to store and closes the window (one use).
    public mutating func confirm(deviceID: String, now: Double) -> PendingPairing? {
        guard !isClosed, let p = pending, p.deviceID == deviceID,
              now - p.requestedAt < Self.confirmTimeout else { return nil }
        pending = nil
        isClosed = true
        return p
    }

    /// The Mac pressed "Reject", or the waiting connection went away.
    public mutating func dropPending(deviceID: String) {
        if pending?.deviceID == deviceID { pending = nil }
    }

    public mutating func close() {
        isClosed = true
        pending = nil
    }
}

// MARK: - Auth throttle (security.md 4.3 step 4)

/// After 5 failed auths from one address within a minute, that address is refused for a minute.
public struct AuthThrottle: Sendable {
    public static let maxFailures = 5
    public static let window: Double = 60
    public static let blockFor: Double = 60

    private var failures: [String: [Double]] = [:]
    private var blockedUntil: [String: Double] = [:]

    public init() {}

    public func isBlocked(_ address: String, now: Double) -> Bool {
        (blockedUntil[address] ?? -.infinity) > now
    }

    public mutating func recordFailure(_ address: String, now: Double) {
        var list = (failures[address] ?? []).filter { now - $0 < Self.window }
        list.append(now)
        if list.count >= Self.maxFailures {
            blockedUntil[address] = now + Self.blockFor
            list.removeAll()
        }
        failures[address] = list
        // Keep memory bounded against many source addresses.
        if failures.count > 1024 {
            failures = failures.filter { now - ($0.value.last ?? -.infinity) < Self.window }
        }
        if blockedUntil.count > 1024 { blockedUntil = blockedUntil.filter { $0.value > now } }
    }
}
