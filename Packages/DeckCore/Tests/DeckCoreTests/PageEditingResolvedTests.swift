import XCTest
@testable import DeckCore

/// config.md "Page Editor": moves in a customized layout use the places the editor shows,
/// including keys added after customizing (no stored entry of their own).
final class PageEditingResolvedTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func testKeyAddedAfterCustomizingSwapsWithAnother() throws {
        var c = HostConfig(pages: [PageConfig(pageID: "deck", title: "Deck", controls: [
            ControlConfig(controlID: "c", kind: .key, col: 0, row: 0, title: "c"),
        ])])
        c = try c.applying(.customize(pageID: "deck", variant: .phonePortrait), grid: grid)
        c = try c.applying(.addKey(pageID: "deck", at: GridSlot(col: 1, row: 0), title: "New", action: nil),
                           grid: grid)
        let added = try XCTUnwrap(c.pages[0].controls.first { $0.controlID != "c" }).controlID
        XCTAssertNil(c.pages[0].layouts[.phonePortrait]?[added])
        guard case .at(let cSlot) = c.pages[0].layouts[.phonePortrait]?["c"],
              case .at(let addedSlot) = c.pages[0].resolvedLayout(.phonePortrait)?[added] else {
            return XCTFail("both keys should be shown")
        }
        c = try c.applying(.moveControl(controlID: added, variant: .phonePortrait, to: cSlot), grid: grid)
        XCTAssertEqual(c.pages[0].layouts[.phonePortrait]?[added], .at(cSlot))
        XCTAssertEqual(c.pages[0].layouts[.phonePortrait]?["c"], .at(addedSlot))
    }
}
