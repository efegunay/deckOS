import XCTest
@testable import DeckCore

/// Layout update 4 (config.md "Layouts after an update"): the default Claude page has a Write key
/// (`claude.compose`, security.md 5.16 "Typed text"), and an untouched version 3 Claude page gets it.
final class ClaudeWriteKeyTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func testDefaultClaudePageHasTheWriteKey() throws {
        let page = try XCTUnwrap(HostConfig.defaultConfig.pages.first { $0.pageID == "claude" })
        let key = try XCTUnwrap(page.controls.first { $0.controlID == "claudeYaz" })
        XCTAssertEqual(key.action, .claudeCompose)
        XCTAssertEqual(key.title, "Write")
        XCTAssertEqual(key.kind, .key)
        XCTAssertEqual(page.layouts[.padPortrait]?["claudeYaz"], .at(GridSlot(col: 2, row: 4)))
        XCTAssertEqual(page.layouts[.phonePortrait]?["claudeYaz"], .at(GridSlot(col: 0, row: 3, colSpan: 2)))
        XCTAssertNoThrow(try HostConfig.defaultConfig.validate(grid: grid))
    }

    func testUntouchedVersion3ClaudePageGetsTheKey() throws {
        var old = HostConfig.defaultConfig
        let i = try XCTUnwrap(old.pages.firstIndex { $0.pageID == "claude" })
        old.pages[i] = DashboardLayouts.claudePageV3
        old.layoutVersion = 3
        XCTAssertNoThrow(try old.validate(grid: grid))
        let (updated, added) = old.addingMissingLayouts(grid: grid)
        XCTAssertEqual(added, ["claude: Write key"])
        XCTAssertEqual(updated.pages, HostConfig.defaultConfig.pages)
        XCTAssertEqual(updated.layoutVersion, HostConfig.currentLayoutVersion)
        XCTAssertEqual(updated.addingMissingLayouts(grid: grid).config, updated)
    }

    // The page version 3 wrote (the example file before this update), read back from JSON.
    func testVersion3PageFromJSONMatches() throws {
        let json = #"""
        {"pageID":"claude","title":"Claude","controls":[
          {"controlID":"claudeHalkalar","kind":"key","col":0,"row":0,"show":"claude.rings","colSpan":2,"rowSpan":2},
          {"controlID":"claudeOturumlar","kind":"key","col":2,"row":0,"show":"claude.sessionList","colSpan":3,
           "rowSpan":2},
          {"controlID":"claudeToken","kind":"key","col":0,"row":2,"show":"claude.tokenRate","colSpan":2},
          {"controlID":"claudeMacDisi","kind":"key","col":2,"row":2,"show":"claude.offMac","colSpan":2},
          {"controlID":"claudeYeni","kind":"key","col":4,"row":2,"title":"New Session",
           "action":{"type":"claude.newSession"}}],
         "layouts":{
          "padPortrait":{"claudeHalkalar":{"col":0,"row":0,"colSpan":3,"rowSpan":2},
            "claudeOturumlar":{"col":0,"row":2,"colSpan":3},"claudeToken":{"col":0,"row":3,"colSpan":2},
            "claudeYeni":{"col":2,"row":3},"claudeMacDisi":{"col":0,"row":4,"colSpan":3}},
          "phonePortrait":{"claudeHalkalar":{"col":0,"row":0,"colSpan":4,"rowSpan":2},
            "claudeToken":{"col":0,"row":2,"colSpan":2,"rowSpan":2},
            "claudeMacDisi":{"col":2,"row":2,"colSpan":2},"claudeYeni":{"col":2,"row":3,"colSpan":2},
            "claudeOturumlar":{"col":0,"row":4,"colSpan":4,"rowSpan":2}}}}
        """#
        let page = try JSONDecoder().decode(PageConfig.self, from: Data(json.utf8))
        XCTAssertEqual(page, DashboardLayouts.claudePageV3)
    }

    func testEditedVersion3PageIsLeftAlone() {
        var moved = DashboardLayouts.claudePageV3
        moved.layouts[.phonePortrait]?["claudeYeni"] = .hidden
        var renamed = DashboardLayouts.claudePageV3
        renamed.controls[4].title = "New"
        for page in [moved, renamed] {
            let old = HostConfig(pages: [page], layoutVersion: 3)
            let (updated, added) = old.addingMissingLayouts(grid: grid)
            XCTAssertEqual(updated.pages, old.pages)
            XCTAssertEqual(added, [])
            XCTAssertEqual(updated.layoutVersion, HostConfig.currentLayoutVersion)
        }
    }

    // A version 3 page with no own layouts gets version 3's layouts, not today's with a gap.
    func testOlderFileGetsTheLayoutsThatFitItsPage() {
        var page = DashboardLayouts.claudePageV3
        page.layouts = [:]
        let (updated, _) = HostConfig(pages: [page], layoutVersion: 0).addingMissingLayouts(grid: grid)
        XCTAssertEqual(updated.pages[0].layouts, DashboardLayouts.claudeV3)
    }
}
