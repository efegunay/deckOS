import XCTest
@testable import DeckCore

/// Home on an iPhone held sideways (Efe's device test): rows are short, so the rings and the Now
/// Playing stack get two rows each; Needs You and the Mac stack share the bottom row.
final class HomePhoneLandscapeTests: XCTestCase {
    func testHomeSidewaysGivesRingsAndNowPlayingTwoRows() throws {
        let home = try XCTUnwrap(HostConfig.defaultConfig.pages.first { $0.pageID == "ana" })
        let side = try XCTUnwrap(home.layouts[.phoneLandscape])
        XCTAssertEqual(side["anaHalkalar"], .at(GridSlot(col: 0, row: 0, colSpan: 2, rowSpan: 2)))
        for id in ["anaMuzik", "anaHava", "anaTakvim"] {
            XCTAssertEqual(side[id], .at(GridSlot(col: 2, row: 0, colSpan: 3, rowSpan: 2)), id)
        }
        XCTAssertEqual(side["anaIhtiyac"], .at(GridSlot(col: 0, row: 2, colSpan: 3, rowSpan: 1)))
        for id in ["anaCPU", "anaBellek", "anaGPU", "anaAg", "anaEnCokCPU"] {
            XCTAssertEqual(side[id], .at(GridSlot(col: 3, row: 2, colSpan: 2, rowSpan: 1)), id)
        }
        XCTAssertNoThrow(try home.validateLayouts())
    }
}
