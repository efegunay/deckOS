import Foundation

// Claude Code permission prompts answered from the iPad (protocol.md 7.7, security.md 5.5).
// Claude Code's `PermissionRequest` hook runs `deckos-claude-permission`, which posts the hook
// input unchanged to DeckHost over a Unix socket and waits at most 65 s. DeckHost reads only the
// tool name, `permission_mode`, `cwd` and one field of `tool_input`, shows a card on eligible
// iPads and answers `allow`, `deny` or `none`. No error ever becomes `allow`.

/// Constants and fixed texts of the feature (security.md 5.5).
public enum ClaudePermission {
    /// Capability both sides always declare in `hello` (protocol.md 7.7).
    public static let capability = "claudePrompt.v1"

    /// Tools that may reach the iPad; everything else stays in the terminal (security.md 5.5).
    public static let tools: Set<String> = ["Bash", "Edit", "Write", "MultiEdit", "NotebookEdit", "WebFetch"]
    /// File tools can only be denied from the iPad; approving them stays on the Mac (5.5).
    public static let fileTools: Set<String> = ["Edit", "Write", "MultiEdit", "NotebookEdit"]
    /// The hook `matcher`, the same list as `tools` (security.md 5.5).
    public static let matcher = "Bash|Edit|Write|MultiEdit|NotebookEdit|WebFetch"
    /// Only these permission modes are forwarded; any other, missing or unknown mode gets `none`
    /// at once, so the iPad never overrides a "don't ask, deny" choice (security.md 5.5).
    public static let modes: Set<String> = ["default", "acceptEdits"]

    /// `summary` limits, applied to the raw text before marking (protocol.md 7.7).
    public static let maxSummaryCharacters = 300
    public static let maxSummaryLines = 6
    /// `folder` is at most this many characters, markers included (protocol.md 7.7).
    public static let maxFolderCharacters = 32

    /// Lifetime of a prompt; `expiresIn` is 1...60 (protocol.md 7.7, security.md 5.5).
    public static let lifetime: Double = 60
    /// Open prompts at once; more get `none` at once (security.md 5.5).
    public static let maxOpenPrompts = 4
    /// `prompt.answer` limits per connection (protocol.md 2): bigger or faster ones are dropped.
    public static let answerMaxBytes = 4 * 1024
    public static let answersPerSecond = 10
    /// Delay before "Allow" works each time the card shows another prompt (protocol.md 7.7).
    public static let allowDelay: Double = 0.5

    /// The local channel (security.md 5.5): a Unix socket, never a TCP port.
    public static let socketPathInHome = "Library/Application Support/deckOS/run/claude.sock"
    /// macOS `sun_path` is 104 bytes including the terminating NUL.
    public static let sunPathBytes = 104
    public static let requestPath = "/v1/permission"
    /// Hook input above this is not sent at all (terminal asks).
    public static let maxInputBytes = 1024 * 1024
    /// Claude Code's hook timeout and how long the script waits for DeckHost (security.md 5.5).
    public static let hookTimeoutSeconds = 70
    public static let scriptWaitSeconds = 65

    /// The only two things the script ever prints (security.md 5.5). Never `updatedInput` or
    /// `updatedPermissions`: the iPad allows this one call only.
    public static let allowOutput =
        #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
    public static let denyMessage = "Denied from iPad"
    public static let denyOutput =
        #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Denied from iPad"}}}"#

    /// True if a socket path fits `sun_path` with its NUL; otherwise the feature stays off.
    public static func fitsSunPath(_ path: String) -> Bool {
        !path.isEmpty && path.utf8.count < sunPathBytes
    }

    /// What the script prints for DeckHost's one-word answer: only `allow` and `deny` print.
    public static func hookOutput(forAnswer answer: String) -> String? {
        switch answer {
        case ClaudeHookAnswer.allow.rawValue: return allowOutput
        case ClaudeHookAnswer.deny.rawValue: return denyOutput
        default: return nil
        }
    }

