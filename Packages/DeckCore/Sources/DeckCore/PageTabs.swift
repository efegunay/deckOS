import Foundation

/// The remote's tabs (protocol.md 7.3 "Tabs"): one per page that is not hidden, except the Claude
/// and Codex pages, which share one "AI" tab with a "Claude | Codex" switch when both are there.
/// Worked out by the remote from the layout alone: nothing on the wire changes, and a tab only asks
/// the Mac for one of its pages (`page.request { "pageID" }`), so the host still decides (K1).
public struct PageTab: Equatable, Sendable {
    /// `PageTabs.aiTabID` for the AI tab, otherwise the page's own ID.
    public var id: String
    /// "AI" for the AI tab with both pages, otherwise the page's title.
    public var title: String
    /// The tab's pages in layout order: one, or the Claude and Codex pages.
    public var pageIDs: [String]

    public init(id: String, title: String, pageIDs: [String]) {
        self.id = id
        self.title = title
        self.pageIDs = pageIDs
    }

    /// True for the AI tab holding both the Claude and the Codex page (draws the switch).
    public var isAIGroup: Bool { id == PageTabs.aiTabID && pageIDs.count > 1 }
}

public enum PageTabs {
    /// The ID of the tab that holds both AI pages.
    public static let aiTabID = "ai"
    /// The pages the AI tab groups, in switch order: Claude (DefaultConfig) and Codex (`CodexPage`).
    public static let aiPageIDs = ["claude", CodexPage.pageID]

    /// The tabs for `pages`: hidden (menu) pages get none (protocol.md 7.5). When both AI pages are
    /// visible they become one tab at the place of the first of them; with only one, it is a
    /// normal tab under its own title.
    public static func tabs(for pages: [PageLayout]) -> [PageTab] {
        let visible = pages.filter { $0.hidden != true }
        let ai = visible.filter { aiPageIDs.contains($0.pageID) }
        // The switch order is Claude, then Codex, whatever the order in config.json.
        let aiIDs = aiPageIDs.filter { id in ai.contains { $0.pageID == id } }
        var tabs: [PageTab] = []
        for page in visible {
            if aiIDs.count > 1, aiIDs.contains(page.pageID) {
                guard !tabs.contains(where: { $0.id == aiTabID }) else { continue }
                tabs.append(PageTab(id: aiTabID, title: "AI", pageIDs: aiIDs))
            } else {
                tabs.append(PageTab(id: page.pageID, title: page.title, pageIDs: [page.pageID]))
            }
        }
        return tabs
    }

    /// The index of the tab that holds `pageID`, nil for a hidden page or an unknown one.
    public static func index(of pageID: String, in tabs: [PageTab]) -> Int? {
        tabs.firstIndex { $0.pageIDs.contains(pageID) }
    }

    /// The page a tap on `tab` asks for: the remembered AI page when the tab holds it, else its
    /// first page.
    public static func page(for tab: PageTab, remembered: String?) -> String {
        if let remembered, tab.pageIDs.contains(remembered) { return remembered }
        return tab.pageIDs[0]
    }

    /// The page a swipe asks for from `currentPageID`: the next or previous tab's page, nil at the
    /// ends (no wrap, like the host's `next`/`previous`) and on a page without a tab (a menu, where
    /// the host ignores swipes anyway).
    public static func neighbour(of currentPageID: String, direction: PageDirection, in tabs: [PageTab],
                                 remembered: String?) -> String? {
        guard let i = index(of: currentPageID, in: tabs) else { return nil }
        let j = direction == .next ? i + 1 : i - 1
        guard tabs.indices.contains(j) else { return nil }
        return page(for: tabs[j], remembered: remembered)
    }

    /// True when every tab is a single page, so a swipe can stay the host's own `next`/`previous`.
    public static func isOnePagePerTab(_ tabs: [PageTab]) -> Bool {
        tabs.allSatisfy { $0.pageIDs.count == 1 }
    }
}
