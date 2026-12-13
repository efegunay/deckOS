import Foundation

// Dashboard tiles (protocol.md 7.6, security.md 5.2): keys whose state the host fills from data
// it reads on the Mac. The remote only shows them and, like any key, sends `input` (K1).

/// What a dashboard tile shows. Set as `show` on a key in config.json (config.md).
public enum DashboardSource: String, Codable, Sendable, CaseIterable {
    /// Claude Code: share of the 5-hour usage limit used, and when it resets.
    case claudeFiveHour = "claude.fiveHour"
    /// Claude Code: share of the weekly usage limit used, and when it resets.
    case claudeSevenDay = "claude.sevenDay"
    /// Claude Code sessions on this Mac: how many are active, model, context, estimated cost.
    case claudeSessions = "claude.sessions"
    /// This connection: local network or VPN, and how many devices are paired.
    case deckosConnection = "deckos.connection"
    /// Claude Code tokens per minute and the last 10 minutes (OpenTelemetry, security.md 5.3).
    case claudeTokenRate = "claude.tokenRate"
    /// Claude Code sessions from hooks: which wait for you, run or are idle (security.md 5.4).
    case claudeSessionList = "claude.sessionList"
    /// What Music or Spotify plays, with previous, play/pause and next (security.md 5.6).
    case mediaNowPlaying = "media.nowPlaying"
    /// Weather for the city set on the Mac, from Open-Meteo (security.md 5.7).
    case weather = "weather"
    /// This Mac's CPU, GPU, memory and network over the last two minutes (security.md 5.8).
    case macCPU = "mac.cpu"
    case macGPU = "mac.gpu"
    case macMemory = "mac.memory"
    case macNetwork = "mac.network"
    /// The next events from the Mac's Calendar, with a countdown (security.md 5.9).
    case calendarNext = "calendar.next"
    /// Lock Screen clock: the iPad's own time and date, plus a short host summary (protocol.md 7.6).
    case clock = "clock"
    /// The regular apps that used the most CPU in the last minute (security.md 5.8, `mac.topApps`).
    case macTopApps = "mac.topApps"
    /// Codex: share of the shorter usage limit window (normally 5 hours) used (security.md 5.15).
    case codexFiveHour = "codex.fiveHour"
    /// Codex: share of the longer usage limit window (normally weekly) used (security.md 5.15).
    case codexSevenDay = "codex.sevenDay"
    /// A value a local script pushed to 127.0.0.1:4318 (security.md 5.11); the name is the
    /// control's `push` field.
    case push = "push"

    /// Claude usage that did not come from this Mac (cloud sessions, claude.ai), estimated from
    /// the 5-hour limit (security.md 5.17).
    case claudeOffMac = "claude.offMac"

    /// Claude Code's 5-hour and weekly limits and the active session's context as nested rings,
    /// like the Fitness app's (protocol.md 7.6 `rings`).
    case claudeRings = "claude.rings"

    /// Codex's usage limits as nested rings, plus the newest request's context when Codex gives
    /// the window (security.md 5.15).
    case codexRings = "codex.rings"
    /// Codex sessions from Codex hooks: which wait for you, run or are idle (security.md 5.15).
    case codexSessionList = "codex.sessionList"
    /// Codex tokens per minute and the last 10 minutes, from Codex hooks (security.md 5.15).
    case codexTokenRate = "codex.tokenRate"
    /// Codex tokens and prompts since midnight, from Codex hooks (security.md 5.15).
    case codexToday = "codex.today"
    /// Antigravity's usage limits as nested rings (5-hour and weekly), plus the newest request's
    /// context or third-party quota as a third ring (security.md 5.21).
    case antigravityRings = "antigravity.rings"
    /// Antigravity sessions from Antigravity hooks: which run or are idle (security.md 5.21).
    case antigravitySessionList = "antigravity.sessionList"
    /// Antigravity tokens per minute and the last 10 minutes, from Antigravity hooks (security.md 5.21).
    case antigravityTokenRate = "antigravity.tokenRate"
    /// Antigravity tokens and turns since midnight, from Antigravity hooks (security.md 5.21).
    case antigravityToday = "antigravity.today"
    /// Home's "Needs You" list: Claude, Codex and Antigravity sessions that wait for you, then turns
    /// that ended in the last `NeedsYou.finishedWindow` (protocol.md 7.6).
    case homeNeedsYou = "home.needsYou"

