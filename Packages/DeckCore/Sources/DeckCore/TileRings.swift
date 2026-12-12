import Foundation

/// One ring of an activity rings tile (protocol.md 7.6 `rings`, `claude.rings`): nested rings
/// like the Fitness app's, outermost first. Display only; built by the host from the same
/// data as the single limit tiles (security.md 5.2, 5.17).
public struct TileRing: Codable, Equatable, Sendable {
    /// Short name, e.g. "5-hour"; at most `maxLabel` characters.
    public var label: String
    /// Share used, 0...1.
    public var value: Double
    /// Share of the window that has passed, 0...1 (the pace notch); nil without a window.
    public var mark: Double?
    /// The value as text, e.g. "34%"; at most `maxText` characters.
    public var text: String
    /// One short line, e.g. "Resets 13:10"; at most `maxDetail` characters.
    public var detail: String?
    /// Usage is ahead of pace or full: the remote draws the text in red.
    public var ahead: Bool?

    public static let maxLabel = 16
    public static let maxText = 12
    public static let maxDetail = 40
    /// A tile has at most this many rings; a remote draws no more.
    public static let maxRings = 3

    /// Limits applied here, so a remote clips what it decodes too (protocol.md 7.6).
    public init(label: String, value: Double, mark: Double? = nil, text: String,
                detail: String? = nil, ahead: Bool? = nil) {
        self.label = String(label.prefix(Self.maxLabel))
        self.value = value.isFinite ? min(max(value, 0), 1) : 0
        self.mark = mark.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
        self.text = String(text.prefix(Self.maxText))
        self.detail = detail.map { String($0.prefix(Self.maxDetail)) }
        self.ahead = ahead == true ? true : nil
    }

    private enum CodingKeys: String, CodingKey { case label, value, mark, text, detail, ahead }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(label: try c.decode(String.self, forKey: .label),
                  value: try c.decode(Double.self, forKey: .value),
                  mark: try c.decodeIfPresent(Double.self, forKey: .mark),
                  text: try c.decode(String.self, forKey: .text),
                  detail: try c.decodeIfPresent(String.self, forKey: .detail),
                  ahead: try c.decodeIfPresent(Bool.self, forKey: .ahead))
    }
}

extension DashboardState {
    /// `claude.rings` (protocol.md 7.6): the 5-hour limit, the weekly limit and the active
    /// session's context as nested rings, from the same data as `claude.fiveHour`,
    /// `claude.sevenDay` and `claude.sessions` (security.md 5.2, 5.17). `value`, `mark` and
    /// `subtitle` are what an older remote draws: the 5-hour ring and one line per ring.
    func ringsState(title: String) -> ControlState {
        guard let limits = claudeLimits() else {
            return ControlState(title: title, subtitle: "Waiting for data")
        }
        func limit(_ label: String, _ w: ClaudeRateWindow?, window: Double) -> TileRing {
            guard let w else { return TileRing(label: label, value: 0, text: "0%", detail: "Reset") }
            let tile = limitState(title: label, usedPercent: w.usedPercent, resetsAt: w.resetsAt,
                                  window: window)
            let ahead = w.usedPercent >= 100 || (tile.mark.map { w.usedPercent / 100 > $0 } ?? false)
            return TileRing(label: label, value: w.usedPercent / 100, mark: tile.mark,
                            text: "\(Int(w.usedPercent.rounded()))%", detail: resetText(w.resetsAt, now: now),
                            ahead: ahead)
        }
        let five = limit("5-hour", limits.fiveHour, window: Self.fiveHourWindow)
        let week = limit("Weekly", limits.sevenDay, window: Self.sevenDayWindow)
        let context: TileRing
        if let claude, claude.activeSessions > 0, let pct = claude.contextPercent {
            context = TileRing(label: "Context", value: pct / 100, text: "\(Int(pct.rounded()))%",
                               detail: claude.model)
        } else if let claude, claude.activeSessions > 0 {
            context = TileRing(label: "Context", value: 0, text: "—", detail: "No context data")
        } else {
            context = TileRing(label: "Context", value: 0, text: "—", detail: "No active session")
        }
        let rings = [five, week, context]
        let subtitle = rings.map { "\($0.label) \($0.text)" }.joined(separator: " · ")
        return ControlState(title: title, value: five.value, subtitle: subtitle, mark: five.mark,
                            rings: rings)
    }
}
