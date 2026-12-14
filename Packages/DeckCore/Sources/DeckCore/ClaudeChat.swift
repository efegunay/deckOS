import Foundation

// The chat view of a Claude Code session on the remote (security.md 5.16 "Chat view",
// protocol.md 7.9): prompts (typed in the terminal or sent from a device) and Claude's
// end-of-turn answers, from the `UserPromptSubmit` and `Stop` hooks. The hook input reaches
// DeckHost only over the user-only Unix socket `run/claude.sock` (never 127.0.0.1:4318, which
// another user could hold while DeckHost is closed). DeckHost ties it to a channel helper's
// Claude Code process by walking the sender's parent processes, keeps the last entries in memory
// only, and sends them only to devices that may type to Claude, never over VPN.

public enum ClaudeChat {
    /// Declared by both sides in `hello` (protocol.md 7.9).
    public static let capability = "claudeChat.v1"
    /// Path on `run/claude.sock`.
    public static let requestPath = "/v1/chat"
    /// Entries kept per session (oldest dropped).
    public static let maxEntries = 20
    /// Unicode scalars per entry; longer text is cut and ends with "…".
    public static let maxScalars = 2000
    /// Line breaks per entry; more are cut.
    public static let maxLines = 60
    /// A hook prompt equal to text a device sent this recently (alone or in the channel's
    /// `<channel …>…</channel>` wrapper) is that device's message, not a new one.
    public static let deviceEchoSeconds: Double = 120
    /// Parent processes walked from the hook's sender to the Claude Code process.
    public static let maxAncestors = 8

    /// Checks a request on the socket before its body is parsed; nil means accept.
    public static func checkRequest(_ r: LocalHTTPRequest) -> Int? {
        guard r.path == requestPath else { return 404 }
        guard r.method == "POST" else { return 405 }
        return nil
    }

    /// Untrusted text for display: controls other than line breaks, format characters (bidi,
    /// zero width, tags), default ignorables and private use are dropped; tabs become a space;
    /// at most `maxLines` lines and `maxScalars` scalars ("…" when cut); blank edges trimmed.
    /// Nil when nothing visible is left.
    public static func clean(_ text: String) -> String? {
        var out = String.UnicodeScalarView()
        var cut = false
        var lines = 1
        var count = 0  // out.count walks the whole view
        for s in text.unicodeScalars {
            if count >= maxScalars { cut = true; break }
            if s == "\n" {
                lines += 1
                if lines > maxLines { cut = true; break }
                out.append(s)
                count += 1
                continue
            }
            if s == "\t" { out.append(" "); count += 1; continue }
            if s.properties.isDefaultIgnorableCodePoint { continue }
            switch s.properties.generalCategory {
            case .control, .format, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator:
                continue
            default:
                out.append(s)
                count += 1
            }
        }
        var result = String(out).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { return nil }
        if cut { result += "…" }
        return result
    }
}

/// One hook event for the chat, parsed from the hook input on the socket. Anything else in the
/// input (transcript path, cwd, tool data) is ignored.
public struct ClaudeChatHookEvent: Equatable, Sendable {
    /// `start` (`SessionStart`) carries no text: it only ties the session id to its process, so
    /// a session row can offer "Write" before its first prompt (protocol.md 7.8).
    public enum Kind: String, Equatable, Sendable { case prompt, reply, start }
    public var sessionID: String
    public var kind: Kind
    public var text: String

    public init(sessionID: String, kind: Kind, text: String) {
        self.sessionID = sessionID
        self.kind = kind
        self.text = text
    }

    /// `UserPromptSubmit` with `prompt`, `Stop` with `last_assistant_message`, or `SessionStart`
    /// (no text); nil for any other event, a bad session id or no visible text.
    public static func parse(_ body: Data) -> ClaudeChatHookEvent? {
        guard body.count <= LocalHTTP.maxBodyBytes,
              let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let sid = obj["session_id"] as? String, ClaudeHookEvent.isValidSessionID(sid),
              let event = obj["hook_event_name"] as? String else { return nil }
        let kind: Kind
        let raw: Any?
        switch event {
        case "UserPromptSubmit": kind = .prompt; raw = obj["prompt"]
        case "Stop": kind = .reply; raw = obj["last_assistant_message"]
        case "SessionStart": return ClaudeChatHookEvent(sessionID: sid, kind: .start, text: "")
        default: return nil
        }
        guard let text = (raw as? String).flatMap(ClaudeChat.clean) else { return nil }
        return ClaudeChatHookEvent(sessionID: sid, kind: kind, text: text)
    }
}

/// One line of the chat (protocol.md 7.9).
public struct ClaudeChatEntry: Codable, Equatable, Sendable {
    /// `prompt` or `reply`; a remote shows an unknown kind as a reply.
    public var kind: String
    public var text: String
    /// Where a prompt came from: `Mac` (typed in the terminal), `iPad`, `iPhone`. Absent on replies.
    public var source: String?

    public init(kind: String, text: String, source: String? = nil) {
        self.kind = kind
        self.text = text
        self.source = source
    }
}

/// Host → remote `claude.chat` (protocol.md 7.9): the whole chat of the current target.
public struct ClaudeChatBody: Codable, Equatable, Sendable {
    /// The target's label (`→ deckOS`), empty without a target or permission.
    public var target: String
    /// A prompt was seen and no `Stop` since.
    public var running: Bool
    /// Oldest first, at most `ClaudeChat.maxEntries`.
    public var entries: [ClaudeChatEntry]

