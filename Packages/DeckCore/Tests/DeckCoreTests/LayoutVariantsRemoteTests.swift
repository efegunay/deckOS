import XCTest
@testable import DeckCore

/// What a remote reads from a page's layout variants (protocol.md 7.1 "Layout variants").
final class LayoutVariantsRemoteTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func key(_ id: String, _ col: Int, _ row: Int) -> ControlConfig {
        ControlConfig(controlID: id, kind: .key, col: col, row: row)
    }

    func config(_ controls: [ControlConfig], layouts: [LayoutVariant: [String: VariantSlot]]) -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: controls, layouts: layouts)])
    }

    func at(_ col: Int, _ row: Int, _ w: Int = 1, _ h: Int = 1) -> VariantSlot {
        .at(GridSlot(col: col, row: row, colSpan: w, rowSpan: h))
    }

    func testRemoteGetsVisibleSlotsOrNilForAutomatic() {
        let c = config([key("a", 0, 0), key("b", 1, 0), key("c", 2, 0)],
                       layouts: [.phonePortrait: ["a": at(3, 5), "b": .hidden]])
        let page = c.layout(grid: grid).pages[0]
        // "c" was left out of the file's layout: the host placed it, so every control is listed.
        let slots = page.slots(in: .phonePortrait)
        XCTAssertEqual(slots?["a"], GridSlot(col: 3, row: 5))
        XCTAssertNil(slots?["b"])
        XCTAssertEqual(slots?["c"], GridSlot(col: 0, row: 0))
        XCTAssertNil(page.slots(in: .padPortrait))
        XCTAssertNil(page.slots(in: .phoneLandscape))

        // A place outside the grid from a broken host is not drawn.
        var broken = page
        broken.controls[0].variants = ["phonePortrait": at(4, 0)]
        XCTAssertNil(broken.slots(in: .phonePortrait)?["a"])
        XCTAssertNotNil(broken.slots(in: .phonePortrait))
    }

    func testCurrentVariant() {
        XCTAssertEqual(LayoutVariant.current(isPhone: true, portrait: true), .phonePortrait)
        XCTAssertEqual(LayoutVariant.current(isPhone: true, portrait: false), .phoneLandscape)
        XCTAssertEqual(LayoutVariant.current(isPhone: false, portrait: true), .padPortrait)
        XCTAssertNil(LayoutVariant.current(isPhone: false, portrait: false))
    }
}
