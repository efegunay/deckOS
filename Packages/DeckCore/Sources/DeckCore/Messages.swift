import Foundation

/// One wire message: `{ "type", "id"?, "re"?, "body" }` (protocol.md 3).
/// Unknown fields are ignored; an unknown `type` decodes to `.unknown` so the receiver can
/// answer `unknown_type` (or close before auth) instead of failing the whole frame.
public struct Envelope: Equatable, Sendable {
    public var id: Int?
    public var re: Int?
    public var message: Message

    public init(id: Int? = nil, re: Int? = nil, _ message: Message) {
        self.id = id
        self.re = re
        self.message = message
    }

    public var type: MessageType { message.type }
}

public enum Message: Equatable, Sendable {
    case hello(HelloBody)
    case pairRequest(PairRequestBody)
    case pairAccept(PairAcceptBody)
    case authChallenge(AuthChallengeBody)
    case authResponse(AuthResponseBody)
    case authOK
    case snapshot(SnapshotBody)
    case statePatch(StatePatchBody)
    case pageShow(PageShowBody)
    case input(InputBody)
    case iconRequest(IconRequestBody)
    case iconData(IconDataBody)
    case resync(ResyncBody)
    case promptShow(PromptShowBody)
    case promptClear(PromptClearBody)
    case promptAnswer(PromptAnswerBody)
    case pageRequest(PageRequestBody)
    case claudeCompose(ClaudeComposeBody)
    case claudeComposeResult(ClaudeComposeResultBody)
    case claudeSelect(ClaudeSelectBody)
    case claudeChat(ClaudeChatBody)
    case ping
    case pong
    case error(ErrorBody)
    case unknown(type: String)

    public var type: MessageType {
        switch self {
        case .hello: return .hello
        case .pairRequest: return .pairRequest
        case .pairAccept: return .pairAccept
        case .authChallenge: return .authChallenge
        case .authResponse: return .authResponse
        case .authOK: return .authOK
        case .snapshot: return .snapshot
        case .statePatch: return .statePatch
        case .pageShow: return .pageShow
        case .input: return .input
        case .iconRequest: return .iconRequest
        case .iconData: return .iconData
        case .resync: return .resync
        case .promptShow: return .promptShow
        case .promptClear: return .promptClear
        case .promptAnswer: return .promptAnswer
        case .pageRequest: return .pageRequest
        case .claudeCompose: return .claudeCompose
        case .claudeComposeResult: return .claudeComposeResult
        case .claudeSelect: return .claudeSelect
        case .claudeChat: return .claudeChat
        case .ping: return .ping
        case .pong: return .pong
        case .error: return .error
        case .unknown(let raw): return .unknown(raw)
        }
    }
}

