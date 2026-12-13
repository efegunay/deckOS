import Foundation

/// Antigravity sessions, tokens per minute and today's totals from Antigravity hooks (security.md
/// 5.21). Kept by DeckHost in memory only; the conversation ids stay on the Mac. Reuses
/// `ClaudeSessionTracker`, `ClaudeTokenTracker` and `CodexDay` so states (waiting, running, idle),
/// staleness, late async events, midnight rollover and the 10-minute rate work the same way.
public struct AntigravityActivity: Equatable, Sendable {
    public private(set) var sessions = ClaudeSessionTracker()
    public private(set) var tokens = ClaudeTokenTracker()
    /// Model and last context share per listed session (`TileRowInfo`).
    private var models: [String: String] = [:]
    private var contexts: [String: Double] = [:]
    /// Model and context share of the newest model invocation of any session.
    public private(set) var latestModel: String?
    public private(set) var latestContext: Double?
    public private(set) var latestAt: Double?
    public private(set) var today = CodexDay()

    public init() {}

    public mutating func apply(_ hook: AntigravityHook, at now: Double, timeZone: TimeZone) {
        let id = hook.event.sessionID
        sessions.apply(hook.event, at: now)
        let listed = sessions.sessions[id] != nil
        today.roll(now: now, timeZone: timeZone)
        if hook.completesTurn { today.turns = min(today.turns + 1, CodexDay.maxTurns) }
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

    /// What the Antigravity tiles read, at `now`.
    public func snapshot(now: Double, timeZone: TimeZone) -> AntigravityActivitySnapshot {
        var day = today
        day.roll(now: now, timeZone: timeZone)
        return AntigravityActivitySnapshot(
            sessions: sessions.hasData ? sessions.list(now: now) : nil,
            tokens: tokens.hasData ? tokens.rate(now: now) : nil,
            today: day, models: models, contexts: contexts,
            latestModel: latestModel,
            latestContext: latestAt.flatMap { now - $0 <= ClaudeUsage.activeWindow ? latestContext : nil })
    }
}

/// The Antigravity page's data at one moment (`DashboardState.antigravityActivity`).
public struct AntigravityActivitySnapshot: Equatable, Sendable {
    /// Nil until the first Antigravity hook arrived; then the current list (may be empty).
    public var sessions: [ClaudeSessionInfo]?
    /// Nil until the first model invocation with token counts.
    public var tokens: ClaudeTokenRate?
    public var today: CodexDay
    public var models: [String: String]
    public var contexts: [String: Double]
    public var latestModel: String?
    /// Context share of the newest invocation in the last 10 minutes, if reported.
    public var latestContext: Double?

    public init(sessions: [ClaudeSessionInfo]? = nil, tokens: ClaudeTokenRate? = nil,
                today: CodexDay = CodexDay(), models: [String: String] = [:],
                contexts: [String: Double] = [:], latestModel: String? = nil,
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
