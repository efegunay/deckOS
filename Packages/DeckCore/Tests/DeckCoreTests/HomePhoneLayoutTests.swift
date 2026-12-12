import XCTest
@testable import DeckCore

/// Home on an iPhone held upright (Efe's device test): the Claude rings tile gets two rows like the
/// Claude page's, so the rings are whole; Needs You gives up the row.
final class HomePhoneLayoutTests: XCTestCase {
    func testHomeRingsAndNeedsYouTakeTwoRowsEachOnThePhone() throws {
        let home = try XCTUnwrap(HostConfig.defaultConfig.pages.first { $0.pageID == "ana" })
        let phone = try XCTUnwrap(home.layouts[.phonePortrait])
        XCTAssertEqual(phone["anaIhtiyac"], .at(GridSlot(col: 0, row: 0, colSpan: 4, rowSpan: 2)))
        XCTAssertEqual(phone["anaHalkalar"], .at(GridSlot(col: 0, row: 2, colSpan: 4, rowSpan: 2)))
        XCTAssertNoThrow(try home.validateLayouts())
    }
}