    /// Sources fed by Codex hooks (security.md 5.15), not by `codex app-server`.
    public var isCodexHookTile: Bool { [.codexSessionList, .codexTokenRate, .codexToday].contains(self) }
    /// Sources fed by Antigravity hooks (security.md 5.21).
    public var isAntigravityHookTile: Bool { [.antigravitySessionList, .antigravityTokenRate, .antigravityToday].contains(self) }

    /// Sources DeckHost samples every 2 s while a tile shows one (security.md 5.8).
    public var isSystemStat: Bool { [.macCPU, .macGPU, .macMemory, .macNetwork].contains(self) }

    /// Title when the control has none in config.json.
    public var defaultTitle: String {
        switch self {
        case .claudeFiveHour: return "Claude 5-hour"
        case .claudeSevenDay: return "Claude weekly"
        case .claudeSessions: return "Claude Code"
        case .deckosConnection: return "deckOS"
        case .claudeTokenRate: return "Claude tokens/min"
        case .claudeSessionList: return "Claude sessions"
        case .mediaNowPlaying: return "Now Playing"
        case .weather: return "Weather"
        case .macCPU: return "CPU"
        case .macGPU: return "GPU"
        case .macMemory: return "Memory"
        case .macNetwork: return "Network"
        case .calendarNext: return "Calendar"
        case .clock: return "Clock"
        case .macTopApps: return "Top CPU"
        case .codexFiveHour: return "Codex 5-hour"
        case .codexSevenDay: return "Codex weekly"
        case .push: return "Value"
        case .claudeOffMac: return "Claude cloud"
        case .claudeRings: return "Claude"
        case .codexRings: return "Codex"
        case .codexSessionList: return "Codex sessions"
        case .codexTokenRate: return "Codex tokens/min"
        case .codexToday: return "Codex today"
        case .antigravityRings: return "Antigravity"
        case .antigravitySessionList: return "Antigravity sessions"
        case .antigravityTokenRate: return "Antigravity tokens/min"
        case .antigravityToday: return "Antigravity today"
        case .homeNeedsYou: return "Needs You"
        }
    }
}

// MARK: - Claude Code statusline data (security.md 5.2)

/// One rate limit window from Claude Code's statusline JSON (`rate_limits.five_hour`, ...).
public struct ClaudeRateWindow: Equatable, Sendable {
    /// 0...100.
    public var usedPercent: Double
    /// Unix seconds.
    public var resetsAt: Double

    public init(usedPercent: Double, resetsAt: Double) {
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }
}

/// The few fields DeckHost keeps from one Claude Code statusline update. Everything else in
/// that JSON (working folder, transcript path, workspace) is dropped here and never leaves the
/// Mac (security.md 5.2).
public struct ClaudeStatusSample: Equatable, Sendable {
    /// When the bridge wrote the file (Unix seconds, the file's modification time).
    public var updatedAt: Double
    public var fiveHour: ClaudeRateWindow?
    public var sevenDay: ClaudeRateWindow?
    /// Estimated session cost in USD (Claude Code computes it at list price).
    public var costUSD: Double?
    /// Context window use, 0...100.
    public var contextPercent: Double?
    /// Model display name, at most `maxModelLength` printable characters.
    public var model: String?
    /// Session id from the file name (`<session_id>.json`), only to match the session list's
    /// sessions on the Mac (security.md 5.2, 5.4); never sent. Nil for `unknown.json`.
    public var sessionID: String?