    public init(target: String = "", running: Bool = false, entries: [ClaudeChatEntry] = []) {
        self.target = target
        self.running = running
        self.entries = entries
    }

    public static let empty = ClaudeChatBody()
}

/// The chats of the Claude Code processes that have a channel helper, by process id. Memory
/// only; a session's chat goes when its helper goes.
public struct ClaudeChatLog: Equatable, Sendable {
    private struct Chat: Equatable, Sendable {
        var entries: [ClaudeChatEntry] = []
        var running = false
        /// The Claude Code session id of the last hook event; a new one (`/clear`, `/resume`)
        /// starts an empty chat.
        var sessionID: String?
        /// Text a device sent, with the time, until the hook's prompt for it arrives.
        var pendingDevice: [(text: String, time: Double)] = []
        /// Device entries added since the last hook event; they belong to the next session.
        var deviceSinceHook: [ClaudeChatEntry] = []

        static func == (a: Chat, b: Chat) -> Bool {
            a.entries == b.entries && a.running == b.running && a.sessionID == b.sessionID
                && a.pendingDevice.map(\.text) == b.pendingDevice.map(\.text)
                && a.pendingDevice.map(\.time) == b.pendingDevice.map(\.time)
                && a.deviceSinceHook == b.deviceSinceHook
        }

        mutating func append(_ entry: ClaudeChatEntry) {
            entries.append(entry)
            if entries.count > ClaudeChat.maxEntries {
                entries.removeFirst(entries.count - ClaudeChat.maxEntries)
            }
        }
    }

    private var chats: [Int32: Chat] = [:]

    public init() {}

    /// A device sent `text` to this session (typed or a fixed reply): shown at once with its
    /// source; the hook's own prompt for it is then not shown twice.
    public mutating func addDevicePrompt(claudePID: Int32, text: String, source: String, now: Double) {
        guard let clean = ClaudeChat.clean(text) else { return }
        var chat = chats[claudePID] ?? Chat()
        chat.pendingDevice = chat.pendingDevice.filter { now - $0.time < ClaudeChat.deviceEchoSeconds }
        chat.pendingDevice.append((clean, now))
        let entry = ClaudeChatEntry(kind: "prompt", text: clean, source: source)
        chat.append(entry)
        chat.deviceSinceHook = Array((chat.deviceSinceHook + [entry]).suffix(ClaudeChat.maxEntries))
        chats[claudePID] = chat
    }

    /// A hook event of this session. Returns false if nothing changed.
    @discardableResult
    public mutating func apply(_ event: ClaudeChatHookEvent, claudePID: Int32, now: Double) -> Bool {
        var chat = chats[claudePID] ?? Chat()
        let before = chat
        if let old = chat.sessionID, old != event.sessionID {
            // A device message sent since the last hook event belongs to the new session.
            chat.entries = Array(chat.deviceSinceHook.suffix(ClaudeChat.maxEntries))
            chat.running = false
        }
        chat.sessionID = event.sessionID
        chat.deviceSinceHook = []
        switch event.kind {
        case .prompt:
            chat.running = true
            chat.pendingDevice = chat.pendingDevice.filter { now - $0.time < ClaudeChat.deviceEchoSeconds }
            let inner = Self.unwrapChannel(event.text)
            if let i = chat.pendingDevice.firstIndex(where: { $0.text == event.text || $0.text == inner }) {
                chat.pendingDevice.remove(at: i)
            } else {
                chat.append(ClaudeChatEntry(kind: "prompt", text: event.text, source: "Mac"))
            }
        case .reply:
            chat.running = false
            chat.append(ClaudeChatEntry(kind: "reply", text: event.text))
        case .start:
            // Ties the session to its Claude process only. A new session id already cleared
            // `running` above; a same-id start (`compact`, `resume`) may come mid-turn.
            break
        }
        chats[claudePID] = chat
        return chat != before
    }

    /// The text inside one `<channel …>…</channel>` wrapper, trimmed; nil if it is not one.
    static func unwrapChannel(_ text: String) -> String? {
        guard text.hasPrefix("<channel"), text.hasSuffix("</channel>"),
              let open = text.firstIndex(of: ">") else { return nil }
        let start = text.index(after: open)
        let end = text.index(text.endIndex, offsetBy: -"</channel>".count)
        guard start <= end else { return nil }
        return text[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The Claude Code session id last seen for this process, if any.
    public func sessionID(claudePID: Int32) -> String? {
        chats[claudePID]?.sessionID
    }

    public mutating func remove(claudePID: Int32) {
        chats[claudePID] = nil
    }

    public func body(claudePID: Int32, target: String) -> ClaudeChatBody {
        let chat = chats[claudePID] ?? Chat()
        return ClaudeChatBody(target: target, running: chat.running, entries: chat.entries)
    }

    /// Which helper's Claude Code process sent a hook: the first of `ancestors` (the sender's
    /// parent chain, nearest first, at most `ClaudeChat.maxAncestors`) that is a helper's parent.
    public static func owner(ancestors: [Int32], channels: [ClaudeChannel]) -> Int32? {
        let pids = Set(channels.map(\.claudePID))
        return ancestors.prefix(ClaudeChat.maxAncestors).first { pids.contains($0) }
    }
}
