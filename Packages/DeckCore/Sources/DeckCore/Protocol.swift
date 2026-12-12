import Foundation

/// Constants from docs/protocol.md (wire format v1).
public enum DeckProtocol {
    /// Protocol major version this build speaks (protocol.md 5.1).
    public static let version = 1
    public static let supported = VersionRange(min: 1, max: 1)
    /// Bonjour service type (protocol.md 2).
    public static let bonjourServiceType = "_deckos._tcp"
    /// WebSocket path (protocol.md 2).
    public static let webSocketPath = "/v1"
    /// Fixed TCP port the host listens on, so the iPad can reach it over a VPN where Bonjour
    /// does not work (protocol.md 2, 10). If it is taken, the host uses a random port and only
    /// Bonjour (local network) works.
    public static let port: UInt16 = 48_590

    /// Picks the highest major version both sides support, or nil if the ranges do not
    /// overlap (`version_unsupported`).
    public static func negotiate(local: VersionRange, remote: VersionRange) -> Int? {
        let low = max(local.min, remote.min)
        let high = min(local.max, remote.max)
        return low <= high ? high : nil
    }
}

/// Limits from the table in protocol.md section 2 and security.md section 7.
public enum Limits {
    public static let frameBytesBeforeAuth = 8 * 1024
    public static let frameBytesAfterAuth = 1024 * 1024
    public static let inputMessageBytes = 4 * 1024
    public static let keyDownsPerSecondPerConnection = 60
    public static let continuousEventsPerSecondPerControl = 30
    public static let resyncPerSecondPerConnection = 1
    public static let authTimeoutSeconds: Double = 10
    public static let pairingConnectionSeconds: Double = 90
    public static let iconHashesPerRequest = 16
    public static let iconBytesPerMinutePerConnection = 32 * 1024 * 1024
    public static let iconMaxBytes = 256 * 1024
    public static let authenticatedConnections = 4
    public static let unauthenticatedConnections = 8
    public static let pingAfterSilenceSeconds: Double = 15
    public static let deadAfterSilenceSeconds: Double = 45
    /// The remote's own, faster liveness (protocol.md 5.3): it pings after 3 s of silence and
    /// gives up after 10 s, so a lost Mac shows in seconds, not after 45 s.
    public static let remotePingAfterSilenceSeconds: Double = 3
    public static let remoteDeadAfterSilenceSeconds: Double = 10
    /// A key press after silence sends a ping at once; no frame within this time means dead.
    public static let remoteProbeSeconds: Double = 4
    public static let faderRange: ClosedRange<Double> = 0...1
    public static let rotaryDeltaRange: ClosedRange<Int> = -100...100
}

public struct VersionRange: Codable, Hashable, Sendable {
    public var min: Int
    public var max: Int

    public init(min: Int, max: Int) {
        self.min = min
        self.max = max
    }
}