    /// A statusline JSON larger than this is ignored.
    public static let maxBytes = 64 * 1024
    public static let maxModelLength = 32
    /// Costs above this are treated as garbage.
    static let maxCostUSD = 1_000_000.0

    public init(updatedAt: Double, fiveHour: ClaudeRateWindow? = nil, sevenDay: ClaudeRateWindow? = nil,
                costUSD: Double? = nil, contextPercent: Double? = nil, model: String? = nil,
                sessionID: String? = nil) {
        self.updatedAt = updatedAt
        self.sessionID = sessionID
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.costUSD = costUSD
        self.contextPercent = contextPercent
        self.model = model
    }

    /// The session id a bridge file name stands for: `<session_id>.json` with a valid id.
    /// `unknown.json` (the bridge found no id) matches no session (security.md 5.4).
    public static func sessionID(fileName: String) -> String? {
        guard fileName.hasSuffix(".json") else { return nil }
        let id = String(fileName.dropLast(5))
        guard id != "unknown", ClaudeHookEvent.isValidSessionID(id) else { return nil }
        return id
    }

    /// Parses the JSON Claude Code passes to its statusline command. The file is untrusted
    /// (any local process can write it): over-size or non-JSON input gives nil; a field of the
    /// wrong type, out of range or not finite is left out.
    public static func parse(_ data: Data, updatedAt: Double) -> ClaudeStatusSample? {
        guard data.count <= maxBytes, let raw = try? JSONDecoder().decode(RawStatus.self, from: data) else {
            return nil
        }
        var sample = ClaudeStatusSample(updatedAt: updatedAt)
        sample.fiveHour = window(raw.rate_limits?.value?.five_hour?.value)
        sample.sevenDay = window(raw.rate_limits?.value?.seven_day?.value)
        if let cost = raw.cost?.value?.total_cost_usd?.value, (0...maxCostUSD).contains(cost) {
            sample.costUSD = cost
        }
        if let pct = raw.context_window?.value?.used_percentage?.value {
            sample.contextPercent = min(max(pct, 0), 100)
        }
        sample.model = raw.model?.value?.display_name?.value.flatMap(cleanName)
        return sample
    }

    private static func window(_ w: RawWindow?) -> ClaudeRateWindow? {
        guard let used = w?.used_percentage?.value, let reset = w?.resets_at?.value, reset > 0 else { return nil }
        return ClaudeRateWindow(usedPercent: min(max(used, 0), 100), resetsAt: reset)
    }

    private static func cleanName(_ s: String) -> String? {
        let printable = String(String.UnicodeScalarView(s.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        }))
        let trimmed = printable.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxModelLength))
    }
}

/// A field that decodes to nil instead of failing when it has the wrong type.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(T.self) }
}

// Only the fields DeckHost keeps (statusline docs); everything else is never decoded.
private struct RawStatus: Decodable {
    var rate_limits: Lossy<RawLimits>?
    var cost: Lossy<RawCost>?
    var context_window: Lossy<RawContext>?
    var model: Lossy<RawModel>?
}
private struct RawLimits: Decodable { var five_hour: Lossy<RawWindow>?; var seven_day: Lossy<RawWindow>? }
private struct RawWindow: Decodable { var used_percentage: Lossy<Double>?; var resets_at: Lossy<Double>? }
private struct RawCost: Decodable { var total_cost_usd: Lossy<Double>? }
private struct RawContext: Decodable { var used_percentage: Lossy<Double>? }
private struct RawModel: Decodable { var display_name: Lossy<String>? }

/// Claude Code usage on this Mac, combined from the latest statusline files.
public struct ClaudeUsage: Equatable, Sendable {
    /// A session whose file changed in the last 10 minutes counts as active.
    public static let activeWindow: Double = 600