extension Envelope: Codable {
    private enum CodingKeys: String, CodingKey { case type, id, re, body }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id)
        re = try c.decodeIfPresent(Int.self, forKey: .re)
        let raw = try c.decode(String.self, forKey: .type)
        // `body` is required by the protocol; an empty object is fine.
        guard c.contains(.body) else {
            throw DecodingError.keyNotFound(CodingKeys.body, .init(codingPath: c.codingPath,
                debugDescription: "message has no body"))
        }
        func body<T: Decodable>(_: T.Type) throws -> T { try c.decode(T.self, forKey: .body) }
        switch MessageType(rawValue: raw) {
        case .hello: message = .hello(try body(HelloBody.self))
        case .pairRequest: message = .pairRequest(try body(PairRequestBody.self))
        case .pairAccept: message = .pairAccept(try body(PairAcceptBody.self))
        case .authChallenge: message = .authChallenge(try body(AuthChallengeBody.self))
        case .authResponse: message = .authResponse(try body(AuthResponseBody.self))
        case .authOK: _ = try body(EmptyBody.self); message = .authOK
        case .snapshot: message = .snapshot(try body(SnapshotBody.self))
        case .statePatch: message = .statePatch(try body(StatePatchBody.self))
        case .pageShow: message = .pageShow(try body(PageShowBody.self))
        case .input: message = .input(try body(InputBody.self))
        case .iconRequest: message = .iconRequest(try body(IconRequestBody.self))
        case .iconData: message = .iconData(try body(IconDataBody.self))
        case .resync: message = .resync(try body(ResyncBody.self))
        case .promptShow: message = .promptShow(try body(PromptShowBody.self))
        case .promptClear: message = .promptClear(try body(PromptClearBody.self))
        case .promptAnswer: message = .promptAnswer(try body(PromptAnswerBody.self))
        case .pageRequest: message = .pageRequest(try body(PageRequestBody.self))
        case .claudeCompose: message = .claudeCompose(try body(ClaudeComposeBody.self))
        case .claudeComposeResult: message = .claudeComposeResult(try body(ClaudeComposeResultBody.self))
        case .claudeSelect: message = .claudeSelect(try body(ClaudeSelectBody.self))
        case .claudeChat: message = .claudeChat(try body(ClaudeChatBody.self))
        case .ping: _ = try body(EmptyBody.self); message = .ping
        case .pong: _ = try body(EmptyBody.self); message = .pong
        case .error: message = .error(try body(ErrorBody.self))
        case .unknown(let raw): message = .unknown(type: raw)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type.rawValue, forKey: .type)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encodeIfPresent(re, forKey: .re)
        switch message {
        case .hello(let b): try c.encode(b, forKey: .body)
        case .pairRequest(let b): try c.encode(b, forKey: .body)
        case .pairAccept(let b): try c.encode(b, forKey: .body)
        case .authChallenge(let b): try c.encode(b, forKey: .body)
        case .authResponse(let b): try c.encode(b, forKey: .body)
        case .snapshot(let b): try c.encode(b, forKey: .body)
        case .statePatch(let b): try c.encode(b, forKey: .body)
        case .pageShow(let b): try c.encode(b, forKey: .body)
        case .input(let b): try c.encode(b, forKey: .body)
        case .iconRequest(let b): try c.encode(b, forKey: .body)
        case .iconData(let b): try c.encode(b, forKey: .body)
        case .resync(let b): try c.encode(b, forKey: .body)
        case .promptShow(let b): try c.encode(b, forKey: .body)
        case .promptClear(let b): try c.encode(b, forKey: .body)
        case .promptAnswer(let b): try c.encode(b, forKey: .body)
        case .pageRequest(let b): try c.encode(b, forKey: .body)
        case .claudeCompose(let b): try c.encode(b, forKey: .body)
        case .claudeComposeResult(let b): try c.encode(b, forKey: .body)
        case .claudeSelect(let b): try c.encode(b, forKey: .body)
        case .claudeChat(let b): try c.encode(b, forKey: .body)
        case .error(let b): try c.encode(b, forKey: .body)
        case .authOK, .ping, .pong, .unknown: try c.encode(EmptyBody(), forKey: .body)
        }
    }
}

/// Only `type`, `id` and `re` of a frame. When `WireCoding.decode` fails on a bad body, the
/// receiver decodes this to answer `error bad_message` with `re` (protocol.md 3).
public struct EnvelopeHeader: Codable, Equatable, Sendable {
    public var type: String
    public var id: Int?
    public var re: Int?

    public var messageType: MessageType { MessageType(rawValue: type) }

    public static func decode(_ data: Data) throws -> EnvelopeHeader {
        try JSONDecoder().decode(EnvelopeHeader.self, from: data)
    }
}

/// JSON coding with the protocol's rules: UTF-8, no NaN/infinity (the default Foundation
/// strategies throw on them), stable key order for tests and logs.
public enum WireCoding {
    public static func encode(_ envelope: Envelope) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(envelope)
    }

    public static func decode(_ data: Data) throws -> Envelope {
        try JSONDecoder().decode(Envelope.self, from: data)
    }
}

public struct EmptyBody: Codable, Equatable, Sendable {
    public init() {}
}

// MARK: - Handshake (protocol.md 5)

public enum Role: String, Codable, Sendable {
    case host, remote
}

public struct AppInfo: Codable, Equatable, Sendable {
    public var name: String
    public var version: String
    public var build: String

    public init(name: String, version: String, build: String) {
        self.name = name
        self.version = version
        self.build = build
    }
}

public struct ScreenInfo: Codable, Equatable, Sendable {
    public var width: Double
    public var height: Double
    public var scale: Double

    public init(width: Double, height: Double, scale: Double) {
        self.width = width
        self.height = height
        self.scale = scale
    }
}

public struct DeviceInfo: Codable, Equatable, Sendable {
    public var kind: String
    public var name: String
    public var screen: ScreenInfo?

    public init(kind: String, name: String, screen: ScreenInfo? = nil) {
        self.kind = kind
        self.name = name
        self.screen = screen
    }
}

