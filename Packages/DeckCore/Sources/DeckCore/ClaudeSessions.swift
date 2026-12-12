import Foundation

// Claude Code session list (protocol.md 7.6, security.md 5.4): Claude Code's command hooks run
// `deckos-claude-hook`, which posts four fields to DeckHost's local listener; the host keeps per-session state and shows it on a
// `claude.sessionList` tile. Only the session id, event name, notification type and the last
// path component of `cwd` are read; prompts, commands, tool input and transcripts are ignored.

/// One hook call, reduced to what the session list needs.
public struct ClaudeHookEvent: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case sessionStart = "SessionStart"
        case userPromptSubmit = "UserPromptSubmit"
        case preToolUse = "PreToolUse"
        case postToolUse = "PostToolUse"
        case notification = "Notification"
        case stop = "Stop"
        case sessionEnd = "SessionEnd"
    }

    public var sessionID: String
    public var kind: Kind
    /// Folder name of `cwd` (never the whole path), cleaned and short.
    public var folder: String?
    /// `notification_type` of a Notification hook.
    public var notificationType: String?
    /// When the hook script started (Unix seconds, whole), i.e. when Claude Code ran the hook;
    /// nil from a script installed before this field (security.md 5.4). Untrusted: the tracker
    /// clamps it to the last minute.
    public var time: Double?

    public static let maxFolderLength = 32

    public init(sessionID: String, kind: Kind, folder: String? = nil, notificationType: String? = nil,
                time: Double? = nil) {
        self.sessionID = sessionID
        self.kind = kind
        self.folder = folder
        self.notificationType = notificationType
        self.time = time
    }

    /// Nil for a body that is not JSON, has no valid session id, or an event we do not use.
    /// Fields of the wrong type are ignored (the body is untrusted: any local process can post).
    public static func parse(_ data: Data) -> ClaudeHookEvent? {
        guard data.count <= LocalHTTP.maxBodyBytes,
              let raw = try? JSONDecoder().decode(RawHook.self, from: data),
              let id = raw.session_id?.value, isValidSessionID(id),
              let name = raw.hook_event_name?.value, let kind = Kind(rawValue: name) else { return nil }
        let folder = raw.cwd?.value.flatMap { cwd -> String? in
            let last = cwd.split(separator: "/").last.map(String.init) ?? ""
            return clean(last)
        }
        let type = raw.notification_type?.value.flatMap { $0.count <= 64 ? $0 : nil }
        let time = raw.time?.value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        return ClaudeHookEvent(sessionID: id, kind: kind, folder: folder, notificationType: type, time: time)
    }

    /// Same rule as the statusline bridge's file names: [A-Za-z0-9-], 1...64.
    static func isValidSessionID(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && s.unicodeScalars.allSatisfy {
            ($0 >= "a" && $0 <= "z") || ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") || $0 == "-"
        }
    }

    static func clean(_ s: String) -> String? {
        let printable = String(String.UnicodeScalarView(s.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
        }))
        let trimmed = printable.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxFolderLength))
    }
}

private struct RawHook: Decodable {
    var session_id: Lossy<String>?
    var hook_event_name: Lossy<String>?
    var cwd: Lossy<String>?
    var notification_type: Lossy<String>?
    var time: Lossy<Double>?
}

/// What a session is doing, as the hooks tell it.
public enum ClaudeSessionStatus: String, Codable, Sendable {
    /// A prompt is being answered or a tool runs.
    case running
    /// Claude Code waits for the user: a permission prompt or a question.
    case waiting
    /// The turn ended; the session waits for a new prompt.
    case idle
}

public struct ClaudeSessionInfo: Equatable, Sendable {
    public var sessionID: String
    public var folder: String?
    public var status: ClaudeSessionStatus
    /// When `status` last changed (Unix seconds).
    public var since: Double
    /// When any hook of this session last arrived.
    public var lastSeen: Double
    /// When DeckHost got this session's first hook (session detail, security.md 5.4); a
    /// session seen before a DeckHost restart starts again then.
    public var started: Double?
    /// Tokens since DeckHost first saw this session, from OTLP (security.md 5.3); nil until a
    /// token point of this session arrived. Kept on the Mac with the session id.
    public var tokens: ClaudeSessionTokens?
    /// When a turn of this session last ended (`Stop` after it ran), nil once it runs again: the
    /// Home "Needs You" tile lists it as finished for a while (protocol.md 7.6 `home.needsYou`).
    public var finishedAt: Double? = nil
}

/// Session states from hook events. Sessions with no hook for `staleAfter` are dropped (a
/// closed terminal sends no SessionEnd); at most `maxSessions` are kept.
public struct ClaudeSessionTracker: Equatable, Sendable {
    public static let maxSessions = 32
    public static let staleAfter: Double = 2 * 3_600
    /// `PreToolUse`/`PostToolUse` hooks run async (security.md 5.4), so one can arrive after the
    /// `Stop`, permission `Notification` or `SessionEnd` that followed it. Events with a hook
    /// `time` are ordered by it (below). Without one (a script from before that field), a tool
    /// event within this window after a session left `running` or ended is taken as late.
    public static let lateToolEventWindow: Double = 1
    /// A hook `time` is trusted at most this far back (curl in the script stops after 2 s).
    public static let maxHookDelay: Double = 60
    /// Ended sessions remembered so a late tool event cannot bring them back.
    public static let maxEnded = 2 * maxSessions

