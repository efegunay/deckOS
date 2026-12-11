import XCTest
@testable import DeckCore

/// config.md "Layouts": a control whose ID looks like a stack name must not share a cell with
/// that stack (cell owners are tagged, not strings).
final class LayoutVariantsOwnerTests: XCTestCase {
    func testControlIDCannotPassAsStackOwner() {
        let controls = [
            ControlConfig(controlID: "stack:x", kind: .key, col: 0, row: 0),
            ControlConfig(controlID: "w", kind: .key, col: 1, row: 0, show: .weather, stack: "x"),
            ControlConfig(controlID: "c", kind: .key, col: 1, row: 0, show: .calendarNext, stack: "x"),
        ]
        let same = VariantSlot.at(GridSlot(col: 0, row: 0, colSpan: 1, rowSpan: 1))
        let page = PageConfig(pageID: "p", title: "P", controls: controls,
                              layouts: [.phonePortrait: ["stack:x": same, "w": same, "c": same]])
        let config = HostConfig(pages: [page])
        XCTAssertThrowsError(try config.validate(grid: Grid(columns: 5, rows: 3)))
    }
}
