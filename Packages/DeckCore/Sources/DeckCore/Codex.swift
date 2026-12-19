import Foundation

// Codex usage limit tiles (protocol.md 7.6, security.md 5.15). DeckHost starts the user's own
// Codex CLI as `codex app-server` (OpenAI's documented JSON-RPC interface over stdio) and asks it
// only `account/rateLimits/read`; it also listens for `account/rateLimits/updated`. Codex keeps
// its own sign-in: DeckHost never reads `~/.codex/auth.json` or calls ChatGPT itself. Everything
// the app-server prints is untrusted input and is parsed here.

/// One usage limit window: Codex's `primary` or `secondary` in `account/rateLimits/read`, or an
/// Antigravity 5-hour or weekly bucket (`AntigravityRateWindow`).
public struct CodexRateWindow: Equatable, Sendable {
    /// 0...100.
    public var usedPercent: Double
    /// Unix seconds; nil when the CLI did not say (the tile then shows no reset time or pace).
    public var resetsAt: Double?
    /// Window length in minutes (`windowDurationMins`); nil when Codex did not say.
    public var windowMinutes: Int?

    public init(usedPercent: Double, resetsAt: Double? = nil, windowMinutes: Int? = nil) {
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.windowMinutes = windowMinutes
    }

    /// Window length in seconds for the pace forecast; the usual 5 hours or 7 days if unknown.
    func length(long: Bool) -> Double {
        if let m = windowMinutes { return Double(m) * 60 }
        return long ? DashboardState.sevenDayWindow : DashboardState.fiveHourWindow
    }
}

/// Codex limits as the tiles read them: the shorter window (under a day, normally 5 hours) and
/// the longer one (a day or more, normally weekly).
public struct CodexLimits: Equatable, Sendable {
    public var short: CodexRateWindow?
    public var long: CodexRateWindow?

    public init(short: CodexRateWindow? = nil, long: CodexRateWindow? = nil) {
        self.short = short
        self.long = long
    }

    /// Sorts `primary` and `secondary` by length. A window without a length counts as short when
    /// it is `primary` and as long when it is `secondary` (Codex's usual order).
    init(primary: CodexRateWindow?, secondary: CodexRateWindow?) {
        for (w, fallbackLong) in [(primary, false), (secondary, true)] {
            guard let w else { continue }
            let isLong = w.windowMinutes.map { $0 >= 24 * 60 } ?? fallbackLong
            if isLong { if long == nil { long = w } } else if short == nil { short = w }
        }
    }
}

/// What the Codex tiles show.
public enum CodexStatus: Equatable, Sendable {
    /// The app-server answered with limits.
    case limits(CodexLimits)
    /// No Codex CLI at the known paths, or it would not start.
    case notInstalled
    /// The app-server answered the read with an error: usually not signed in with ChatGPT
    /// (API key sign-in has no ChatGPT limits).
    case unavailable
    /// The app-server quit or never answered `initialize` (e.g. a Codex CLI too old for it).
    case failed
}

/// The app-server conversation (security.md 5.15). DeckHost writes only these fixed lines; no
/// value from the network or a file goes into them (K3).
public enum CodexAppServer {
    /// Arguments after the executable. Nothing else is ever passed.
    public static let arguments = ["app-server"]

    /// Where DeckHost looks for the Codex CLI, in order. Only paths; no shell, no PATH search
    /// (a GUI app's PATH is not the user's). `~` is the user's home folder.
    public static let executableCandidates = [
        "/opt/homebrew/bin/codex",
        "/usr/local/bin/codex",
        "~/.local/bin/codex",
        "~/.npm-global/bin/codex",
        "~/.bun/bin/codex",
        "~/.volta/bin/codex",
        "~/.local/share/mise/shims/codex",
        "~/.asdf/shims/codex",
        "~/Library/pnpm/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
    ]

    /// PATH for the child: the npm launcher is a `#!/usr/bin/env node` script.
    public static let childPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

    /// Request ids: 1 is `initialize`; reads use 2 and up.
    public static let initializeID = 1

    /// Version DeckHost reports in `clientInfo`.
    public static let clientVersion = "1"

