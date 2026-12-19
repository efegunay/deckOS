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
            var rings = [
                limitRing(limits.primary.short, label: "5-hour", long: false),
                limitRing(limits.primary.long, label: "Weekly", long: true),
            ]
            if let share = antigravityActivity?.latestContext {
                rings.append(TileRing(label: "Context", value: share, text: "\(Int((share * 100).rounded()))%",
                                      detail: antigravityActivity?.latestModel))
            } else if let third = limits.thirdParty, let w = third.short ?? third.long {
                rings.append(limitRing(w, label: "Claude/GPT", long: third.short == nil))
            }
            let subtitle = rings.map { "\($0.label) \($0.text)" }.joined(separator: " · ")
            return ControlState(title: title, value: rings[0].value, subtitle: subtitle, mark: rings[0].mark,
                                rings: rings)
        }
    }

    /// `antigravity.sessionList`, `antigravity.tokenRate`, `antigravity.today`.
    func antigravityActivityState(for source: DashboardSource, title: String, rowInfo: Bool) -> ControlState {
        agentActivityState(antigravityActivity, for: source, list: .antigravitySessionList,
                           rate: .antigravityTokenRate, today: .antigravityToday,
                           hint: Self.antigravityHooksHint, turn: "turn", title: title, rowInfo: rowInfo)
    }
}