    /// The `deckos-claude-permission` hook script (security.md 5.5). It never parses the JSON;
    /// DeckHost does. It checks that the run folder and the socket belong to this user and that
    /// the socket is a socket, sends the input (at most 1 MiB) with a 65 s limit, and prints the
    /// fixed JSON only for a one-word `allow` or `deny` answer. It always exits 0, so every other
    /// case leaves the normal terminal prompt. If Claude Code stops the hook (answered in the
    /// terminal, turn interrupted), curl is stopped too, so DeckHost sees the socket close.
    /// Raw string: no Swift escapes inside; the two outputs come from the constants above.
    public static let hookScript = #"""
    #!/bin/sh
    # deckOS: Claude Code PermissionRequest hook -> iPad (security.md 5.5).
    # Prints the fixed allow/deny JSON only when DeckHost answers allow/deny; otherwise nothing,
    # so Claude Code asks in the terminal as usual. Always exits 0.
    LC_ALL=C
    export LC_ALL
    dir="$HOME/Library/Application Support/deckOS/run"
    sock="$dir/claude.sock"
    # One byte over the limit tells "too big" from "exactly 1 MiB"; the rest is drained so
    # Claude Code never sees a broken pipe.
    body=$(head -c 1048577; printf x)
    cat >/dev/null
    body=${body%x}
    [ ${#body} -le 1048576 ] || exit 0
    # The run folder and the socket must be this user's, and the socket a real socket.
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ] || exit 0
    [ -S "$sock" ] && [ ! -L "$sock" ] && [ -O "$sock" ] || exit 0
    [ -x /usr/bin/curl ] || exit 0
    out=$(mktemp "${TMPDIR:-/tmp}/deckos-permission.XXXXXX") || exit 0
    pid=""
    trap 'rm -f "$out"' EXIT
    trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; exit 0' HUP INT TERM
    printf '%s' "$body" | /usr/bin/curl -s -f -m 65 --unix-socket "$sock" \
      -H 'Content-Type: application/json' -H 'Expect:' --data-binary @- \
      -o "$out" http://localhost/v1/permission 2>/dev/null &
    pid=$!
    wait "$pid" 2>/dev/null
    pid=""
    answer=$(head -c 16 "$out" 2>/dev/null)
    case "$answer" in
      allow) cat <<'DECKOS_ALLOW'
    \#(allowOutput)
    DECKOS_ALLOW
      ;;
      deny) cat <<'DECKOS_DENY'
    \#(denyOutput)
    DECKOS_DENY
      ;;
    esac
    exit 0

    """#

    // MARK: Marking (protocol.md 7.7)

    /// Replaces every Unicode Cc, Cf, Zl and Zp scalar with a visible marker (`⟨U+0009⟩`).
    /// Nothing is deleted. With `keepNewlines`, `\n` stays a line break (`summary` only).
    public static func mark(_ text: String, keepNewlines: Bool) -> String {
        var out = ""
        for s in text.unicodeScalars {
            if keepNewlines, s == "\n" {
                out.unicodeScalars.append(s)
            } else if needsMarker(s) {
                out += marker(s)
            } else {
                out.unicodeScalars.append(s)
            }
        }
        return out
    }

    static func needsMarker(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: return true
        default: return false
        }
    }

    static func marker(_ s: Unicode.Scalar) -> String {
        var hex = String(s.value, radix: 16, uppercase: true)
        while hex.count < 4 { hex = "0" + hex }
        return "⟨U+\(hex)⟩"
    }

    /// True if every scalar is printable ASCII (U+0020-U+007E) or `\n` (security.md 5.5).
    public static func isPlainASCII(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { ($0.value >= 0x20 && $0.value <= 0x7E) || $0 == "\n" }
    }

    /// Cuts raw text to 6 lines and 300 characters (Unicode scalars), before marking.
    /// `truncated` is true if anything was cut (protocol.md 7.7).
    public static func limit(_ raw: String) -> (text: String, truncated: Bool) {
        var out = String.UnicodeScalarView()
        var count = 0
        var lines = 1
        for s in raw.unicodeScalars {
            if count == maxSummaryCharacters { return (String(out), true) }
            if s == "\n" {
                if lines == maxSummaryLines { return (String(out), true) }
                lines += 1
            }
            out.append(s)
            count += 1
        }
        return (String(out), false)
    }

    // MARK: URL rule (security.md 5.5)

    /// The WebFetch URL may be approved only if all hold: the scheme is lowercase `http` or
    /// `https`; no `\`, `@`, space or control character (any scalar outside U+0021-U+007E
    /// fails); it parses with a host that has no `%`; and the URL rebuilt from the parse is
    /// byte for byte the raw string. Claude Code reads the URL with its own (WHATWG) parser, so anything two
    /// parsers could read differently is refused (`https://attacker.com\x@github.com/`).
    public static func isVerifiableURL(_ raw: String) -> Bool {
        guard raw.hasPrefix("http://") || raw.hasPrefix("https://") else { return false }
        guard raw.unicodeScalars.allSatisfy({
            $0.value >= 0x21 && $0.value <= 0x7E && $0 != "\\" && $0 != "@"
        }) else { return false }
        guard let parsed = URLComponents(string: raw),
              let scheme = parsed.scheme, scheme == "http" || scheme == "https",
              let host = parsed.percentEncodedHost, !host.isEmpty,
              // A WHATWG parser decodes `%` in the host (`github.com%2eevil.com` is a host
              // under evil.com there): refused, stricter than the list above.
              !host.contains("%"),
              let rebuilt = parsed.string else { return false }
        return Data(rebuilt.utf8) == Data(raw.utf8)
    }

    // MARK: Local socket (security.md 5.5)

    /// What is at the socket path when DeckHost starts.
    public enum SocketPathState: Equatable, Sendable {
        case missing
        /// Something that is not a socket (file, folder, link).
        case notSocket
        /// A socket; `ownedByMe` compares its owner with DeckHost's uid, `accepting` is whether a
        /// connection to it succeeded.
        case socket(ownedByMe: Bool, accepting: Bool)
    }

    public enum SocketSetup: Equatable, Sendable {
        case create
        /// A stale socket of this user that accepts no connection: remove it, then create.
        case removeStaleThenCreate
        /// Leave the path alone and keep the feature off; the menu says why.
        case refuse(String)
    }

    /// Stale socket rule (security.md 5.5, same as the Mixr socket, section 8): only this
    /// user's socket that accepts no connection is removed. A file that is not a socket, a live
    /// socket (another DeckHost) or another user's socket is never touched.
    public static func socketSetup(path: String, state: SocketPathState) -> SocketSetup {
        guard fitsSunPath(path) else { return .refuse("Socket path too long (104-byte limit).") }
        switch state {
        case .missing: return .create
        case .notSocket: return .refuse("Another file is at the socket path.")
        case .socket(ownedByMe: false, _): return .refuse("The socket belongs to another user.")
        case .socket(ownedByMe: true, accepting: true): return .refuse("Another DeckHost is running.")
        case .socket(ownedByMe: true, accepting: false): return .removeStaleThenCreate
        }
    }

    /// Checks a request from the hook script before its body is read; nil means accept.
    /// No Host or Origin check is needed: a Unix socket cannot be reached from a web page.
    public static func checkRequest(_ r: LocalHTTPRequest) -> Int? {
        guard r.path == requestPath else { return 404 }
        guard r.method == "POST" else { return 405 }
        return nil
    }

    /// The HTTP response carrying DeckHost's one-word answer.
    public static func response(_ answer: ClaudeHookAnswer) -> Data {
        let body = answer.rawValue
        return Data(("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: \(body.utf8.count)\r\n"
            + "Connection: close\r\n\r\n\(body)").utf8)
    }
}

/// DeckHost's answer to the hook script (security.md 5.5). Only `allow` lets the tool run, and
/// DeckHost gives it only for a valid `prompt.answer {allow: true}` from the showing connection.
public enum ClaudeHookAnswer: String, Sendable {
    case allow, deny
    /// `none` on the wire: write nothing, so Claude Code asks in the terminal.
    case noDecision = "none"
}

/// Why `canAllow` is false (protocol.md 7.7). When several apply, the first in this order is sent.
public enum PromptReason: String, Codable, Sendable, CaseIterable {
    case file, url, long, characters

    /// The one line the iPad card shows instead of "Allow" (protocol.md 7.7).
    public var message: String {
        switch self {
        case .file: return "File change: approve on Mac"
        case .url: return "Address could not be verified: approve on Mac"
        case .long: return "Long text: approve on Mac"
        case .characters: return "Special characters: approve on Mac"
        }
    }
}

public enum PromptClearReason: String, Codable, Sendable {
    case answered, expired, cancelled
}

// MARK: - Hook input (security.md 5.5)

/// A permission request reduced to what the iPad may see. Built only by `parse`, which reads the
/// tool name, `permission_mode`, `cwd` and one field of `tool_input` (`command`, `file_path`,
/// `notebook_path` or `url`). Bash's `description` and `permission_suggestions` are never read.
public struct ClaudePermissionRequest: Equatable, Sendable {
    public var tool: String
    /// Last component of `cwd`, marked, at most 32 characters.
    public var folder: String?
    /// Marked text: the command, the raw URL, or the file path for information.
    public var summary: String
    public var truncated: Bool
    public var canAllow: Bool
    public var reason: PromptReason?

    public init(tool: String, folder: String?, summary: String, truncated: Bool, canAllow: Bool,
                reason: PromptReason?) {
        self.tool = tool
        self.folder = folder
        self.summary = summary
        self.truncated = truncated
        self.canAllow = canAllow
        self.reason = reason
    }

    /// Nil means "answer `none` at once" (the terminal asks): not JSON, not a PermissionRequest,
    /// a tool outside the allow list, a mode other than `default`/`acceptEdits`, or a missing or
    /// non-text field. Malformed input never becomes a prompt, let alone an approval.
    /// - Parameter home: the user's home folder, for `~/…` paths of file tools.
    public static func parse(_ data: Data, home: String) -> ClaudePermissionRequest? {
        guard data.count <= ClaudePermission.maxInputBytes,
              let raw = try? JSONDecoder().decode(RawPermissionHook.self, from: data) else { return nil }
        // The event name is checked when present and required (stricter than the list in 5.5).
        guard raw.hook_event_name?.value == "PermissionRequest" else { return nil }
        guard let tool = raw.tool_name?.value, ClaudePermission.tools.contains(tool) else { return nil }
        guard let mode = raw.permission_mode?.value, ClaudePermission.modes.contains(mode) else { return nil }
        guard let input = raw.tool_input?.value else { return nil }
        let cwd = raw.cwd?.value
        let text: String?
        switch tool {
        case "Bash": text = input.command?.value
        case "WebFetch": text = input.url?.value
        case "NotebookEdit": text = input.notebook_path?.value.map { displayPath($0, cwd: cwd, home: home) }
        default: text = input.file_path?.value.map { displayPath($0, cwd: cwd, home: home) }
        }
        // An empty command, URL or path shows nothing to decide on: the terminal asks.
        guard let rawSummary = text, !rawSummary.isEmpty else { return nil }

        let (cut, truncated) = ClaudePermission.limit(rawSummary)
        var reason: PromptReason?
        if ClaudePermission.fileTools.contains(tool) {
            reason = .file
        } else if tool == "WebFetch", !ClaudePermission.isVerifiableURL(rawSummary) {
            reason = .url
        } else if truncated {
            reason = .long
        } else if !ClaudePermission.isPlainASCII(rawSummary) {
            reason = .characters
        }
        return ClaudePermissionRequest(tool: ClaudePermission.mark(tool, keepNewlines: false),
                                       folder: cwd.flatMap(folderName),
                                       summary: ClaudePermission.mark(cut, keepNewlines: true),
                                       truncated: truncated, canAllow: reason == nil, reason: reason)
    }

    /// Relative inside the project (`cwd`), `~/…` inside the home folder, else absolute
    /// (protocol.md 7.7). For information only: file tools are never approved from the iPad.
    static func displayPath(_ path: String, cwd: String?, home: String) -> String {
        func inside(_ base: String) -> String? {
            var b = base
            while b.count > 1, b.hasSuffix("/") { b.removeLast() }
            guard b.count > 1, path.hasPrefix(b + "/") else { return nil }
            let rest = String(path.dropFirst(b.count + 1))
            return rest.isEmpty ? nil : rest
        }
        if let cwd, let rel = inside(cwd) { return rel }
        if let rel = inside(home) { return "~/" + rel }
        return path
    }

    /// Last path component of `cwd`, marked, cut to whole characters and markers within 32.
    static func folderName(_ cwd: String) -> String? {
        guard let last = cwd.split(separator: "/").last.map(String.init), !last.isEmpty else { return nil }
        var out = ""
        var count = 0
        for s in last.unicodeScalars {
            let piece = ClaudePermission.needsMarker(s) ? ClaudePermission.marker(s) : String(s)
            let n = piece.unicodeScalars.count
            guard count + n <= ClaudePermission.maxFolderCharacters else { break }
            out += piece
            count += n
        }
        return out.isEmpty ? nil : out
    }
}

private struct RawPermissionHook: Decodable {
    var hook_event_name: Lossy<String>?
    var tool_name: Lossy<String>?
    var permission_mode: Lossy<String>?
    var cwd: Lossy<String>?
    var tool_input: Lossy<RawToolInput>?
}

/// Only these four fields of `tool_input` are ever decoded.
private struct RawToolInput: Decodable {
    var command: Lossy<String>?
    var file_path: Lossy<String>?
    var notebook_path: Lossy<String>?
    var url: Lossy<String>?
}

// MARK: - Open prompts on the host (security.md 5.5)

public struct ClaudeOpenPrompt: Equatable, Sendable {
    /// 128 random bits, 32 lowercase hex characters, one use.
    public var promptID: String
    public var request: ClaudePermissionRequest
    /// Host clock (`systemUptime`), never sent: remotes get the remaining `expiresIn`.
    public var expiresAt: Double

    /// The `prompt.show` body at `now`, or nil once it has expired.
    public func showBody(now: Double) -> PromptShowBody? {
        let left = expiresAt - now
        guard left > 0 else { return nil }
        let seconds = min(Int(ClaudePermission.lifetime), max(1, Int(left.rounded(.up))))
        return PromptShowBody(promptID: promptID, folder: request.folder, tool: request.tool,
                              summary: request.summary, truncated: request.truncated,
                              canAllow: request.canAllow, reason: request.reason, expiresIn: seconds)
    }
}

/// The host's open prompts: at most 4, each at most 60 s, answered at most once.
/// Which connection may answer is checked by `HostConnection` (only one it showed the prompt to).
public struct ClaudePromptRegistry: Equatable, Sendable {
    /// In the order they opened.
    public private(set) var open: [ClaudeOpenPrompt] = []

    public init() {}

    /// Nil if 4 prompts are already open (`none` at once). Expired ones do not count, but stay
    /// until `expire` hands them to DeckHost, which answers their hooks.
    public mutating func open(_ request: ClaudePermissionRequest, now: Double,
                              promptID: String = ClaudePromptRegistry.newPromptID()) -> ClaudeOpenPrompt? {
        guard active(now: now).count < ClaudePermission.maxOpenPrompts else { return nil }
        let p = ClaudeOpenPrompt(promptID: promptID, request: request, expiresAt: now + ClaudePermission.lifetime)
        open.append(p)
        return p
    }

    public func prompt(_ id: String) -> ClaudeOpenPrompt? { open.first { $0.promptID == id } }

    /// Open, not yet expired prompts at `now`.
    public func active(now: Double) -> [ClaudeOpenPrompt] { open.filter { $0.expiresAt > now } }

    /// The first valid answer wins and closes the prompt. Nil (ignored) for an unknown, expired
    /// or already answered ID, and for `allow: true` to a prompt with `canAllow: false`.
    public mutating func answer(_ id: String, allow: Bool, now: Double) -> ClaudeHookAnswer? {
        guard let i = open.firstIndex(where: { $0.promptID == id }), open[i].expiresAt > now else { return nil }
        if allow, !open[i].request.canAllow { return nil }
        open.remove(at: i)
        return allow ? .allow : .deny
    }

    /// Removes and returns prompts whose 60 s have passed.
    public mutating func expire(now: Double) -> [ClaudeOpenPrompt] {
        let gone = open.filter { $0.expiresAt <= now }
        open.removeAll { $0.expiresAt <= now }
        return gone
    }

    /// The hook closed its socket, or the feature was turned off.
    public mutating func cancel(_ id: String) -> ClaudeOpenPrompt? {
        guard let i = open.firstIndex(where: { $0.promptID == id }) else { return nil }
        return open.remove(at: i)
    }

    public mutating func cancelAll() -> [ClaudeOpenPrompt] {
        defer { open.removeAll() }
        return open
    }

    public static func newPromptID() -> String {
        DeckCrypto.randomBytes(16).map { String(format: "%02x", $0) }.joined()
    }

    /// 32 lowercase hex characters.
    public static func isValidPromptID(_ s: String) -> Bool {
        s.utf8.count == 32 && s.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }
    }
}

// MARK: - Wire bodies (protocol.md 7.7)

public struct PromptShowBody: Codable, Equatable, Sendable {
    public var promptID: String
    public var folder: String?
    public var tool: String
    public var summary: String
    public var truncated: Bool
    public var canAllow: Bool
    public var reason: PromptReason?
    public var expiresIn: Int

    public init(promptID: String, folder: String?, tool: String, summary: String, truncated: Bool,
                canAllow: Bool, reason: PromptReason?, expiresIn: Int) {
        self.promptID = promptID
        self.folder = folder
        self.tool = tool
        self.summary = summary
        self.truncated = truncated
        self.canAllow = canAllow
        self.reason = reason
        self.expiresIn = expiresIn
    }

    private enum CodingKeys: String, CodingKey {
        case promptID, folder, tool, summary, truncated, canAllow, reason, expiresIn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        promptID = try c.decode(String.self, forKey: .promptID)
        folder = try c.decodeIfPresent(String.self, forKey: .folder)
        tool = try c.decode(String.self, forKey: .tool)
        summary = try c.decode(String.self, forKey: .summary)
        truncated = try c.decode(Bool.self, forKey: .truncated)
        canAllow = try c.decode(Bool.self, forKey: .canAllow)
        reason = try c.decodeIfPresent(PromptReason.self, forKey: .reason)
        expiresIn = try c.decode(Int.self, forKey: .expiresIn)
    }

    /// `reason` is written as `null` when there is none, as in protocol.md 7.7.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(promptID, forKey: .promptID)
        try c.encodeIfPresent(folder, forKey: .folder)
        try c.encode(tool, forKey: .tool)
        try c.encode(summary, forKey: .summary)
        try c.encode(truncated, forKey: .truncated)
        try c.encode(canAllow, forKey: .canAllow)
        try c.encode(reason, forKey: .reason)
        try c.encode(expiresIn, forKey: .expiresIn)
    }
}

public struct PromptClearBody: Codable, Equatable, Sendable {
    public var promptID: String
    public var reason: PromptClearReason

    public init(promptID: String, reason: PromptClearReason) {
        self.promptID = promptID
        self.reason = reason
    }
}

/// `{ "promptID", "allow" }` (protocol.md 7.7). `allow` must be a JSON boolean (else
/// `bad_message`); a `promptID` that is not a string decodes as empty and is then ignored like
/// any other malformed ID, so nothing tells which IDs are open.
public struct PromptAnswerBody: Codable, Equatable, Sendable {
    public var promptID: String
    public var allow: Bool

    public init(promptID: String, allow: Bool) {
        self.promptID = promptID
        self.allow = allow
    }

    private enum CodingKeys: String, CodingKey { case promptID, allow }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        promptID = (try? c.decode(String.self, forKey: .promptID)) ?? ""
        allow = try c.decode(Bool.self, forKey: .allow)
    }
}

// MARK: - The iPad's card queue (protocol.md 7.7)

/// Prompts the iPad shows, in arrival order. The first one is on the card; new ones queue
/// behind it ("1/2"). Nothing here is ever written to disk.
public struct PromptQueue: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var body: PromptShowBody
        /// Local clock (`systemUptime`) when the card closes by itself.
        public var expiresAt: Double
        /// "Allow" is shown at all (host `canAllow`, rechecked here).
        public var allowShown: Bool
    }

    public private(set) var items: [Item] = []
    /// "Allow" works from this time on; set each time the card shows another prompt.
    public private(set) var allowEnabledAt: Double = 0

    public init() {}

    public var current: Item? { items.first }

    /// "1/2" while more than one prompt waits, else nil.
    public var position: String? { items.count > 1 ? "1/\(items.count)" : nil }

    /// Adds a prompt, or refreshes one the host sent again after a reconnect (same ID). A body
    /// that breaks the protocol's rules is ignored, so the terminal keeps the question.
    @discardableResult
    public mutating func show(_ body: PromptShowBody, now: Double) -> Bool {
        guard Self.isAcceptable(body) else { return false }
        let before = current
        let item = Item(body: body, expiresAt: now + Double(body.expiresIn), allowShown: Self.allowShown(body))
        if let i = items.firstIndex(where: { $0.body.promptID == body.promptID }) {
            items[i] = item
        } else {
            guard items.count < ClaudePermission.maxOpenPrompts else { return false }
            items.append(item)
        }
        currentChanged(from: before, now: now)
        return true
    }

    /// `prompt.clear`, or the user answered: the card closes. Unknown IDs are ignored.
    public mutating func remove(_ promptID: String, now: Double) {
        let before = current
        items.removeAll { $0.body.promptID == promptID }
        currentChanged(from: before, now: now)
    }

    /// Closes cards whose time ran out; no answer is sent for them.
    public mutating func tick(now: Double) {
        let before = current
        items.removeAll { $0.expiresAt <= now }
        currentChanged(from: before, now: now)
    }

    /// Disconnect or background: every card goes; the host shows open ones again on reconnect.
    public mutating func removeAll() {
        items.removeAll()
    }

    /// The card comes back on screen after it was covered (app inactive, protocol.md 7.7): Allow
    /// waits the 0.5 s again, so a tap meant for something else cannot land on it (security.md 5.5).
    public mutating func uncovered(now: Double) {
        if current != nil { allowEnabledAt = now + ClaudePermission.allowDelay }
    }

    /// True if "Allow" may be pressed now on the current card.
    public func allowEnabled(now: Double) -> Bool {
        guard let c = current, c.allowShown else { return false }
        return now >= allowEnabledAt && now < c.expiresAt
    }

    /// Whole seconds left on the current card.
    public func secondsLeft(now: Double) -> Int {
        guard let c = current else { return 0 }
        return max(0, Int((c.expiresAt - now).rounded(.up)))
    }

    private mutating func currentChanged(from before: Item?, now: Double) {
        if let c = current, c.body != before?.body { allowEnabledAt = now + ClaudePermission.allowDelay }
    }

    /// Defence in depth on the iPad: never offer "Allow" for a file tool, a cut text or text
    /// with anything but printable ASCII and line breaks, whatever the host said.
    static func allowShown(_ b: PromptShowBody) -> Bool {
        b.canAllow && b.reason == nil && !b.truncated && !ClaudePermission.fileTools.contains(b.tool)
            && ClaudePermission.isPlainASCII(b.summary)
    }

    static func isAcceptable(_ b: PromptShowBody) -> Bool {
        ClaudePromptRegistry.isValidPromptID(b.promptID)
            && ClaudePermission.tools.contains(b.tool)
            && (1...Int(ClaudePermission.lifetime)).contains(b.expiresIn)
            // 300 characters, each at most a 10-character marker, plus line breaks.
            && b.summary.unicodeScalars.count <= ClaudePermission.maxSummaryCharacters * 10
            && (b.folder?.unicodeScalars.count ?? 0) <= ClaudePermission.maxFolderCharacters
    }
}
