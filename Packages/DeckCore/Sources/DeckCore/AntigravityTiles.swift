import Foundation

// The Antigravity page's tiles (protocol.md 7.6, security.md 5.21): `antigravity.tokenRate`,
// `antigravity.sessionList` and `antigravity.today` from Antigravity hooks. Display only, like
// the Codex tiles (K1).

extension DashboardState {
    /// Shown while no Antigravity hook has arrived: the hooks are set up in deckOS on the Mac.
    static let antigravityHooksHint = "Waiting for data\nSet up Antigravity in deckOS on the Mac"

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
