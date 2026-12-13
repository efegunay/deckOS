import Foundation

// The Antigravity page's tiles (protocol.md 7.6, security.md 5.21): `antigravity.rings` from
// `agy usage --json` (and the hooks' context share), plus `antigravity.sessionList`,
// `antigravity.tokenRate` and `antigravity.today` from Antigravity hooks. Display only, like
// the Claude and Codex tiles (K1).

extension DashboardState {
    /// Shown while no Antigravity hook has arrived: the hooks are set up in deckOS on the Mac.
    static let antigravityHooksHint = "Waiting for data\nSet up Antigravity in deckOS on the Mac"

    /// `antigravity.rings`: the 5-hour and weekly Gemini quota windows as nested rings, like
    /// `claude.rings` and `codex.rings`, plus the newest request's context (or the Claude/GPT
    /// quota window when no recent context is present) as a third ring.
    /// `value`, `mark` and `subtitle` are what an older remote draws.
    func antigravityRingsState(title: String) -> ControlState {
        switch antigravity {
        case nil:
            return ControlState(title: title, subtitle: "Waiting for data")
        case .notInstalled:
            return ControlState(title: title, subtitle: "Antigravity CLI not found\nInstall agy CLI on the Mac")
        case .unavailable:
            return ControlState(title: title, subtitle: "Can't read limit\nSign in with agy login")
        case .failed:
            return ControlState(title: title, subtitle: "Antigravity CLI failed\nUpdate agy CLI")
        case .limits(let limits):
            func ring(_ w: AntigravityRateWindow?, label: String, long: Bool) -> TileRing {
                guard let w else { return TileRing(label: label, value: 0, text: "—", detail: "Not on this account") }
                let text = "\(Int(w.usedPercent.rounded()))%"
                guard let resetsAt = w.resetsAt else {
                    return TileRing(label: label, value: w.usedPercent / 100, text: text)
                }
                guard resetsAt > now else { return TileRing(label: label, value: 0, text: "0%", detail: "Reset") }
                let tile = limitState(title: label, usedPercent: w.usedPercent, resetsAt: resetsAt,
                                      window: w.length(long: long))
                let ahead = w.usedPercent >= 100 || (tile.mark.map { w.usedPercent / 100 > $0 } ?? false)
                return TileRing(label: label, value: w.usedPercent / 100, mark: tile.mark, text: text,
                                detail: resetText(resetsAt, now: now), ahead: ahead)
            }
            var rings = [
                ring(limits.primary.short, label: "5-hour", long: false),
                ring(limits.primary.long, label: "Weekly", long: true),
            ]
            if let share = antigravityActivity?.latestContext {
                rings.append(TileRing(label: "Context", value: share, text: "\(Int((share * 100).rounded()))%",
                                      detail: antigravityActivity?.latestModel))
            } else if let third = limits.thirdParty, let w = third.short ?? third.long {
                rings.append(ring(w, label: "Claude/GPT", long: third.short == nil))
            }
            let subtitle = rings.map { "\($0.label) \($0.text)" }.joined(separator: " · ")
            return ControlState(title: title, value: rings[0].value, subtitle: subtitle, mark: rings[0].mark,
                                rings: rings)
        }
    }

    /// `antigravity.sessionList`, `antigravity.tokenRate`, `antigravity.today`.
    func antigravityActivityState(for source: DashboardSource, title: String, rowInfo: Bool) -> ControlState {
        let activity = antigravityActivity
        switch source {
        case .antigravitySessionList:
            guard let activity, let sessions = activity.sessions else {
                return ControlState(title: title, subtitle: Self.antigravityHooksHint)
            }
            return sessionListState(title: title, sessions: sessions, detail: rowInfo ? { s in
                TileRowInfo(started: s.started?.rounded(), active: s.lastSeen.rounded(),
                            model: activity.models[s.sessionID],
                            context: activity.contexts[s.sessionID].map { ($0 * 1000).rounded() / 1000 },
                            tokensIn: s.tokens?.input, tokensCached: s.tokens?.cached, tokensOut: s.tokens?.output)
            } : nil)
        case .antigravityTokenRate:
            guard let tokens = activity?.tokens else {
                return ControlState(title: title, subtitle: activity?.sessions == nil ? Self.antigravityHooksHint
                                    : "Waiting for data")
            }
            return Self.tokenRateState(title: title, tokens: tokens)
        case .antigravityToday:
            guard let activity, activity.sessions != nil else {
                return ControlState(title: title, subtitle: Self.antigravityHooksHint)
            }
            let turns = activity.today.turns
            return ControlState(title: title, subtitle: "\(Self.count(activity.today.tokens))\n"
                                + "tokens · \(turns) turn\(turns == 1 ? "" : "s")")
        default:
            return ControlState(title: title, subtitle: "No data")
        }
    }
}
