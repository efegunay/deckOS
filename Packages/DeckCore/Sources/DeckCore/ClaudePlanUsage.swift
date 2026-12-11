import Foundation

// Claude plan limits without a Claude Code session on the Mac (security.md 5.17, protocol.md 7.6).
// DeckHost runs the user's own Claude Code as `claude -p /usage` (a local command: no model
// request, no tokens) and reads the documented `usage_report` (Agent SDK `SDKUsageReport`) from
// its stream-json output. The limits are account-wide, so cloud sessions and claude.ai chats show
// up in them too; `ClaudeOffMacEstimator` turns the part this Mac's sessions did not spend into an
// estimate of tokens and dollars. Everything the command prints is untrusted and parsed here.

/// The account's 5-hour and weekly limit from one `/usage` report.
public struct ClaudePlanLimits: Equatable, Sendable {
    /// When DeckHost read it (Unix seconds).
    public var updatedAt: Double
    public var fiveHour: ClaudeRateWindow?
    public var sevenDay: ClaudeRateWindow?

    public init(updatedAt: Double, fiveHour: ClaudeRateWindow? = nil, sevenDay: ClaudeRateWindow? = nil) {
        self.updatedAt = updatedAt
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
    }
}

/// The `/usage` command (security.md 5.17). DeckHost passes only these fixed arguments; no value
/// from the network or a file goes into them (K3).
public enum ClaudeUsageCommand {
    /// `--no-session-persistence`: the run leaves no transcript. `--strict-mcp-config` (with no
    /// `--mcp-config`): no MCP server starts, the `deckos` channel helper included (5.16).
    /// `disableAllHooks`: the run does not show up in the session list or reach the permission
    /// hook (security.md 5.4, 5.5).
    public static let arguments = ["-p", "/usage", "--output-format", "stream-json", "--verbose",
                                   "--no-session-persistence", "--strict-mcp-config",
                                   "--settings", #"{"disableAllHooks":true}"#]

    /// Where DeckHost looks for Claude Code, in order. Only paths; no shell, no PATH search
    /// (a GUI app's PATH is not the user's). `~` is the user's home folder.
    public static let executableCandidates = [
        "~/.local/bin/claude",
        "~/.claude/local/claude",
        "/opt/homebrew/bin/claude",
        "/usr/local/bin/claude",
        "~/.npm-global/bin/claude",
        "~/.bun/bin/claude",
    ]

    /// PATH for the child: the npm launcher is a `#!/usr/bin/env node` script.
    public static let childPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

    /// Output past this is not read; the run is stopped.
    public static let maxOutputBytes = 1024 * 1024
    /// A run that takes longer is stopped.
    public static let timeout: Double = 60
    /// Normal wait between runs; the usage endpoint has its own rate limit (Claude Code costs docs).
    public static let interval: Double = 600
    /// Wait after a run without a report doubles up to this.
    public static let maxInterval: Double = 3_600

    /// The limits in the first assistant message that carries a `usage_report`, or nil (no
    /// report: rate limited, not signed in with claude.ai, too old a Claude Code, garbage).
    /// `kind` `session` is the 5-hour window, `weekly_all` the weekly one; scoped rows (one model)
    /// are left out.
    public static func parse(_ output: Data, now: Double) -> ClaudePlanLimits? {
        guard output.count <= maxOutputBytes else { return nil }
        for line in output.split(separator: 0x0A) {
            guard let raw = try? JSONDecoder().decode(RawLine.self, from: Data(line)),
                  raw.type?.value == "assistant",
                  let rows = raw.usage_report?.value?.rate_limits?.value?.limits?.value else { continue }
            var limits = ClaudePlanLimits(updatedAt: now)
            for row in rows.prefix(maxRows) {
                guard let row = row.value, let w = window(row) else { continue }
                switch row.kind?.value {
                case "session": if limits.fiveHour == nil { limits.fiveHour = w }
                case "weekly_all": if limits.sevenDay == nil { limits.sevenDay = w }
                default: continue
                }
            }
            return limits.fiveHour == nil && limits.sevenDay == nil ? nil : limits
        }
        return nil
    }

    /// Rows past this are ignored.
    static let maxRows = 16

    private static func window(_ row: RawRow) -> ClaudeRateWindow? {
        guard let pct = row.percent?.value, pct.isFinite,
              let text = row.resets_at?.value, let reset = isoSeconds(text) else { return nil }
        return ClaudeRateWindow(usedPercent: min(max(pct, 0), 100), resetsAt: reset)
    }

    /// "2026-12-11T18:10:00.419915+00:00" → Unix seconds. Fractional seconds are dropped (any
    /// number of digits); at most 40 characters; years 2000-2100.
    static func isoSeconds(_ text: String) -> Double? {
        guard text.count <= 40 else { return nil }
        var s = text
        if let dot = s.firstIndex(of: ".") {
            let rest = s[s.index(after: dot)...]
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty else { return nil }
            s = String(s[..<dot]) + String(rest.dropFirst(digits.count))
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        guard let date = f.date(from: s) else { return nil }
        let t = date.timeIntervalSince1970
        return (946_684_800...4_102_444_800).contains(t) ? t : nil
    }

    // Only the fields DeckHost reads; the rest (session totals, credits, paths) is never decoded.
    private struct RawLine: Decodable {
        var type: Lossy<String>?
        var usage_report: Lossy<RawReport>?
    }
    private struct RawReport: Decodable { var rate_limits: Lossy<RawLimits>? }
    private struct RawLimits: Decodable { var limits: Lossy<[Lossy<RawRow>]>? }
    private struct RawRow: Decodable {
        var kind: Lossy<String>?
        var percent: Lossy<Double>?
        var resets_at: Lossy<String>?
    }
}

extension DashboardState {
    /// The limit windows the `claude.fiveHour` / `claude.sevenDay` tiles show: the newer of the
    /// statusline bridge's and the `/usage` report's (security.md 5.2, 5.17); nil before either.
    func claudeLimits() -> (updatedAt: Double, fiveHour: ClaudeRateWindow?, sevenDay: ClaudeRateWindow?)? {
        let bridge = claude.flatMap { c in c.limitsUpdatedAt.map { ($0, c.fiveHour, c.sevenDay) } }
        let report = plan.map { p in
            (p.updatedAt, p.fiveHour.flatMap { $0.resetsAt > now ? $0 : nil },
             p.sevenDay.flatMap { $0.resetsAt > now ? $0 : nil })
        }
        switch (bridge, report) {
        case let (b?, r?): return r.0 > b.0 ? r : b
        case let (b?, nil): return b
        case let (nil, r?): return r
        case (nil, nil): return nil
        }
    }
}

// MARK: - Off-Mac estimate

/// Adds up what this Mac's Claude Code sessions cost, from the status line's per-session
/// `cost.total_cost_usd` (security.md 5.2). Sessions that ran before DeckHost started count only
/// from then on.
public struct ClaudeLocalCostMeter: Equatable, Sendable {
    /// USD spent on this Mac since DeckHost started (list-price estimate).
    public private(set) var total: Double = 0
    private var last: [String: Double] = [:]
    private var primed = false

    public init() {}

    /// Sessions remembered; past this, those missing from the latest update are forgotten.
    static let maxSessions = 256

    /// Takes the newest cost of each session. A smaller cost than before means the session was
    /// cleared (`/clear` resets it) and counts from zero. A session missing from one update
    /// (DeckHost reads only the newest status files) is remembered, so it does not count twice.
    public mutating func update(_ bySession: [String: ClaudeStatusSample]) {
        for (id, sample) in bySession {
            guard let cost = sample.costUSD, cost.isFinite, cost >= 0 else { continue }
            if primed {
                if let prev = last[id] {
                    total += cost >= prev ? cost - prev : cost
                } else {
                    total += cost  // a session that started after DeckHost
                }
            }
            last[id] = cost
        }
        if last.count > Self.maxSessions { last = last.filter { bySession[$0.key] != nil } }
        primed = true
    }
}

/// What the `claude.offMac` tile shows (protocol.md 7.6).
public struct ClaudeOffMacEstimate: Equatable, Sendable {
    /// 5-hour limit share spent off this Mac today (the Mac's day), and in the current window.
    public var todayPercent: Double
    public var windowPercent: Double
    /// Dollar and token estimates; nil until calibrated (or no token data for tokens).
    public var todayUSD: Double?
    public var todayTokens: Double?
}

/// Estimates Claude usage that did not come from this Mac (cloud sessions, claude.ai chats,
/// other computers) from the 5-hour limit's rise between two `/usage` reports minus what the
/// Mac's sessions spent meanwhile (security.md 5.17). Calibration: dollars per 1% of the
/// 5-hour window, learned from stretches in which the Mac's sessions spent money. Off-Mac use in
/// the same stretch makes a ratio too low, so the upper quartile of the recent ratios is used.
/// Everything is an estimate at list price; the plan's real token budget is not published.
public struct ClaudeOffMacEstimator: Equatable, Sendable {
    /// Calibration ratios kept (USD per 1%); DeckHost stores them between launches.
    public static let maxRatios = 24
    /// A stretch becomes a ratio once the window rose this much and the Mac spent this much.
    static let minRatioPercent: Double = 3
    static let minRatioUSD: Double = 0.10
    /// Ratios outside this range are garbage.
    static let ratioRange: ClosedRange<Double> = 0.001...1_000
    /// Steps older than this are dropped.
    static let maxAge: Double = 2 * 86_400

    struct Step: Equatable, Sendable {
        var at: Double
        var windowEnd: Double
        var percent: Double
        var localUSD: Double
    }

    struct Reading: Equatable, Sendable {
        var percent: Double
        var resetsAt: Double
        var localTotal: Double
    }

    public private(set) var ratios: [Double]
    private var last: Reading?
    /// The stretch not yet turned into a ratio.
    private var pendingPercent: Double = 0
    private var pendingUSD: Double = 0
    private(set) var steps: [Step] = []

    public init(ratios: [Double] = []) {
        self.ratios = Array(ratios.filter { $0.isFinite && Self.ratioRange.contains($0) }.suffix(Self.maxRatios))
    }

    /// One `/usage` reading of the 5-hour window, with the Mac's cost meter total at that time.
    public mutating func add(fiveHour w: ClaudeRateWindow, localTotal: Double, at now: Double) {
        guard w.usedPercent.isFinite, w.resetsAt.isFinite, localTotal.isFinite else { return }
        defer { last = Reading(percent: w.usedPercent, resetsAt: w.resetsAt, localTotal: localTotal) }
        guard let prev = last else { return }
        // The same window keeps its reset time (seconds may differ between reports). In a new
        // window, everything used so far is new.
        let sameWindow = abs(w.resetsAt - prev.resetsAt) < 120
        let percent = sameWindow ? max(0, w.usedPercent - prev.percent) : w.usedPercent
        let usd = max(0, localTotal - prev.localTotal)
        steps.append(Step(at: now, windowEnd: w.resetsAt, percent: percent, localUSD: usd))
        steps.removeAll { now - $0.at > Self.maxAge }
        // A stretch grows while the Mac spends; a step without local spend ends it unused, so
        // off-Mac use between local sessions is not mixed in.
        guard usd > 0 else {
            pendingPercent = 0
            pendingUSD = 0
            return
        }
        pendingPercent += percent
        pendingUSD += usd
        guard pendingPercent >= Self.minRatioPercent else { return }
        if pendingUSD >= Self.minRatioUSD, Self.ratioRange.contains(pendingUSD / pendingPercent) {
            ratios.append(pendingUSD / pendingPercent)
            if ratios.count > Self.maxRatios { ratios.removeFirst(ratios.count - Self.maxRatios) }
        }
        pendingPercent = 0
        pendingUSD = 0
    }

    /// USD per 1% of the 5-hour window: the upper quartile of the kept ratios; nil before any.
    public var dollarsPerPercent: Double? {
        guard !ratios.isEmpty else { return nil }
        let sorted = ratios.sorted()
        return sorted[min(sorted.count - 1, (sorted.count * 3) / 4)]
    }

    /// The estimate for today (the Mac's day in `timeZone`) and the current window.
    /// `tokensPerDollar`: the Mac's own ratio, if known. Nil before the first reading.
    public func estimate(now: Double, timeZone: TimeZone, tokensPerDollar: Double?) -> ClaudeOffMacEstimate? {
        guard let last else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let dayStart = cal.startOfDay(for: Date(timeIntervalSince1970: now)).timeIntervalSince1970
        let ratio = dollarsPerPercent
        // Before calibration a step with local spend cannot be split, so it counts as the Mac's.
        func offPercent(_ s: Step) -> Double {
            if let ratio { return max(0, s.percent - s.localUSD / ratio) }
            return s.localUSD > 0 ? 0 : s.percent
        }
        let today = steps.filter { $0.at >= dayStart }.map(offPercent).reduce(0, +)
        let window = steps.filter { abs($0.windowEnd - last.resetsAt) < 120 }.map(offPercent).reduce(0, +)
        var e = ClaudeOffMacEstimate(todayPercent: today, windowPercent: window)
        if let ratio {
            e.todayUSD = today * ratio
            if let tpd = tokensPerDollar, tpd.isFinite, tpd > 0 { e.todayTokens = today * ratio * tpd }
        }
        return e
    }
}

extension DashboardState {
    /// Tokens per dollar of this Mac's sessions that have both a cost (status line) and token
    /// totals (OpenTelemetry); nil below $0.05 in all. Rough: token totals start when DeckHost
    /// first saw the session.
    func localTokensPerDollar() -> Double? {
        guard let sessions, let claude else { return nil }
        var tokens = 0.0, usd = 0.0
        for s in sessions {
            guard let t = s.tokens, let cost = claude.bySession[s.sessionID]?.costUSD, cost > 0 else { continue }
            tokens += t.input + t.cached + t.output
            usd += cost
        }
        return usd >= 0.05 && tokens > 0 ? tokens / usd : nil
    }

    /// `claude.offMac` (protocol.md 7.6, security.md 5.17).
    func offMacState(title: String) -> ControlState {
        guard let e = offMac.estimate(now: now, timeZone: timeZone, tokensPerDollar: localTokensPerDollar()) else {
            return ControlState(title: title, subtitle: "Waiting for data")
        }
        let percents = "Today \(Int(e.todayPercent.rounded()))% · window \(Int(e.windowPercent.rounded()))%"
        guard let usd = e.todayUSD else {
            return ControlState(title: title, subtitle: "\(percents)\nWaiting for calibration")
        }
        var first = "~" + Self.dollars(usd)
        if let tokens = e.todayTokens { first += " · ~\(Self.count(tokens)) tokens" }
        return ControlState(title: title, subtitle: "\(first)\n\(percents)")
    }
}