    /// Account-wide limits from the newest file that has them; nil once the window has reset.
    public var fiveHour: ClaudeRateWindow?
    public var sevenDay: ClaudeRateWindow?
    /// When the newest limit value was written.
    public var limitsUpdatedAt: Double?
    public var activeSessions: Int
    /// Sum of the active sessions' estimated cost.
    public var activeCostUSD: Double?
    /// Model and context of the most recently updated active session.
    public var model: String?
    public var contextPercent: Double?
    /// The newest sample of each session whose file name has a session id, for the session
    /// detail (security.md 5.4). Mac only.
    public var bySession: [String: ClaudeStatusSample] = [:]

    public init(fiveHour: ClaudeRateWindow? = nil, sevenDay: ClaudeRateWindow? = nil,
                limitsUpdatedAt: Double? = nil, activeSessions: Int = 0, activeCostUSD: Double? = nil,
                model: String? = nil, contextPercent: Double? = nil) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.limitsUpdatedAt = limitsUpdatedAt
        self.activeSessions = activeSessions
        self.activeCostUSD = activeCostUSD
        self.model = model
        self.contextPercent = contextPercent
    }

    public init(samples: [ClaudeStatusSample], now: Double) {
        self.init()
        let newest = samples.sorted { $0.updatedAt > $1.updatedAt }
        // The limits belong to the account, so the newest value wins. Claude Code drops a window
        // once its reset time passes; so do we (statusline docs).
        if let s = newest.first(where: { $0.fiveHour != nil || $0.sevenDay != nil }) {
            limitsUpdatedAt = s.updatedAt
            fiveHour = s.fiveHour.flatMap { $0.resetsAt > now ? $0 : nil }
            sevenDay = s.sevenDay.flatMap { $0.resetsAt > now ? $0 : nil }
        }
        let active = newest.filter { now - $0.updatedAt <= Self.activeWindow }
        activeSessions = active.count
        let costs = active.compactMap(\.costUSD)
        activeCostUSD = costs.isEmpty ? nil : costs.reduce(0, +)
        model = active.first?.model
        contextPercent = active.first?.contextPercent
        for s in newest {
            guard let id = s.sessionID, bySession[id] == nil else { continue }
            bySession[id] = s
        }
    }
}

// MARK: - Tile states

/// Data the dashboard tiles read, kept in `HostCore.dashboard`. DeckHost refreshes it, then
/// calls `HostConnection.statesChanged`.
public struct DashboardState: Equatable, Sendable {
    /// Nil until DeckHost has looked for Claude Code data.
    public var claude: ClaudeUsage?
    /// The Mac's time zone, for reset times.
    public var timeZone: TimeZone
    /// When DeckHost last refreshed `claude` (Unix seconds).
    public var now: Double
    /// Nil until Claude Code sent its first token metric.
    public var tokens: ClaudeTokenRate?
    /// Nil until the first Claude Code hook arrived; then the current list (may be empty).
    public var sessions: [ClaudeSessionInfo]?
    /// Session id to the id of its channel helper when that helper can be the reply target
    /// (`HostCore.refreshSessionChannels`, protocol.md 7.8). Shown as `TileRowInfo.channel`.
    public var sessionChannels: [String: Int] = [:]
    /// Music or Spotify on this Mac (security.md 5.6).
    public var nowPlaying = NowPlayingTracker()
    /// Nil until the first forecast arrived (security.md 5.7).
    public var weather: WeatherCard?
    /// Mac stats, the last two minutes (security.md 5.8).
    public var system = SystemStats()
    /// Events in the next 48 hours; nil until read. `calendarAllowed` false: no permission.
    public var calendarEvents: [CalendarEventInfo]?
    public var calendarAllowed = true
    /// Apps using the most CPU over the last 60 s; nil until sampled (security.md 5.8).
    public var topApps: [TopAppUsage]?
    /// The newest `claude -p /usage` report; nil before one (security.md 5.17).
    public var plan: ClaudePlanLimits?
    /// Off-Mac usage estimate for `claude.offMac` (security.md 5.17).
    public var offMac = ClaudeOffMacEstimator()
    /// Nil until DeckHost has asked Codex (security.md 5.15).
    public var codex: CodexStatus?
    /// Codex sessions and tokens from Codex hooks; nil until DeckHost publishes the first
    /// snapshot (security.md 5.15).
    public var codexActivity: CodexActivitySnapshot?
    /// Nil until DeckHost has asked Antigravity (security.md 5.21).
    public var antigravity: AntigravityStatus?
    /// Antigravity sessions and tokens from Antigravity hooks; nil until DeckHost publishes the
    /// first snapshot (security.md 5.21).
    public var antigravityActivity: AntigravityActivitySnapshot?
    /// Values pushed by local scripts (security.md 5.11).
    public var pushed = PushStore()
    /// When `pushed` last changed or was pruned (Unix seconds), to hide an expired value.
    public var pushNow: Double = 0