    public static var initializeLine: Data {
        line(#"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"deckos","title":"deckOS","version":"\#(clientVersion)"}}}"#)
    }

    public static var initializedLine: Data { line(#"{"method":"initialized"}"#) }

    /// `account/rateLimits/read` with request id `id` (2 and up).
    public static func readLine(id: Int) -> Data {
        line(#"{"method":"account/rateLimits/read","id":\#(max(id, 2))}"#)
    }

    private static func line(_ s: String) -> Data { Data((s + "\n").utf8) }

    /// A line longer than this is dropped unread.
    public static let maxLineBytes = 256 * 1024

    /// What one line from the app-server means to DeckHost.
    public enum Message: Equatable, Sendable {
        /// `initialize` succeeded.
        case initialized
        /// Limits from a read answer or an `account/rateLimits/updated` notification.
        case limits(CodexLimits)
        /// The read with this id failed (`error`, or a result without `rateLimits`).
        case readFailed(id: Int)
        /// `initialize` failed.
        case initializeFailed
        /// Anything else: other notifications, requests from the server, unknown ids.
        case ignored
    }

    /// Parses one line (without its newline). Untrusted: wrong types are dropped, numbers are
    /// checked and clamped, over-size input is ignored (security.md 5.15).
    public static func parse(_ data: Data) -> Message {
        guard data.count <= maxLineBytes, let raw = try? JSONDecoder().decode(RawMessage.self, from: data) else {
            return .ignored
        }
        let method = raw.method?.value
        let id = raw.id?.value
        if let method {
            // A request from the server (it has an id) is not answered: DeckHost starts no
            // thread, so nothing should ask; if something does, it times out on Codex's side.
            guard id == nil, method == "account/rateLimits/updated" else { return .ignored }
            return raw.params?.value?.rateLimits?.value.flatMap(limits).map(Message.limits) ?? .ignored
        }
        guard let id else { return .ignored }
        if id == initializeID {
            return raw.error != nil || raw.result == nil ? .initializeFailed : .initialized
        }
        guard id >= 2 else { return .ignored }
        guard raw.error == nil, let snapshot = raw.result?.value?.rateLimits?.value,
              let parsed = limits(snapshot) else {
            return .readFailed(id: id)
        }
        return .limits(parsed)
    }

    private static func limits(_ s: RawSnapshot) -> CodexLimits? {
        let primary = window(s.primary?.value)
        let secondary = window(s.secondary?.value)
        let l = CodexLimits(primary: primary, secondary: secondary)
        return l.short == nil && l.long == nil ? nil : l
    }

    /// At most 31 days: longer windows are treated as garbage.
    static let maxWindowMinutes = 31 * 24 * 60

    private static func window(_ w: RawWindow?) -> CodexRateWindow? {
        guard let used = w?.usedPercent?.value, used.isFinite else { return nil }
        // `resetsAt` is optional in the API: a missing or bad value keeps the window, without it.
        var reset: Double?
        if let r = w?.resetsAt?.value, r.isFinite, r > 0, r < 1e11 { reset = r.rounded() }
        var minutes: Int?
        if let m = w?.windowDurationMins?.value, m.isFinite, m >= 1, m <= Double(maxWindowMinutes) {
            minutes = Int(m)
        }
        return CodexRateWindow(usedPercent: min(max(used, 0), 100), resetsAt: reset,
                               windowMinutes: minutes)
    }

    // Only the fields DeckHost reads; everything else (plan, credits, ...) is never decoded.
    private struct RawMessage: Decodable {
        var id: Lossy<Int>?
        var method: Lossy<String>?
        var params: Lossy<RawHolder>?
        var result: Lossy<RawHolder>?
        var error: Lossy<RawError>?
    }
    private struct RawError: Decodable {}
    private struct RawHolder: Decodable { var rateLimits: Lossy<RawSnapshot>? }
    private struct RawSnapshot: Decodable { var primary: Lossy<RawWindow>?; var secondary: Lossy<RawWindow>? }
    private struct RawWindow: Decodable {
        var usedPercent: Lossy<Double>?
        var windowDurationMins: Lossy<Double>?
        var resetsAt: Lossy<Double>?
    }
}

/// Splits the app-server's stdout into lines, dropping any line longer than
/// `CodexAppServer.maxLineBytes` (security.md 5.15).
public struct CodexLineBuffer: Sendable {
    private var pending = Data()
    /// Inside an over-long line: drop bytes until its newline.
    private var skipping = false

    public init() {}

    public mutating func append(_ chunk: Data) -> [Data] {
        var lines: [Data] = []
        var rest = chunk[...]
        while let nl = rest.firstIndex(of: 0x0A) {
            let part = rest[rest.startIndex..<nl]
            if skipping {
                skipping = false
            } else if pending.count + part.count <= CodexAppServer.maxLineBytes {
                pending.append(contentsOf: part)
                lines.append(pending)
            }
            pending = Data()
            rest = rest[rest.index(after: nl)...]
        }
        if !skipping {
            if pending.count + rest.count > CodexAppServer.maxLineBytes {
                pending = Data()
                skipping = true
            } else {
                pending.append(contentsOf: rest)
            }
        }
        return lines
    }
}
