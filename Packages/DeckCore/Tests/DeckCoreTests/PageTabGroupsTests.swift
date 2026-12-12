import XCTest
@testable import DeckCore

/// Audio and Deck share tabs like AI (protocol.md 7.3 "Tabs").
final class PageTabGroupsTests: XCTestCase {
    private func page(_ id: String, _ title: String, hidden: Bool? = nil) -> PageLayout {
        PageLayout(pageID: id, title: title, controls: [], hidden: hidden)
    }

    /// Today's default pages become five tabs.
    func testDefaultPagesMakeFiveTabs() {
        let pages = [page("ana", "Home"), page("claude", "Claude"), page("durum", "Mac"), page("muzik", "Music"),
                     page("main", "Deck"), page("apps", "Apps"), page("audio", "Audio"), page("codex", "Codex"),
                     page("appMenu", "Menu", hidden: true)]
        let tabs = PageTabs.tabs(for: pages)
        XCTAssertEqual(tabs.map(\.title), ["Home", "AI", "Mac", "Audio", "Deck"])
        XCTAssertEqual(tabs[3].pageIDs, ["audio", "muzik"], "switch order is the group's")
        XCTAssertEqual(tabs[4].pageIDs, ["main", "apps"])
        XCTAssertTrue(tabs[3].isGroup)
        XCTAssertFalse(tabs[3].isAIGroup)
        XCTAssertFalse(tabs[0].isGroup)
        XCTAssertEqual(PageTabs.group(of: "apps")?.title, "Deck")
        XCTAssertNil(PageTabs.group(of: "ana"))
    }

    func testAGroupPageAloneIsAPlainTab() {
        let tabs = PageTabs.tabs(for: [page("muzik", "Music"), page("apps", "Apps")])
        XCTAssertEqual(tabs.map(\.id), ["muzik", "apps"])
        XCTAssertEqual(tabs.map(\.title), ["Music", "Apps"])
        XCTAssertTrue(PageTabs.isOnePagePerTab(tabs))
    }

    func testSwipeUsesEachTabsRememberedPage() {
        let tabs = PageTabs.tabs(for: [page("ana", "Home"), page("claude", "Claude"), page("codex", "Codex"),
                                       page("audio", "Audio"), page("muzik", "Music")])
        let remembered = ["ai": "codex", "audioGroup": "muzik"]
        XCTAssertEqual(PageTabs.neighbour(of: "ana", direction: .next, in: tabs) { remembered[$0] }, "codex")
        XCTAssertEqual(PageTabs.neighbour(of: "codex", direction: .next, in: tabs) { remembered[$0] }, "muzik")
        XCTAssertEqual(PageTabs.neighbour(of: "audio", direction: .previous, in: tabs) { _ in nil }, "claude")
        XCTAssertNil(PageTabs.neighbour(of: "muzik", direction: .next, in: tabs) { remembered[$0] })
    }

    // A user page with a group's tab ID neither hides the group nor duplicates a tab ID.
    func testPageNamedLikeAGroupKeepsTheGroup() {
        func page(_ id: String) -> PageLayout { PageLayout(pageID: id, title: id, controls: []) }
        let tabs = PageTabs.tabs(for: [page("audioGroup"), page("audio"), page("muzik"), page("ai")])
        XCTAssertEqual(tabs.map(\.id), ["page.audioGroup", "audioGroup", "page.ai"])
        XCTAssertEqual(tabs[1].pageIDs, ["audio", "muzik"])
        XCTAssertEqual(Set(tabs.map(\.id)).count, tabs.count)
    }

    func testRenamedTabIDsDoNotCollideWithOtherPages() {
        func page(_ id: String) -> PageLayout { PageLayout(pageID: id, title: id, controls: []) }
        for order in [["audioGroup", "page.audioGroup"], ["page.audioGroup", "audioGroup"]] {
            let tabs = PageTabs.tabs(for: order.map(page) + [page("audio"), page("muzik")])
            XCTAssertEqual(Set(tabs.map(\.id)).count, tabs.count, "\(order)")
            XCTAssertEqual(tabs.count, 3)
        }
    }
}