    public init(claude: ClaudeUsage? = nil, timeZone: TimeZone = .current, now: Double = 0,
                tokens: ClaudeTokenRate? = nil, sessions: [ClaudeSessionInfo]? = nil) {
        self.claude = claude
        self.timeZone = timeZone
        self.now = now
        self.tokens = tokens
        self.sessions = sessions
    }

    /// What the tile shows. `value` is a 0...1 meter; text is short and has no paths (7.6).
    /// - Parameters:
    ///   - promptsShown: permission prompts this connection was shown (clock summary, 7.7).
    ///   - readsNowPlaying: the config has a `media.nowPlaying` tile (clock summary, security.md 5.6).
    ///   - rowInfo: add `TileRow.info` to session list rows; only for a tile without an action
    ///     (protocol.md 7.6).
    ///   - appIcon: an app's icon hash by bundle ID, for `mac.topApps` bars (protocol.md 7.4).
    public func state(for source: DashboardSource, title: String?, overVPN: Bool,
                      pairedDevices: Int, promptsShown: Int = 0,
                      readsNowPlaying: Bool = false, rowInfo: Bool = false,
                      appIcon: (String) -> String? = { _ in nil }) -> ControlState {
        let title = title ?? source.defaultTitle
        switch source {
        case .claudeFiveHour, .claudeSevenDay:
            // The newer of the status line bridge and the `/usage` report (security.md 5.17).
            guard let limits = claudeLimits() else {
                return ControlState(title: title, subtitle: "Waiting for data")
            }
            guard let w = source == .claudeFiveHour ? limits.fiveHour : limits.sevenDay else {
                return ControlState(title: title, value: 0, subtitle: "0% · reset")
            }
            let window = source == .claudeFiveHour ? Self.fiveHourWindow : Self.sevenDayWindow
            return limitState(title: title, usedPercent: w.usedPercent, resetsAt: w.resetsAt, window: window)
        case .claudeSessions:
            guard let claude, claude.activeSessions > 0 else {
                return ControlState(title: title, subtitle: "No active sessions")
            }
            var first = "\(claude.activeSessions) active"
            if let model = claude.model { first += " · \(model)" }
            var second: [String] = []
            if let pct = claude.contextPercent { second.append("Context \(Int(pct.rounded()))%") }
            if let cost = claude.activeCostUSD { second.append(Self.dollars(cost)) }
            let subtitle = second.isEmpty ? first : first + "\n" + second.joined(separator: " · ")
            return ControlState(title: title, value: claude.contextPercent.map { $0 / 100 }, subtitle: subtitle)
        case .deckosConnection:
            let link = overVPN ? "VPN" : "Local network"
            return ControlState(title: title, subtitle: "\(link)\n\(pairedDevices) paired device\(pairedDevices == 1 ? "" : "s")")
        case .claudeTokenRate:
            guard let tokens else { return ControlState(title: title, subtitle: "Waiting for data") }
            return Self.tokenRateState(title: title, tokens: tokens)
        case .claudeSessionList:
            guard let sessions else { return ControlState(title: title, subtitle: "Waiting for data") }
            return sessionListState(title: title, sessions: sessions,
                                    detail: rowInfo ? { sessionDetail($0) } : nil)
        case .mediaNowPlaying:
            // `subtitle` and `value` are what an older remote draws (protocol.md 7.6).
            let media = nowPlaying.shown ?? .idle
            var progress: Double?
            if let d = media.duration, d > 0, let p = media.position { progress = min(max(p / d, 0), 1) }
            return ControlState(title: title, value: progress,
                                subtitle: [media.title, media.artist].compactMap { $0 }.joined(separator: "\n"),
                                media: media)
        case .weather:
            guard let weather else { return ControlState(title: title, subtitle: "Waiting for data") }
            return ControlState(title: title, subtitle: weather.subtitle, weather: weather)
        case .macCPU, .macGPU, .macMemory, .macNetwork:
            return system.state(for: source, title: title)
        case .calendarNext:
            guard calendarAllowed else {
                return ControlState(title: title, subtitle: "Calendar permission needed\nMac: Settings → Privacy → Calendars")
            }
            guard let events = calendarEvents else { return ControlState(title: title, subtitle: "Waiting for data") }
            // Event titles never go over VPN (security.md 5.9, Efe's decision).
            let card = CalendarTile.card(events: events, now: now, timeZone: timeZone, hideTitles: overVPN)
            let first = card.items.first
            let subtitle = first.map { "\($0.title)\n\($0.day) \($0.time)" } ?? "No upcoming events"
            return ControlState(title: title, subtitle: subtitle, calendar: card)
        case .clock:
            // An older remote draws `subtitle` as a plain tile (protocol.md 7.6).
            let card = clockCard(promptsShown: promptsShown, readsNowPlaying: readsNowPlaying)
            let items = card.summary.map(\.text).joined(separator: " · ")
            return ControlState(title: title, subtitle: items.isEmpty ? "Clock" : "Clock\n" + items, clock: card)
        case .macTopApps:
            return TopAppsTracker.state(apps: topApps, title: title, iconHash: appIcon)
        case .push:
            // Filled per control from `pushed` (`pushState`); the source alone names no value.
            return ControlState(title: title, subtitle: "No data")
        case .codexFiveHour, .codexSevenDay:
            return codexState(long: source == .codexSevenDay, title: title)
        case .claudeOffMac:
            return offMacState(title: title)
        // In the AI's own colours on any page, Home too (protocol.md 7.6 "Page themes").
        case .claudeRings:
            var state = ringsState(title: title)
            state.theme = PageTheme.claude.rawValue
            return state
        case .codexRings:
            var state = codexRingsState(title: title)
            state.theme = PageTheme.codex.rawValue
            return state
        case .codexSessionList, .codexTokenRate, .codexToday:
            return codexActivityState(for: source, title: title, rowInfo: rowInfo)
        case .antigravityRings:
            var state = antigravityRingsState(title: title)
            state.theme = PageTheme.antigravity.rawValue
            return state
        case .antigravitySessionList, .antigravityTokenRate, .antigravityToday:
            return antigravityActivityState(for: source, title: title, rowInfo: rowInfo)
        case .homeNeedsYou:
            return needsYouState(title: title)
        }
    }