/// `hello` in both directions. The remote sends `protocol`; the host answers with `selected`
/// and `hostID` (protocol.md 5.1).
public struct HelloBody: Codable, Equatable, Sendable {
    public var `protocol`: VersionRange?
    public var selected: Int?
    public var hostID: String?
    public var app: AppInfo
    public var role: Role
    public var device: DeviceInfo?
    public var capabilities: [String]

    public init(protocol: VersionRange? = nil, selected: Int? = nil, hostID: String? = nil,
                app: AppInfo, role: Role, device: DeviceInfo? = nil, capabilities: [String] = []) {
        self.protocol = `protocol`
        self.selected = selected
        self.hostID = hostID
        self.app = app
        self.role = role
        self.device = device
        self.capabilities = capabilities
    }

    private enum CodingKeys: String, CodingKey {
        case `protocol`, selected, hostID, app, role, device, capabilities
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.protocol = try c.decodeIfPresent(VersionRange.self, forKey: .protocol)
        selected = try c.decodeIfPresent(Int.self, forKey: .selected)
        hostID = try c.decodeIfPresent(String.self, forKey: .hostID)
        app = try c.decode(AppInfo.self, forKey: .app)
        role = try c.decode(Role.self, forKey: .role)
        device = try c.decodeIfPresent(DeviceInfo.self, forKey: .device)
        capabilities = try c.decodeIfPresent([String].self, forKey: .capabilities) ?? []
    }
}

// MARK: - Pairing and auth message shapes (security.md 4.2, 4.3)
// Only the wire shapes live here. Signing, verification and the transcript encoding are
// security-sensitive and come with the pairing work, not in this package skeleton.

public struct PairRequestBody: Codable, Equatable, Sendable {
    public var hostID: String
    public var deviceName: String
    /// X9.63 uncompressed P-256 public key, base64url.
    public var publicKey: String
    /// HMAC-SHA256(s, T_pair), base64url.
    public var proof: String
    /// ECDSA-P256-SHA256 over T_pair, base64url.
    public var signature: String

    public init(hostID: String, deviceName: String, publicKey: String, proof: String, signature: String) {
        self.hostID = hostID
        self.deviceName = deviceName
        self.publicKey = publicKey
        self.proof = proof
        self.signature = signature
    }
}

public struct PairAcceptBody: Codable, Equatable, Sendable {
    public var deviceID: String
    public init(deviceID: String) { self.deviceID = deviceID }
}

public struct AuthChallengeBody: Codable, Equatable, Sendable {
    public var nonce: String
    public init(nonce: String) { self.nonce = nonce }
}

public struct AuthResponseBody: Codable, Equatable, Sendable {
    public var deviceID: String
    public var signature: String

    public init(deviceID: String, signature: String) {
        self.deviceID = deviceID
        self.signature = signature
    }
}

// MARK: - Errors (protocol.md 3)

public struct ErrorBody: Codable, Equatable, Sendable {
    public var code: ErrorCode
    /// Debug text only; the remote builds user-facing text from `code`.
    public var message: String?
    /// Host's supported range, sent with `version_unsupported`.
    public var host: VersionRange?

    public init(code: ErrorCode, message: String? = nil, host: VersionRange? = nil) {
        self.code = code
        self.message = message
        self.host = host
    }
}

// MARK: - Icons and resync (protocol.md 7)

public struct IconRequestBody: Codable, Equatable, Sendable {
    public var hashes: [String]
    public init(hashes: [String]) { self.hashes = hashes }

    /// At most `Limits.iconHashesPerRequest` hashes per message.
    public var isWithinLimit: Bool { hashes.count <= Limits.iconHashesPerRequest }
}

public struct IconDataBody: Codable, Equatable, Sendable {
    public var hash: String
    public var mime: String
    /// Base64 image bytes. The remote must check SHA-256(bytes) == hash before using them.
    public var data: String

    public init(hash: String, mime: String, data: String) {
        self.hash = hash
        self.mime = mime
        self.data = data
    }
}

public struct ResyncBody: Codable, Equatable, Sendable {
    public var lastRevision: Int
    public init(lastRevision: Int) { self.lastRevision = lastRevision }
}

public struct PageShowBody: Codable, Equatable, Sendable {
    public var pageID: String
    public var revision: Int

    public init(pageID: String, revision: Int) {
        self.pageID = pageID
        self.revision = revision
    }
}
