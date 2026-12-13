import Foundation

/// Home's "Needs You" tile (`home.needsYou`, protocol.md 7.6): one list of what waits for you
/// across Claude Code and Codex, from the same hook data as their session lists (security.md 5.4,
/// 5.15). Shows only folder names and states, like those lists; no session id, prompt or path.
public enum NeedsYou {
    /// A turn that ended is listed as finished for this long (seconds).
    public static let finishedWindow: Double = 15 * 60
    /// `TileRow.tool` values.
    public static let claudeTool = "claude"
    public static let codexTool = "codex"
    public static let antigravityTool = "antigravity"
    /// `TileRow.status` of a finished turn; a remote that does not know it draws it like `idle`.
    public static let finishedStatus = "done"
}

extension DashboardState {
    /// Waiting sessions first (longest waiting first), then turns that ended (Claude Code's `Stop`,
    /// Codex's `Stop` or `Interrupt`) in the last
    /// `NeedsYou.finishedWindow` (newest first); at most `ControlState.maxRows` rows. With nothing
    /// to show: "Nothing waiting", no rows.
    func needsYouState(title: String) -> ControlState {
        struct Item { var row: TileRow; var waiting: Bool; var at: Double }
        var items: [Item] = []
        let sources: [(String, String, [ClaudeSessionInfo])] = [
            (NeedsYou.claudeTool, "Claude", sessions ?? []),
            (NeedsYou.codexTool, "Codex", codexActivity?.sessions ?? []),
            (NeedsYou.antigravityTool, "Antigravity", antigravityActivity?.sessions ?? []),
        ]
        for (tool, name, list) in sources {
            for s in list {
                let label = s.folder ?? name
                if s.status == .waiting {
                    items.append(Item(row: TileRow(label: label, status: ClaudeSessionStatus.waiting.rawValue,
                                                   detail: "Waiting · \(Self.duration(now - s.since))", tool: tool),
                                      waiting: true, at: s.since))
                } else if s.status == .idle, let done = s.finishedAt, now >= done,
                          now - done <= NeedsYou.finishedWindow {
                    items.append(Item(row: TileRow(label: label, status: NeedsYou.finishedStatus,
                                                   detail: "Done · \(Self.duration(now - done))", tool: tool),
                                      waiting: false, at: done))
                }
            }
        }
        guard !items.isEmpty else { return ControlState(title: title, subtitle: "Nothing waiting", rows: []) }
        items.sort { a, b in
            if a.waiting != b.waiting { return a.waiting }
            if a.at != b.at { return a.waiting ? a.at < b.at : a.at > b.at }
            return a.row.label < b.row.label
        }
        let waiting = items.filter(\.waiting).count
        let finished = items.count - waiting
        let parts = [waiting > 0 ? "\(waiting) waiting" : nil, finished > 0 ? "\(finished) finished" : nil]
            .compactMap { $0 }
        return ControlState(title: title, subtitle: parts.joined(separator: "\n"),
                            rows: Array(items.prefix(ControlState.maxRows).map(\.row)))
    }
}