    /// A tokens per minute tile (`claude.tokenRate`, `codex.tokenRate`).
    static func tokenRateState(title: String, tokens: ClaudeTokenRate) -> ControlState {
        let detail = "output \(count(tokens.outputPerMinute)) · cache \(count(tokens.cacheReadPerMinute))"
        return ControlState(title: title, subtitle: "\(count(tokens.perMinute))\n\(detail)",
                            series: Array(tokens.series.suffix(ControlState.maxSeries)))
    }

    /// A session list tile (`claude.sessionList`, `codex.sessionList`): counts, then one row per
    /// session, waiting first. `detail` adds `TileRow.info` (protocol.md 7.6).
    func sessionListState(title: String, sessions: [ClaudeSessionInfo],
                          detail: ((ClaudeSessionInfo) -> TileRowInfo)?) -> ControlState {
        guard !sessions.isEmpty else { return ControlState(title: title, subtitle: "No sessions") }
        let counts = Dictionary(grouping: sessions, by: \.status).mapValues(\.count)
        let parts = [(ClaudeSessionStatus.waiting, "waiting"), (.running, "running"), (.idle, "idle")]
            .compactMap { status, word in counts[status].map { "\($0) \(word)" } }
        let rows = sessions.prefix(ControlState.maxRows).map { s in
            TileRow(label: s.folder ?? "Untitled session", status: s.status.rawValue,
                    detail: Self.duration(now - s.since), info: detail?(s))
        }
        let rest = parts.dropFirst().joined(separator: " · ")
        return ControlState(title: title, subtitle: rest.isEmpty ? parts[0] : parts[0] + "\n" + rest,
                            rows: Array(rows))
    }

