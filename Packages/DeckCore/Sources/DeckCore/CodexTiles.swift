import Foundation

// The Codex page's tiles (protocol.md 7.6, security.md 5.15): `codex.rings` from the app-server's
// limits (and the hooks' context share), `codex.sessionList`, `codex.tokenRate` and `codex.today`
// from Codex hooks. Display only, like the Claude tiles (K1).

extension DashboardState {
    /// Shown while no Codex hook has arrived: the hooks are set up in deckOS on the Mac.
    static let codexHooksHint = "Waiting for data\nSet up Codex in deckOS on the Mac"

    /// `codex.rings`: the shorter and the longer limit window as nested rings, like `claude.rings`,
    /// and the newest model request's context as a third ring when Codex gives its window.
    /// `value`, `mark` and `subtitle` are what an older remote draws.
    func codexRingsState(title: String) -> ControlState {
        guard case .limits(let limits) = codex else {
            // Not found, not signed in with ChatGPT, did not start, or waiting: as the limit tiles.
            return codexState(long: false, title: title)
        }
        func ring(_ w: CodexRateWindow?, long: Bool) -> TileRing {
            limitRing(w, label: Self.windowLabel(w, long: long), long: long)
        }
        var rings = [ring(limits.short, long: false), ring(limits.long, long: true)]
        if let share = codexActivity?.latestContext {
            rings.append(TileRing(label: "Context", value: share, text: "\(Int((share * 100).rounded()))%",
                                  detail: codexActivity?.latestModel))
        }
        let subtitle = rings.map { "\($0.label) \($0.text)" }.joined(separator: " · ")
        return ControlState(title: title, value: rings[0].value, subtitle: subtitle, mark: rings[0].mark,
                            rings: rings)
    }

    /// One limit window as a ring of `codex.rings` or `antigravity.rings`.
    func limitRing(_ w: CodexRateWindow?, label: String, long: Bool) -> TileRing {
        guard let w else { return TileRing(label: label, value: 0, text: "—", detail: "Not on this account") }
        let text = "\(Int(w.usedPercent.rounded()))%"
        guard let resetsAt = w.resetsAt else { return TileRing(label: label, value: w.usedPercent / 100, text: text) }
        guard resetsAt > now else { return TileRing(label: label, value: 0, text: "0%", detail: "Reset") }
        let tile = limitState(title: label, usedPercent: w.usedPercent, resetsAt: resetsAt,
                              window: w.length(long: long))
        let ahead = w.usedPercent >= 100 || (tile.mark.map { w.usedPercent / 100 > $0 } ?? false)
        return TileRing(label: label, value: w.usedPercent / 100, mark: tile.mark, text: text,
                        detail: resetText(resetsAt, now: now), ahead: ahead)
    }

    /// "5-hour", "Weekly", or the window's own length ("3-hour", "30-day").
    static func windowLabel(_ w: CodexRateWindow?, long: Bool) -> String {
        guard let minutes = w?.windowMinutes else { return long ? "Weekly" : "5-hour" }
        if minutes == 7 * 24 * 60 { return "Weekly" }
        if minutes % (24 * 60) == 0 { return "\(minutes / (24 * 60))-day" }
        if minutes % 60 == 0 { return "\(minutes / 60)-hour" }
        return "\(minutes)-min"
    }

    /// `codex.sessionList`, `codex.tokenRate`, `codex.today`.
    func codexActivityState(for source: DashboardSource, title: String, rowInfo: Bool) -> ControlState {
        agentActivityState(codexActivity, for: source, list: .codexSessionList, rate: .codexTokenRate,
                           today: .codexToday, hint: Self.codexHooksHint, turn: "prompt", title: title,
                           rowInfo: rowInfo)
    }

    /// The session list, token rate and today tiles of an agent's hooks (Codex, Antigravity);
    /// `turn` is what `today` counts ("prompt", "turn").
    func agentActivityState(_ activity: CodexActivitySnapshot?, for source: DashboardSource,
                            list: DashboardSource, rate: DashboardSource, today: DashboardSource,
                            hint: String, turn: String, title: String, rowInfo: Bool) -> ControlState {
        switch source {
        case list:
            guard let activity, let sessions = activity.sessions else {
                return ControlState(title: title, subtitle: hint)
            }
            return sessionListState(title: title, sessions: sessions, detail: rowInfo ? { s in
                TileRowInfo(started: s.started?.rounded(), active: s.lastSeen.rounded(),
                            model: activity.models[s.sessionID],
                            context: activity.contexts[s.sessionID].map { ($0 * 1000).rounded() / 1000 },
                            tokensIn: s.tokens?.input, tokensCached: s.tokens?.cached, tokensOut: s.tokens?.output)
            } : nil)
        case rate:
            guard let tokens = activity?.tokens else {
                return ControlState(title: title, subtitle: activity?.sessions == nil ? hint : "Waiting for data")
            }
            return Self.tokenRateState(title: title, tokens: tokens)
        case today:
            guard let activity, activity.sessions != nil else {
                return ControlState(title: title, subtitle: hint)
            }
            let turns = activity.today.turns
            return ControlState(title: title, subtitle: "\(Self.count(activity.today.tokens))\n"
                                + "tokens · \(turns) \(turn)\(turns == 1 ? "" : "s")")
        default:
            return ControlState(title: title, subtitle: "No data")
        }
    }
}
