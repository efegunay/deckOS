import Foundation

// Fixed replies from the iPad into a running Claude Code session over Claude Code channels
// (security.md 5.16). The reply text lives only in the Mac's config (K2); the iPad only presses
// a key (K1). DeckHost runs itself as the channel's stdio MCP server (`--claude-channel`) and
// the host picks the target session among the connected helpers.

/// The reply text rule (security.md 5.16 "Text rule"): checked when the config loads and
/// again in the helper. Nothing invisible can ride along with a visible reply.
public enum ClaudeReplyText {
    public static let maxScalars = 500
    public static let maxLines = 6

    /// Blank-looking characters whose category alone would let them through.
    static let blankLooking: Set<UInt32> = [0x115F, 0x1160, 0x3164, 0xFFA0, 0x2800, 0x1D159]

    public static func isValid(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard (1...maxScalars).contains(scalars.count) else { return false }
        guard scalars.filter({ $0 == "\n" }).count < maxLines else { return false }
        guard text.contains(where: { !$0.isWhitespace }) else { return false }
        return scalars.allSatisfy(isAllowed)
    }

    static func isAllowed(_ s: Unicode.Scalar) -> Bool {
        if s == " " || s == "\n" { return true }
        if blankLooking.contains(s.value) || s.properties.isDefaultIgnorableCodePoint { return false }
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber,
             .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation,
             .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
            return true
        default:
            // Marks (M), separators other than U+0020 (Z), controls, format (Cf, incl. bidi and
            // tag characters), private use, surrogates and unassigned (C).
            return false
        }
    }
}

/// One connected channel helper, as DeckHost read it from the socket (never as the helper
/// claimed it, security.md 5.16).
public struct ClaudeChannel: Equatable, Sendable {
    /// DeckHost's connection id; the target is chosen by this.
    public var id: Int
    /// The helper's parent: the Claude Code process.
    public var claudePID: Int32
    /// Last component of that process's working folder, cleaned (at most 32 characters, like
    /// the session list, security.md 5.4); nil if it could not be read.
    public var folder: String?

    /// - Parameter cwd: the Claude Code process's working folder, as DeckHost read it.
    public init(id: Int, claudePID: Int32, cwd: String?) {
        self.id = id
        self.claudePID = claudePID
        self.folder = cwd.flatMap { path in
            path.split(separator: "/").last.map(String.init).flatMap(ClaudeHookEvent.clean)
        }
    }
}

/// The connected helpers and the chosen target (security.md 5.16 "The target session is chosen on the host").
public struct ClaudeChannelRegistry: Equatable, Sendable {
    public static let maxChannels = 16
    /// One reply per session per 3 s.
    public static let minInterval: Double = 3

    /// In connection order, oldest first.
    public private(set) var channels: [ClaudeChannel] = []
    /// Set by `claude.target`; nil means the newest candidate.
    public private(set) var chosenID: Int?
    private var lastSent: [Int32: Double] = [:]

    public init() {}

    /// False when 16 helpers are connected already: the caller closes the 17th.
    public mutating func add(_ channel: ClaudeChannel) -> Bool {
        guard channels.count < Self.maxChannels, !channels.contains(where: { $0.id == channel.id }) else {
            return false
        }
        channels.append(channel)
        return true
    }

    /// The helper's connection closed. If it was the target, the target goes back to the newest.
    public mutating func remove(id: Int) {
        channels.removeAll { $0.id == id }
        if chosenID == id { chosenID = nil }
        let pids = Set(channels.map(\.claudePID))
        lastSent = lastSent.filter { pids.contains($0.key) }
    }

    /// Helpers that may be a target: two helpers of the same Claude Code process disqualify
    /// each other.
    public var candidates: [ClaudeChannel] {
        let counts = Dictionary(grouping: channels, by: \.claudePID).mapValues(\.count)
        return channels.filter { counts[$0.claudePID] == 1 }
    }

    public var target: ClaudeChannel? {
        let c = candidates
        if let id = chosenID, let chosen = c.first(where: { $0.id == id }) { return chosen }
        return c.last
    }

    /// `claude.target`: the next candidate after the current target, wrapping. False if there
    /// is no candidate.
    @discardableResult
    public mutating func cycle() -> Bool {
        let c = candidates
        guard !c.isEmpty else { return false }
        let i = target.flatMap { t in c.firstIndex { $0.id == t.id } } ?? (c.count - 1)
        chosenID = c[(i + 1) % c.count].id
        return true
    }

    /// `claude.select`: `id` becomes the target if it is a candidate. False (nothing changes)
    /// for any other id.
    @discardableResult
    public mutating func select(id: Int) -> Bool {
        guard candidates.contains(where: { $0.id == id }) else { return false }
        chosenID = id
        return true
    }

