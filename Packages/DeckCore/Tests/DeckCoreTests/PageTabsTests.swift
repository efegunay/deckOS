import XCTest
@testable import DeckCore

/// The remote's tabs: Claude and Codex share one AI tab (protocol.md 7.3 "Tabs").
final class PageTabsTests: XCTestCase {
    private func page(_ id: String, _ title: String, hidden: Bool? = nil) -> PageLayout {
        PageLayout(pageID: id, title: title, controls: [], hidden: hidden)
    }

    func testBothAIPagesShareOneTabAtTheFirstPlace() {
        let pages = [page("ana", "Home"), page("claude", "Claude"), page("durum", "Mac"),
                     page("main", "Deck"), page("codex", "Codex")]
        let tabs = PageTabs.tabs(for: pages)
        XCTAssertEqual(tabs.map(\.id), ["ana", "ai", "durum", "main"])
        XCTAssertEqual(tabs[1].title, "AI")
        XCTAssertEqual(tabs[1].pageIDs, ["claude", "codex"])
        XCTAssertTrue(tabs[1].isAIGroup)
        XCTAssertFalse(tabs[0].isAIGroup)
    }

    func testSwitchOrderIsClaudeThenCodex() {
        let tabs = PageTabs.tabs(for: [page("codex", "Codex"), page("ana", "Home"), page("claude", "Claude")])
        XCTAssertEqual(tabs.map(\.id), ["ai", "ana"])
        XCTAssertEqual(tabs[0].pageIDs, ["claude", "codex"])
    }

    func testOnlyOneToolIsAPlainTab() {
        let claudeOnly = PageTabs.tabs(for: [page("ana", "Home"), page("claude", "Claude")])
        XCTAssertEqual(claudeOnly.map(\.id), ["ana", "claude"])
        XCTAssertEqual(claudeOnly[1].title, "Claude")
        XCTAssertFalse(claudeOnly[1].isAIGroup)

        let codexOnly = PageTabs.tabs(for: [page("codex", "Codex"), page("main", "Deck")])
        XCTAssertEqual(codexOnly.map(\.id), ["codex", "main"])
        XCTAssertEqual(codexOnly[0].title, "Codex")
        XCTAssertTrue(PageTabs.isOnePagePerTab(codexOnly))
    }

    func testHiddenPagesHaveNoTab() {
        let tabs = PageTabs.tabs(for: [page("ana", "Home"), page("menu", "Menu", hidden: true),
                                       page("claude", "Claude"), page("codex", "Codex", hidden: true)])
        XCTAssertEqual(tabs.map(\.id), ["ana", "claude"])
        XCTAssertNil(PageTabs.index(of: "menu", in: tabs))
    }

    func testTapOpensTheRememberedAIPage() {
        let tabs = PageTabs.tabs(for: [page("claude", "Claude"), page("codex", "Codex")])
        XCTAssertEqual(PageTabs.page(for: tabs[0], remembered: nil), "claude")
        XCTAssertEqual(PageTabs.page(for: tabs[0], remembered: "codex"), "codex")
        XCTAssertEqual(PageTabs.page(for: tabs[0], remembered: "ana"), "claude")
    }

    func testSwipeMovesByTabWithoutWrapping() {
        let tabs = PageTabs.tabs(for: [page("ana", "Home"), page("claude", "Claude"),
                                       page("codex", "Codex"), page("main", "Deck")])
        XCTAssertFalse(PageTabs.isOnePagePerTab(tabs))
        XCTAssertEqual(PageTabs.neighbour(of: "ana", direction: .next, in: tabs, remembered: "codex"), "codex")
        XCTAssertEqual(PageTabs.neighbour(of: "claude", direction: .next, in: tabs, remembered: nil), "main")
        XCTAssertEqual(PageTabs.neighbour(of: "codex", direction: .previous, in: tabs, remembered: nil), "ana")
        XCTAssertNil(PageTabs.neighbour(of: "ana", direction: .previous, in: tabs, remembered: nil))
        XCTAssertNil(PageTabs.neighbour(of: "main", direction: .next, in: tabs, remembered: nil))
        XCTAssertNil(PageTabs.neighbour(of: "unknown", direction: .next, in: tabs, remembered: nil))
    }
}
