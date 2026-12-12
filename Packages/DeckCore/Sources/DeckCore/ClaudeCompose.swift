import Foundation

// Typed text from a remote into the target Claude Code session (security.md 5.16 "Typed text",
// protocol.md 7.8). The one remote → host message that carries text (K1 exception): only with
// `claudeCompose.v1`, only from a device marked "Can Type to Claude" on the Mac, never over VPN,
// with the same text rule, target check and rate as fixed replies.

public enum ClaudeCompose {
    /// Declared by both sides in `hello` (protocol.md 7.8).
    public static let capability = "claudeCompose.v1"
    /// Typing from a session's detail (protocol.md 7.8 "From a session"): `claude.select` and
    /// `claude.compose` without a key. Declared by both sides with `capability`.
    public static let sessionCapability = "claudeSession.v1"
    /// A larger frame is dropped (protocol.md 2).
    public static let maxBytes = 4 * 1024
    /// Per connection; extra ones are dropped. The 3 s per session rate applies too (5.16).
    public static let perSecond = 1
    /// Fixed replies offered as chips in the sheet (`ControlState.compose`).
    public static let maxChips = 8
}

/// Remote → host `claude.compose` (protocol.md 7.8). The host decides the target; the remote
/// only names the `claude.compose` key it opened the sheet from, or no key when it typed from a
/// session's detail (`claudeSession.v1`; the target is then the session it selected).
public struct ClaudeComposeBody: Codable, Equatable, Sendable {
    public var controlID: String?
    public var text: String
    /// From a session's detail (no key): the session the user picked with `claude.select`. The
    /// host sends only while that session is still the target (protocol.md 7.8 "From a session").
    public var channelID: Int?

    public init(controlID: String?, text: String, channelID: Int? = nil) {
        self.controlID = controlID
        self.text = text
        self.channelID = channelID
    }
}

/// Why a typed text was not sent (protocol.md 7.8). Unknown reasons are kept as text.
public enum ClaudeComposeFailure: String, Codable, Sendable {
    /// Replies are off on the Mac, the device is not marked, the key is not a
    /// `claude.compose` key, or the connection came over VPN.
    case notAllowed = "not_allowed"
    case noSession = "no_session"
    /// The target changed since the remote was told; the new one goes out with the result.
    case targetChanged = "target_changed"
    case invalidText = "invalid_text"
    case rateLimited = "rate_limited"
    /// "Cancel" (or no answer) in the Mac's confirmation.
    case cancelledOnMac = "cancelled_on_mac"
    /// The helper could not be written to.
    case notSent = "not_sent"
}

/// Host → remote `claude.composeResult`, with `re` set to the `claude.compose` id.
public struct ClaudeComposeResultBody: Codable, Equatable, Sendable {
    public var ok: Bool
    /// A `ClaudeComposeFailure` raw value when `ok` is false.
    public var reason: String?

    public init(ok: Bool, reason: String? = nil) {
        self.ok = ok
        self.reason = reason
    }

    public static let sent = ClaudeComposeResultBody(ok: true)

    public static func failed(_ reason: ClaudeComposeFailure) -> ClaudeComposeResultBody {
        ClaudeComposeResultBody(ok: false, reason: reason.rawValue)
    }

    public var failure: ClaudeComposeFailure? { reason.flatMap(ClaudeComposeFailure.init(rawValue:)) }
}

/// Remote → host `claude.select` (protocol.md 7.8 "From a session"): make the Claude Code
/// session of `channelID` (a session row's `TileRowInfo.channel`) the reply target, as a
/// `claude.target` key would. The host checks it is a connected channel helper that can be a
/// target; the remote never names a process or a folder (security.md 5.16).
public struct ClaudeSelectBody: Codable, Equatable, Sendable {
    public var channelID: Int

    public init(channelID: Int) {
        self.channelID = channelID
    }
}