    /// A usage limit tile: share used, reset time and the pace notch and forecast (protocol.md 7.6).
    func limitState(title: String, usedPercent: Double, resetsAt: Double, window: Double) -> ControlState {
        let pace = Self.pace(usedPercent: usedPercent, resetsAt: resetsAt, window: window, now: now)
        var note: String?
        if usedPercent >= 100 {
            note = "Full"
        } else if let pace {
            note = pace.fullAt.map { "At this pace, full around \(whenText($0, now: now))" } ?? "At this pace, it lasts"
        }
        return ControlState(title: title, value: usedPercent / 100,
                            subtitle: "\(Int(usedPercent.rounded()))%\n\(resetText(resetsAt, now: now))",
                            mark: pace?.mark, note: note)
    }

    /// `codex.fiveHour` / `codex.sevenDay` (protocol.md 7.6, security.md 5.15).
    func codexState(long: Bool, title: String) -> ControlState {
        switch codex {
        case nil:
            return ControlState(title: title, subtitle: "Waiting for data")
        case .notInstalled:
            return ControlState(title: title, subtitle: "Codex not found\nInstall Codex CLI on the Mac")
        case .unavailable:
            return ControlState(title: title, subtitle: "Can't read limit\nSign in to Codex with ChatGPT")
        case .failed:
            return ControlState(title: title, subtitle: "Codex did not start\nUpdate Codex CLI")
        case .limits(let limits):
            guard let w = long ? limits.long : limits.short else {
                return ControlState(title: title, subtitle: "Not on this account")
            }
            guard let resetsAt = w.resetsAt else {
                // No reset time from Codex: the share only, no pace (security.md 5.15).
                return ControlState(title: title, value: w.usedPercent / 100,
                                    subtitle: "\(Int(w.usedPercent.rounded()))%")
            }
            // Like Claude's: a window whose reset time passed shows as reset (protocol.md 7.6).
            guard resetsAt > now else { return ControlState(title: title, value: 0, subtitle: "0% · reset") }
            return limitState(title: title, usedPercent: w.usedPercent, resetsAt: resetsAt,
                              window: w.length(long: long))
        }
    }

    /// The session detail of one session list row (protocol.md 7.6 `TileRow.info`, security.md
    /// 5.4): hook times, the status line file of the same session id (model, context, cost) and
    /// its token totals. The session id itself stays here.
    func sessionDetail(_ s: ClaudeSessionInfo) -> TileRowInfo {
        let status = claude?.bySession[s.sessionID]
        return TileRowInfo(started: s.started?.rounded(), active: s.lastSeen.rounded(), model: status?.model,
                           context: status?.contextPercent.map { ($0 * 10).rounded() / 1000 },
                           cost: status?.costUSD.map { ($0 * 100).rounded() / 100 },
                           tokensIn: s.tokens?.input, tokensCached: s.tokens?.cached,
                           tokensOut: s.tokens?.output, channel: sessionChannels[s.sessionID])
    }

