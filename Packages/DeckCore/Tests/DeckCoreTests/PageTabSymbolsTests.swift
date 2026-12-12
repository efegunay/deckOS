import XCTest
@testable import DeckCore

final class PageTabSymbolsTests: XCTestCase {
    private func page(_ id: String, _ title: String, controls: [ControlLayout] = []) -> PageLayout {
        PageLayout(pageID: id, title: title, controls: controls)
    }

    func testDefaultTabsGetTheirSymbols() {
        let pages = ["ana", "claude", CodexPage.pageID, "audio", "muzik", "main", "apps"]
            .map { page($0, $0) }
        let symbols = PageTabs.tabs(for: pages).map(PageTabSymbols.symbol(for:))
        XCTAssertEqual(symbols, ["house.fill", "sparkles", "speaker.wave.2.fill", "square.grid.2x2.fill"])
    }

    func testGroupPageAloneKeepsItsOwnSymbol() {
        let tabs = PageTabs.tabs(for: [page("muzik", "Music"), page(CodexPage.pageID, "Codex")])
        XCTAssertEqual(tabs.map(PageTabSymbols.symbol(for:)),
                       ["music.note", "chevron.left.forwardslash.chevron.right"])
    }

    func testOtherPagesUseTheirFirstLetter() {
        let tabs = PageTabs.tabs(for: [page("x1", " Meetings"), page("x2", "Ünlü"), page("x3", "")])
        XCTAssertEqual(tabs.map(PageTabSymbols.symbol(for:)), ["m.circle.fill", "square.fill", "square.fill"])
    }

    func testBadgeCountsWaitingNeedsYouRowsOnTheTab() {
        let tile = ControlLayout(controlID: "needs", kind: .key, col: 0, row: 0)
        let sessions = ControlLayout(controlID: "sessions", kind: .key, col: 0, row: 0)
        let layout = Layout(grid: Grid(columns: 5, rows: 3),
                            pages: [page("ana", "Home", controls: [tile]),
                                    page("claude", "Claude", controls: [sessions])],
                            currentPageID: "ana")
        let states: [String: ControlState] = [
            "needs": ControlState(title: "Needs You", subtitle: "2 waiting", rows: [
                TileRow(label: "deckos", status: "waiting", tool: NeedsYou.claudeTool),
                TileRow(label: "mixr", status: "waiting", tool: NeedsYou.codexTool),
                TileRow(label: "site", status: NeedsYou.finishedStatus, tool: NeedsYou.claudeTool),
            ]),
            // A session list row has no tool: it is not counted, also not on another tab.
            "sessions": ControlState(title: "Sessions", rows: [TileRow(label: "deckos", status: "waiting")]),
        ]
        let tabs = PageTabs.tabs(for: layout.pages)
        XCTAssertEqual(tabs.map { PageTabSymbols.badge(for: $0, layout: layout, states: states) }, [2, 0])
    }

    func testOldMacPageDoesNotLookLikeHome() {
        let symbols = PageTabs.tabs(for: [page("ana", "Home"), page("durum", "Mac")]).map(PageTabSymbols.symbol(for:))
        XCTAssertEqual(symbols, ["house.fill", "desktopcomputer"])
    }

    func testBadgeTakesTheLargestTileAndLooksAtEveryPageOfAGroup() {
        let a = ControlLayout(controlID: "a", kind: .key, col: 0, row: 0)
        let b = ControlLayout(controlID: "b", kind: .key, col: 1, row: 0)
        let layout = Layout(grid: Grid(columns: 5, rows: 3),
                            pages: [page("ana", "Home", controls: [a]),
                                    page("claude", "Claude"), page("codex", "Codex", controls: [b])],
                            currentPageID: "ana")
        func waiting(_ n: Int) -> ControlState {
            ControlState(rows: (0..<n).map { TileRow(label: "s\($0)", status: "waiting", tool: NeedsYou.claudeTool) })
        }
        let tabs = PageTabs.tabs(for: layout.pages)
        // Two tiles on one tab: the larger count, not the sum.
        let home = Layout(grid: layout.grid, pages: [page("ana", "Home", controls: [a, b])], currentPageID: "ana")
        XCTAssertEqual(PageTabSymbols.badge(for: PageTabs.tabs(for: home.pages)[0], layout: home,
                                            states: ["a": waiting(2), "b": waiting(3)]), 3)
        // The AI tab's tile is on its second page.
        XCTAssertEqual(tabs.map { PageTabSymbols.badge(for: $0, layout: layout, states: ["b": waiting(1)]) }, [0, 1])
    }
}
