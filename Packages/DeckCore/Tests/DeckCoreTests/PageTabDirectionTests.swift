import XCTest
@testable import DeckCore

final class PageTabDirectionTests: XCTestCase {
    /// Codex last in config.json, as the host adds it: the AI tab is still second.
    private let tabs = PageTabs.tabs(for: ["ana", "claude", "audio", "muzik", "main", "apps", "x", "codex"]
        .map { PageLayout(pageID: $0, title: $0, controls: []) })

    func testGroupedPageSlidesByTabOrderNotConfigOrder() {
        // Codex → Audio: forward in the tab bar although Audio comes first in the file.
        XCTAssertEqual(PageTabs.isForward(from: "codex", to: "audio", in: tabs), true)
        XCTAssertEqual(PageTabs.isForward(from: "codex", to: "ana", in: tabs), false)
        XCTAssertEqual(PageTabs.isForward(from: "x", to: "codex", in: tabs), false)
        XCTAssertEqual(PageTabs.isForward(from: "apps", to: "x", in: tabs), true)
    }

    func testInsideOneTabUsesTheSwitchOrder() {
        XCTAssertEqual(PageTabs.isForward(from: "claude", to: "codex", in: tabs), true)
        XCTAssertEqual(PageTabs.isForward(from: "muzik", to: "audio", in: tabs), false)
    }

    func testPageWithoutTabHasNoDirection() {
        XCTAssertNil(PageTabs.isForward(from: "menu", to: "ana", in: tabs))
        XCTAssertNil(PageTabs.isForward(from: "ana", to: "ana", in: tabs))
    }
}