    /// Whether a stacked tile of this source asks to come to the front (protocol.md 7.6):
    /// a Claude session waits for you, or music plays.
    public func raises(_ source: DashboardSource) -> Bool {
        switch source {
        case .claudeSessionList: return sessions?.contains { $0.status == .waiting } ?? false
        case .codexSessionList: return codexActivity?.sessions?.contains { $0.status == .waiting } ?? false
        case .antigravitySessionList: return antigravityActivity?.sessions?.contains { $0.status == .waiting } ?? false
        case .homeNeedsYou:
            return (sessions ?? []).contains { $0.status == .waiting }
                || (codexActivity?.sessions ?? []).contains { $0.status == .waiting }
                || (antigravityActivity?.sessions ?? []).contains { $0.status == .waiting }
        case .mediaNowPlaying: return nowPlaying.shown?.playing == true
        default: return false
        }
    }

    /// "<1 min", "12 min", "1h 5 min", "3d" for a non-negative number of seconds.
    static func duration(_ seconds: Double) -> String {
        let minutes = Int(max(seconds, 0) / 60)
        if minutes < 1 { return "<1 min" }
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 24 * 60 { return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60) min" }
        return "\(minutes / (24 * 60))d"
    }

    private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// Length of Claude's usage limit windows, in seconds.
    static let fiveHourWindow: Double = 5 * 3_600
    static let sevenDayWindow: Double = 7 * 86_400

    /// Linear pace for a limit window (protocol.md 7.6). `mark` is the share of the window that
    /// has passed (3 decimals); `fullAt` is when usage reaches 100% at the average rate so far,
    /// nil if that is after the reset. Nil (no forecast) in the first 5% of the window or before
    /// 1% is used, where a rate says little.
    static func pace(usedPercent: Double, resetsAt: Double, window: Double,
                     now: Double) -> (mark: Double, fullAt: Double?)? {
        let elapsed = window - (resetsAt - now)
        guard elapsed >= window * 0.05, elapsed <= window, usedPercent >= 1 else { return nil }
        let mark = (elapsed / window * 1000).rounded() / 1000
        guard usedPercent < 100 else { return (mark, now) }  // already full
        let fullAt = now + (100 - usedPercent) * elapsed / usedPercent
        return (mark, fullAt < resetsAt ? fullAt : nil)
    }

    /// "Resets 21:20" within a day, otherwise "Resets Mon 09:00" (Mac's time zone).
    func resetText(_ resetsAt: Double, now: Double) -> String {
        "Resets \(whenText(resetsAt, now: now))"
    }

    /// "21:20" within a day of `now`, otherwise "Mon 09:00" (Mac's time zone).
    func whenText(_ time: Double, now: Double) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.weekday, .hour, .minute], from: Date(timeIntervalSince1970: time))
        let clock = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        guard time - now >= 86_400 else { return clock }
        return "\(Self.weekdays[((c.weekday ?? 1) - 1 + 7) % 7]) \(clock)"
    }

    /// "850", "18.4K", "1.2M" (decimal point).
    static func count(_ value: Double) -> String {
        func one(_ v: Double) -> String { String(format: "%.1f", v) }
        // Compare rounded values so 999.6 reads "1.0K", not "1000" (and likewise for "M").
        if value.rounded() < 1_000 { return String(Int(value.rounded())) }
        if (value / 100).rounded() < 10_000 { return one(value / 1_000) + "K" }
        return one(value / 1_000_000) + "M"
    }

    /// "$3.12" (decimal point).
    static func dollars(_ value: Double) -> String {
        "$" + String(format: "%.2f", value)
    }
}