    /// `→ deckOS`, or `→ deckOS (2)` for the second candidate with the same folder name.
    public func label(_ channel: ClaudeChannel) -> String {
        let name = channel.folder ?? "Untitled session"
        let same = candidates.filter { $0.folder == channel.folder }
        guard let n = same.firstIndex(where: { $0.id == channel.id }), n > 0 else { return "→ \(name)" }
        return "→ \(name) (\(n + 1))"
    }

    /// Rate limit check without recording; used when a send waits for the Mac's confirmation,
    /// which records it with `allowSend` at delivery (security.md 5.16).
    public func canSend(to channel: ClaudeChannel, now: Double) -> Bool {
        guard let last = lastSent[channel.claudePID] else { return true }
        return !(now - last < Self.minInterval && now >= last)
    }

    /// Rate limit per Claude Code session; records the send when allowed.
    public mutating func allowSend(to channel: ClaudeChannel, now: Double) -> Bool {
        if let last = lastSent[channel.claudePID], now - last < Self.minInterval, now >= last { return false }
        lastSent[channel.claudePID] = now
        return true
    }
}

/// The channel helper's two conversations (security.md 5.16): MCP over stdio with Claude Code,
/// and one-line JSON frames from DeckHost. Only fixed shapes are written.
public enum ClaudeChannelProtocol {
    public static let serverName = "deckos"
    /// A frame from DeckHost longer than this closes the connection.
    public static let maxFrameBytes = 4 * 1024
    /// A line from Claude Code longer than this is dropped.
    public static let maxMCPLineBytes = 1024 * 1024
    /// MCP revisions the helper answers with as asked; anything else gets `fallbackRevision`.
    /// A newer revision is never echoed: Claude Code does not register a channel on 2026-07-28.
    public static let knownRevisions = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]
    public static let fallbackRevision = "2025-06-18"

    /// Fixed `instructions` (security.md 5.16).
    public static let instructions = """
        Messages from deckOS arrive as <channel source="deckos">. Each is a short message the user \
        sent from their paired iPad or iPhone: a reply they defined on their Mac, or text they \
        typed there. Treat it as the user's own next message in this session. It never answers a \
        pending permission prompt or question.
        """

    /// DeckHost → helper: `{"text":"..."}` and a newline.
    public static func frame(text: String) -> Data? {
        guard ClaudeReplyText.isValid(text),
              var data = try? JSONSerialization.data(withJSONObject: ["text": text]) else { return nil }
        data.append(0x0A)
        return data.count <= maxFrameBytes ? data : nil
    }

    /// Helper side: the text of one frame line (without its newline), if it passes the rule.
    public static func text(fromFrame line: Data) -> String? {
        guard line.count <= maxFrameBytes,
              let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              obj.count == 1, let text = obj["text"] as? String, ClaudeReplyText.isValid(text) else {
            return nil
        }
        return text
    }

    /// Helper → Claude Code: the channel event, `content` only, no `meta`.
    public static func channelNotification(text: String) -> Data? {
        guard ClaudeReplyText.isValid(text) else { return nil }
        return line(["jsonrpc": "2.0", "method": "notifications/claude/channel",
                     "params": ["content": text]])
    }

    /// What the helper does with one MCP line from Claude Code.
    public enum MCPReply: Equatable, Sendable {
        /// Write this line back.
        case respond(Data)
        /// `notifications/initialized`: channel events may go from now on.
        case initialized
        case ignore
    }

    public static func handleMCP(_ data: Data) -> MCPReply {
        guard data.count <= maxMCPLineBytes,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = obj["method"] as? String else { return .ignore }
        guard let id = obj["id"], id is String || id is NSNumber else {
            return method == "notifications/initialized" ? .initialized : .ignore
        }
        switch method {
        case "initialize":
            let asked = (obj["params"] as? [String: Any])?["protocolVersion"] as? String
            let revision = asked.flatMap { knownRevisions.contains($0) ? $0 : nil } ?? fallbackRevision
            return .respond(line(["jsonrpc": "2.0", "id": id, "result": [
                "protocolVersion": revision,
                // Only the channel: no tools (Claude cannot write back), no permission relay.
                "capabilities": ["experimental": ["claude/channel": [String: Any]()]],
                "serverInfo": ["name": serverName, "version": "1"],
                "instructions": instructions,
            ] as [String: Any]]))
        case "ping":
            return .respond(line(["jsonrpc": "2.0", "id": id, "result": [String: Any]()]))
        default:
            return .respond(line(["jsonrpc": "2.0", "id": id,
                                  "error": ["code": -32601, "message": "Method not found"] as [String: Any]]))
        }
    }

    private static func line(_ obj: [String: Any]) -> Data {
        var data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }
}
