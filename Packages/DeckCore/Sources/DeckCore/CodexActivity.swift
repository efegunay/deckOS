import Foundation

/// Codex sessions, tokens per minute and today's totals from Codex hooks (security.md 5.15).
public typealias CodexActivity = AgentActivity<CodexAgent>

/// An agent's sessions, tokens per minute and today's totals from its hooks (security.md 5.15,
/// 5.21). Kept by DeckHost in memory only; the session ids stay on the Mac. Reuses the Claude
/// session and token trackers: the states (waiting, running, idle), staleness, late async events
/// and the 10-minute rate work the same way.
public struct AgentActivity<Agent: HookAgent>: Equatable, Sendable {
    public private(set) var sessions = ClaudeSessionTracker()
    public private(set) var tokens = ClaudeTokenTracker()
    /// Model and last context share per listed session (`TileRowInfo`, the context ring).
    private var models: [String: String] = [:]
    private var contexts: [String: Double] = [:]
    /// Model and context share of the newest model request of any session.
    public private(set) var latestModel: String?
    public private(set) var latestContext: Double?
    /// When `latestContext` arrived, so the ring empties when the agent has been quiet.
    public private(set) var latestAt: Double?
    public private(set) var today = CodexDay()

    public init() {}

    public mutating func apply(_ hook: AgentHook<Agent>, at now: Double, timeZone: TimeZone) {
        let id = hook.event.sessionID
        sessions.apply(hook.event, at: now)
        let listed = sessions.sessions[id] != nil
        today.roll(now: now, timeZone: timeZone)
        if hook.event.kind == Agent.turnKind { today.turns = min(today.turns + 1, CodexDay.maxTurns) }
        if listed, let model = hook.model { models[id] = model }
        if let usage = hook.usage {
            let points = usage.points
            tokens.record(points, at: now)
            if listed {
                sessions.record(points.map { var p = $0; p.sessionID = id; return p }, at: now)
                if let share = usage.contextShare { contexts[id] = share }
            }
            today.tokens = min(today.tokens + usage.input + usage.output, TileRowInfo.maxTokens)
            latestModel = hook.model ?? latestModel
            latestContext = usage.contextShare
            latestAt = now
        }
        models = models.filter { sessions.sessions[$0.key] != nil }
        contexts = contexts.filter { sessions.sessions[$0.key] != nil }
    }

    /// What the agent's tiles read, at `now`.
    public func snapshot(now: Double, timeZone: TimeZone) -> CodexActivitySnapshot {
        var day = today
        day.roll(now: now, timeZone: timeZone)
        return CodexActivitySnapshot(
            sessions: sessions.hasData ? sessions.list(now: now) : nil,
            tokens: tokens.hasData ? tokens.rate(now: now) : nil,
            today: day, models: models, contexts: contexts,
            latestModel: latestModel,
            latestContext: latestAt.flatMap { now - $0 <= ClaudeUsage.activeWindow ? latestContext : nil })
    }
}

/// Tokens and turns since local midnight (the Mac's time zone). Memory only: a DeckHost restart
/// starts the day again from zero.
public struct CodexDay: Equatable, Sendable {
    public static let maxTurns = 1_000_000
    /// "yyyy-MM-dd" of the day the counts belong to.
    public var day = ""
    public var tokens: Double = 0
    public var turns = 0

    public init() {}

    mutating func roll(now: Double, timeZone: TimeZone) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: now))
        let key = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        guard key != day else { return }
        // A clock set backwards by a day also starts a new count; never mixes two days.
        day = key
        tokens = 0
        turns = 0
    }
}

/// The Codex or Antigravity page's data at one moment (`DashboardState.codexActivity`,
/// `antigravityActivity`).
public struct CodexActivitySnapshot: Equatable, Sendable {
    /// Nil until the agent's first hook arrived; then the current list (may be empty).
    public var sessions: [ClaudeSessionInfo]?
    /// Nil until the first model request with token counts.
    public var tokens: ClaudeTokenRate?
    public var today: CodexDay
    public var models: [String: String]
    public var contexts: [String: Double]
    public var latestModel: String?
    /// Context share of the newest request in the last 10 minutes, if the agent gave the window.
    public var latestContext: Double?

    public init(sessions: [ClaudeSessionInfo]? = nil, tokens: ClaudeTokenRate? = nil, today: CodexDay = CodexDay(),
                models: [String: String] = [:], contexts: [String: Double] = [:], latestModel: String? = nil,
                latestContext: Double? = nil) {
        self.sessions = sessions
        self.tokens = tokens
        self.today = today
        self.models = models
        self.contexts = contexts
        self.latestModel = latestModel
        self.latestContext = latestContext
    }
}
