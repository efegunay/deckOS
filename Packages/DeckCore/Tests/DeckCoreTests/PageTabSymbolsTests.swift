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
}