/// Every message `type` in protocol.md. Unknown types decode to `.unknown`.
public enum MessageType: Hashable, Sendable {
    case hello
    case pairRequest
    case pairAccept
    case authChallenge
    case authResponse
    case authOK
    case snapshot
    case statePatch
    case pageShow
    case input
    case iconRequest
    case iconData
    case resync
    /// Claude Code permission prompts (protocol.md 7.7), only with `claudePrompt.v1`.
    case promptShow
    case promptClear
    case promptAnswer
    /// Swipe / page dots (protocol.md 7.3), only to a host that declared `pageRequest.v1`.
    case pageRequest
    /// Typed text to Claude (security.md 5.16 "Typed text"), only with `claudeCompose.v1`.
    case claudeCompose
    case claudeComposeResult
    /// Choose the reply target from a session's detail, only with `claudeSession.v1` (7.8).
    case claudeSelect
    /// The target session's chat (host → remote, protocol.md 7.9), only with `claudeChat.v1`.
    case claudeChat
    case ping
    case pong
    case error
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "hello": self = .hello
        case "pair.request": self = .pairRequest
        case "pair.accept": self = .pairAccept
        case "auth.challenge": self = .authChallenge
        case "auth.response": self = .authResponse
        case "auth.ok": self = .authOK
        case "snapshot": self = .snapshot
        case "state.patch": self = .statePatch
        case "page.show": self = .pageShow
        case "input": self = .input
        case "icon.request": self = .iconRequest
        case "icon.data": self = .iconData
        case "resync": self = .resync
        case "prompt.show": self = .promptShow
        case "prompt.clear": self = .promptClear
        case "prompt.answer": self = .promptAnswer
        case "page.request": self = .pageRequest
        case "claude.compose": self = .claudeCompose
        case "claude.composeResult": self = .claudeComposeResult
        case "claude.select": self = .claudeSelect
        case "claude.chat": self = .claudeChat
        case "ping": self = .ping
        case "pong": self = .pong
        case "error": self = .error
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .hello: return "hello"
        case .pairRequest: return "pair.request"
        case .pairAccept: return "pair.accept"
        case .authChallenge: return "auth.challenge"
        case .authResponse: return "auth.response"
        case .authOK: return "auth.ok"
        case .snapshot: return "snapshot"
        case .statePatch: return "state.patch"
        case .pageShow: return "page.show"
        case .input: return "input"
        case .iconRequest: return "icon.request"
        case .iconData: return "icon.data"
        case .resync: return "resync"
        case .promptShow: return "prompt.show"
        case .promptClear: return "prompt.clear"
        case .promptAnswer: return "prompt.answer"
        case .pageRequest: return "page.request"
        case .claudeCompose: return "claude.compose"
        case .claudeComposeResult: return "claude.composeResult"
        case .claudeSelect: return "claude.select"
        case .claudeChat: return "claude.chat"
        case .ping: return "ping"
        case .pong: return "pong"
        case .error: return "error"
        case .unknown(let raw): return raw
        }
    }

    /// What the host does with a message type arriving from a remote (security.md K1, K6;
    /// protocol.md 3). Before auth anything outside the handshake list closes the connection.
    /// `prompt.answer` (security.md 5.5) and `claude.compose` (5.16 "Typed text") are the two
    /// exceptions to "input only" (K1); a remote that did not declare their capability gets
    /// `unknown_type` for them (`HostConnection`).
    public func hostHandlingFromRemote(authenticated: Bool) -> RemoteMessageVerdict {
        if authenticated {
            switch self {
            case .input, .iconRequest, .resync, .promptAnswer, .pageRequest, .claudeCompose, .claudeSelect,
                 .ping, .pong:
                return .accept
            case .unknown:
                return .reject(.unknownType)
            default:
                // A known type a remote must never send after auth (e.g. snapshot, hello again).
                return .reject(.badMessage)
            }
        }
        switch self {
        case .hello, .pairRequest, .authResponse, .ping, .pong:
            return .accept
        default:
            return .close
        }
    }
}

public enum RemoteMessageVerdict: Equatable, Sendable {
    case accept
    /// Send `error` with this code and keep the connection.
    case reject(ErrorCode)
    /// Close the connection.
    case close
}

/// Error codes from protocol.md 3. Unknown codes are kept (forward compatibility).
public struct ErrorCode: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let versionUnsupported: ErrorCode = "version_unsupported"
    public static let authFailed: ErrorCode = "auth_failed"
    public static let pairingClosed: ErrorCode = "pairing_closed"
    public static let pairingRejected: ErrorCode = "pairing_rejected"
    public static let busy: ErrorCode = "busy"
    public static let unknownType: ErrorCode = "unknown_type"
    public static let badMessage: ErrorCode = "bad_message"
    public static let unknownControl: ErrorCode = "unknown_control"
    public static let unknownIcon: ErrorCode = "unknown_icon"
    public static let staleLayout: ErrorCode = "stale_layout"
    public static let rateLimited: ErrorCode = "rate_limited"
    public static let actionFailed: ErrorCode = "action_failed"
    public static let `internal`: ErrorCode = "internal"
}
