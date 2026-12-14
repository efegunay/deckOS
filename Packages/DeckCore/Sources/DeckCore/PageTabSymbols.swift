import Foundation

/// The iPhone's icon-only tab bar (protocol.md 7.3 "Tabs"): an SF Symbol per tab and the Home
/// tab's badge. Worked out by the remote from the layout and the states it already has; nothing on
/// the wire changes and a tap still only asks the Mac for a page (K1).
public enum PageTabSymbols {
    /// Symbols for the default pages and groups (DefaultConfig, `PageTabs.groups`), filled as the
    /// HIG prefers in a tab bar.
    static let known: [String: String] = [
        "ana": "house.fill",
        "durum": "desktopcomputer",
        PageTabs.aiTabID: "sparkles",
        "claude": "sparkles",
        CodexPage.pageID: "chevron.left.forwardslash.chevron.right",
        AntigravityPage.pageID: "atom",
        "audioGroup": "speaker.wave.2.fill",
        "audio": "slider.vertical.3",
        "muzik": "music.note",
        "deckGroup": "square.grid.2x2.fill",
        "main": "square.grid.2x2.fill",
        "apps": "square.grid.3x3.fill",
    ]

    /// The symbol for `tab`: a known group or page, else the first letter of its title in a filled
    /// circle ("m.circle.fill", a symbol for every letter a-z), else a filled square.
    public static func symbol(for tab: PageTab) -> String {
        if let symbol = known[tab.id] ?? (tab.pageIDs.count == 1 ? known[tab.pageIDs[0]] : nil) {
            return symbol
        }
        let letter = tab.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .unicodeScalars.first
        if let letter, ("a"..."z").contains(letter) { return "\(letter).circle.fill" }
        return "square.fill"
    }

    /// The tab's red badge: how many sessions wait for you in a "Needs You" tile on its pages
    /// (`home.needsYou`, protocol.md 7.6; the rows that name a tool), the largest of its tiles so
    /// two tiles do not count twice. 0: no badge. At most `ControlState.maxRows`, like the tile.
    public static func badge(for tab: PageTab, layout: Layout, states: [String: ControlState]) -> Int {
        var count = 0
        for page in layout.pages where tab.pageIDs.contains(page.pageID) {
            for control in page.controls {
                let rows = states[control.controlID]?.rows ?? []
                let waiting = rows.filter {
                    $0.tool != nil && $0.status == ClaudeSessionStatus.waiting.rawValue
                }.count
                count = max(count, waiting)
            }
        }
        return count
    }
}