    public private(set) var sessions: [String: ClaudeSessionInfo] = [:]
    /// True once any hook arrived, so the tile can tell "no data yet" from "no sessions".
    public private(set) var hasData = false
    /// Ended sessions (security.md 5.4): when DeckHost got the `SessionEnd`, and whether it
    /// carried a hook `time`. Kept for `staleAfter`, at most `maxEnded`.
    private var ended: [String: Ended] = [:]
    /// Hook `time` (clamped) of the non-tool event that last set each session's status, so a
    /// tool event that Claude Code ran before it is known to be late, however late it arrives.
    private var statusHookTime: [String: Double] = [:]

    private struct Ended: Equatable, Sendable { var at: Double; var timed: Bool }

    public init() {}

    public mutating func apply(_ e: ClaudeHookEvent, at now: Double) {
        hasData = true
        prune(now: now)
        ended = ended.filter { now >= $0.value.at && now - $0.value.at <= Self.staleAfter }
        let toolEvent = e.kind == .preToolUse || e.kind == .postToolUse
        // Claude Code runs every hook of a session in order; only the async tool hooks can reach
        // DeckHost out of order. The hook's own time orders them (whole seconds: a tool event in
        // the same second as the Stop/Notification counts as before it).
        let hookTime = e.time.map { min(max($0, now - Self.maxHookDelay), now) }
        // A tool event older than that (Mac slept between `date` and `curl`) is taken as late
        // rather than moved forward to a minute ago, where it could look newer than a Stop.
        let tooOld = toolEvent && (e.time.map { $0 < now - Self.maxHookDelay } ?? false)
        if e.kind == .sessionEnd {
            sessions[e.sessionID] = nil
            statusHookTime[e.sessionID] = nil
            if ended[e.sessionID] == nil, ended.count >= Self.maxEnded,
               let oldest = ended.min(by: { $0.value.at < $1.value.at })?.key {
                ended[oldest] = nil
            }
            ended[e.sessionID] = Ended(at: now, timed: hookTime != nil)
            return
        }
        if let end = ended[e.sessionID] {
            if toolEvent {
                // A session that ended gets new events only after a SessionStart (resume) or a
                // prompt, both synchronous. With hook times no tool event brings it back; with
                // an old script only within the window, as before.
                if end.timed || hookTime != nil || now - end.at < Self.lateToolEventWindow { return }
            }
            ended[e.sessionID] = nil
        }
        let new: ClaudeSessionStatus?
        switch e.kind {
        case .sessionStart, .stop: new = .idle
        case .userPromptSubmit, .preToolUse, .postToolUse: new = .running
        case .notification:
            switch e.notificationType {
            case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
                new = .waiting
            case "idle_prompt": new = .idle
            default: new = nil
            }
        case .sessionEnd: new = nil
        }
        if var s = sessions[e.sessionID] {
            var late = false
            if toolEvent, s.status != .running {
                if tooOld {
                    late = true
                } else if let hookTime, let boundary = statusHookTime[e.sessionID] {
                    late = hookTime <= boundary
                } else {
                    late = now >= s.since && now - s.since < Self.lateToolEventWindow
                }
            }
            if let new, new != s.status, !late {
                // A turn ended: Stop after the session ran or waited (not a fresh SessionStart).
                if e.kind == .stop, new == .idle { s.finishedAt = now }
                if new == .running { s.finishedAt = nil }
                s.status = new
                s.since = now
                if !toolEvent { statusHookTime[e.sessionID] = hookTime }
            }
            if let folder = e.folder { s.folder = folder }
            s.lastSeen = now
            sessions[e.sessionID] = s
        } else {
            guard sessions.count < Self.maxSessions else { return }
            if !toolEvent { statusHookTime[e.sessionID] = hookTime }
            sessions[e.sessionID] = ClaudeSessionInfo(sessionID: e.sessionID, folder: e.folder,
                                                      status: new ?? .idle, since: now, lastSeen: now,
                                                      started: now)
        }
    }

    /// Adds token points to the sessions they belong to (security.md 5.3, 5.4). Points of a
    /// session not in the list are dropped: totals exist only for listed sessions and go with
    /// them (SessionEnd, stale, never added because the list was full).
    public mutating func record(_ points: [ClaudeTokenPoint], at now: Double) {
        prune(now: now)
        for p in points {
            guard let id = p.sessionID, sessions[id] != nil else { continue }
            var tokens = sessions[id]?.tokens ?? ClaudeSessionTokens()
            tokens.add(p)
            sessions[id]?.tokens = tokens
        }
    }

    public mutating func prune(now: Double) {
        sessions = sessions.filter { now - $0.value.lastSeen <= Self.staleAfter }
        statusHookTime = statusHookTime.filter { sessions[$0.key] != nil }
    }

    /// Waiting first, then running, then idle; within each, the longest in that state first.
    public func list(now: Double) -> [ClaudeSessionInfo] {
        let order: [ClaudeSessionStatus: Int] = [.waiting: 0, .running: 1, .idle: 2]
        return sessions.values
            .filter { now - $0.lastSeen <= Self.staleAfter }
            .sorted { a, b in
                if a.status != b.status { return order[a.status]! < order[b.status]! }
                if a.since != b.since { return a.since < b.since }
                return a.sessionID < b.sessionID
            }
    }
}
