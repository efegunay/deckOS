import Foundation

/// The remote's tabs (protocol.md 7.3 "Tabs"): one per page that is not hidden, except pages of a
/// known group, which share one tab with a switch at the top when two or more of them are there:
/// "AI" (Claude | Codex), "Audio" (the Mixr page | Music) and "Deck" (the Deck | Apps).
/// Worked out by the remote from the layout alone: nothing on the wire changes, and a tab only asks
/// the Mac for one of its pages (`page.request { "pageID" }`), so the host still decides (K1).
public struct PageTab: Equatable, Sendable {
    /// The group's ID (`PageTabs.aiTabID`, …) for a group tab, otherwise the page's own ID.
    public var id: String
    /// The group's title ("AI", "Audio", "Deck") for a group tab, otherwise the page's title.
    public var title: String
    /// The tab's pages: one, or a group's pages in its switch order.
    public var pageIDs: [String]

    public init(id: String, title: String, pageIDs: [String]) {
        self.id = id
        self.title = title
        self.pageIDs = pageIDs
    }

    /// True for the AI tab holding both the Claude and the Codex page (draws the switch).
    public var isAIGroup: Bool { id == PageTabs.aiTabID && pageIDs.count > 1 }
    /// True for any tab holding more than one page (draws the switch).
    public var isGroup: Bool { pageIDs.count > 1 }
}

/// Pages that share one tab (protocol.md 7.3 "Tabs"), by `pageID`, in switch order.
public struct PageTabGroup: Equatable, Sendable {
    public var id: String
    public var title: String
    public var pageIDs: [String]
}

public enum PageTabs {
    /// The ID of the tab that holds both AI pages.
    public static let aiTabID = "ai"
    /// The pages the AI tab groups, in switch order: Claude (DefaultConfig), Codex (`CodexPage`)
    /// and Antigravity (`AntigravityPage`).
    public static let aiPageIDs = ["claude", CodexPage.pageID, AntigravityPage.pageID]

    /// The groups, by the default pages' IDs (DefaultConfig): AI, Audio (the Mixr page `audio` and
    /// the Music page `muzik`) and Deck (`main` and the Apps page `apps`).
    public static let groups: [PageTabGroup] = [
        PageTabGroup(id: aiTabID, title: "AI", pageIDs: aiPageIDs),
        PageTabGroup(id: "audioGroup", title: "Audio", pageIDs: ["audio", "muzik"]),
        PageTabGroup(id: "deckGroup", title: "Deck", pageIDs: ["main", "apps"]),
    ]

    /// The group a page belongs to, nil for any other page.
    public static func group(of pageID: String) -> PageTabGroup? {
        groups.first { $0.pageIDs.contains(pageID) }
    }

    /// The tabs for `pages`: hidden (menu) pages get none (protocol.md 7.5). When two or more pages
    /// of a group are visible they become one tab at the place of the first of them; a group page
    /// alone is a normal tab under its own title.
    public static func tabs(for pages: [PageLayout]) -> [PageTab] {
        let visible = pages.filter { $0.hidden != true }
        let ids = Set(visible.map(\.pageID))
        var tabs: [PageTab] = []
        var shownGroups: Set<String> = []
        let groupIDs = Set(groups.map(\.id))
        var usedIDs: Set<String> = []
        for page in visible {
            if let group = group(of: page.pageID) {
                // The switch order is the group's, whatever the order in config.json.
                let present = group.pageIDs.filter { ids.contains($0) }
                if present.count > 1 {
                    if shownGroups.insert(group.id).inserted {
                        tabs.append(PageTab(id: group.id, title: group.title, pageIDs: present))
                    }
                    continue
                }
            }
            // A page whose ID is a group's tab ID ("audioGroup") or an ID already given gets
            // "page." in front until it is unique, so tab IDs stay unique and the group still shows.
            var id = page.pageID
            while groupIDs.contains(id) || usedIDs.contains(id) { id = "page." + id }
            usedIDs.insert(id)
            tabs.append(PageTab(id: id, title: page.title, pageIDs: [page.pageID]))
        }
        return tabs
    }

    /// The index of the tab that holds `pageID`, nil for a hidden page or an unknown one.
    public static func index(of pageID: String, in tabs: [PageTab]) -> Int? {
        tabs.firstIndex { $0.pageIDs.contains(pageID) }
    }

    /// The page a tap on `tab` asks for: the remembered page when the tab holds it, else its first
    /// page.
    public static func page(for tab: PageTab, remembered: String?) -> String {
        if let remembered, tab.pageIDs.contains(remembered) { return remembered }
        return tab.pageIDs[0]
    }

    /// The page a swipe asks for from `currentPageID`: the next or previous tab's page, nil at the
    /// ends (no wrap, like the host's `next`/`previous`) and on a page without a tab (a menu, where
    /// the host ignores swipes anyway).
    public static func neighbour(of currentPageID: String, direction: PageDirection, in tabs: [PageTab],
                                 remembered: String?) -> String? {
        neighbour(of: currentPageID, direction: direction, in: tabs) { _ in remembered }
    }

    /// The same with the page remembered per tab (`remembered(tab.id)`).
    public static func neighbour(of currentPageID: String, direction: PageDirection, in tabs: [PageTab],
                                 remembered: (String) -> String?) -> String? {
        guard let i = index(of: currentPageID, in: tabs) else { return nil }
        let j = direction == .next ? i + 1 : i - 1
        guard tabs.indices.contains(j) else { return nil }
        return page(for: tabs[j], remembered: remembered(tabs[j].id))
    }

    /// Whether moving from page `from` to page `to` goes forward in the tab bar's order, for the
    /// slide direction: by tab, so a group tab ("AI" with Codex last in config.json) slides the way
    /// the tabs are drawn. Inside one tab, by the group's switch order. Nil when either page has no tab.
    public static func isForward(from: String, to: String, in tabs: [PageTab]) -> Bool? {
        guard let i = index(of: from, in: tabs), let j = index(of: to, in: tabs) else { return nil }
        if i != j { return j > i }
        let pages = tabs[i].pageIDs
        guard let a = pages.firstIndex(of: from), let b = pages.firstIndex(of: to), a != b else { return nil }
        return b > a
    }

    /// True when every tab is a single page, so a swipe can stay the host's own `next`/`previous`.
    public static func isOnePagePerTab(_ tabs: [PageTab]) -> Bool {
        tabs.allSatisfy { $0.pageIDs.count == 1 }
    }
}
