import XCTest
@testable import DeckCore

/// Portrait iPhone reflow of the Mac's 5 x 3 pages into four columns (protocol.md 7.1
/// "Compact remotes"): order, sizes, shared stack slots, no overlaps.
final class CompactGridTests: XCTestCase {
    func item(_ id: String, _ col: Int, _ row: Int, w: Int = 1, h: Int = 1,
              kind: ControlKind = .key) -> CompactGrid.Item {
        CompactGrid.Item(controlID: id, kind: kind, slot: GridSlot(col: col, row: row, colSpan: w, rowSpan: h))
    }

    /// No two placed slots share a cell, and every slot is inside the grid.
    func assertNoOverlap(_ r: CompactGrid.Result, file: StaticString = #filePath, line: UInt = #line) {
        var seen: [String: String] = [:]
        for (id, s) in r.slots.sorted(by: { $0.key < $1.key }) {
            XCTAssertGreaterThanOrEqual(s.col, 0, file: file, line: line)
            XCTAssertLessThanOrEqual(s.col + s.colSpan, r.columns, id, file: file, line: line)
            XCTAssertLessThanOrEqual(s.row + s.rowSpan, r.rows, id, file: file, line: line)
            for c in s.col ..< s.col + s.colSpan {
                for row in s.row ..< s.row + s.rowSpan {
                    let cell = "\(c),\(row)"
                    if let other = seen[cell], r.slots[other] != s {
                        XCTFail("\(id) overlaps \(other) at \(cell)", file: file, line: line)
                    }
                    seen[cell] = id
                }
            }
        }
    }

    func testPlainKeysFlowInReadingOrder() {
        // 5 x 3 of single keys, given shuffled.
        var items: [CompactGrid.Item] = []
        for row in 0 ..< 3 { for col in 0 ..< 5 { items.append(item("k\(row)\(col)", col, row)) } }
        let r = CompactGrid.reflow(items.reversed())
        XCTAssertEqual(r.columns, 4)
        XCTAssertEqual(r.rows, 4)
        XCTAssertEqual(r.slots["k00"], GridSlot(col: 0, row: 0))
        XCTAssertEqual(r.slots["k04"], GridSlot(col: 0, row: 1))
        XCTAssertEqual(r.slots["k10"], GridSlot(col: 1, row: 1))
        XCTAssertEqual(r.slots["k24"], GridSlot(col: 2, row: 3))
        assertNoOverlap(r)
    }

    func testHomePageClockFullWidthStackAndDockSideBySide() {
        // Home after PR #62: clock 3x2, smart stack 2x2 (four members), Dock row of five keys.
        var items = [item("clock", 0, 0, w: 3, h: 2)]
        for id in ["music", "sessions", "weather", "calendar"] { items.append(item(id, 3, 0, w: 2, h: 2)) }
        for col in 0 ..< 5 { items.append(item("dock\(col)", col, 2)) }
        let r = CompactGrid.reflow(items)
        XCTAssertEqual(r.slots["clock"], GridSlot(col: 0, row: 0, colSpan: 4, rowSpan: 2))
        // All stack members keep one shared slot.
        let stack = GridSlot(col: 0, row: 2, colSpan: 2, rowSpan: 2)
        for id in ["music", "sessions", "weather", "calendar"] { XCTAssertEqual(r.slots[id], stack, id) }
        // Dock keys fill the gap beside the stack, then the next row.
        XCTAssertEqual(r.slots["dock0"], GridSlot(col: 2, row: 2))
        XCTAssertEqual(r.slots["dock1"], GridSlot(col: 3, row: 2))
        XCTAssertEqual(r.slots["dock2"], GridSlot(col: 2, row: 3))
        XCTAssertEqual(r.slots["dock3"], GridSlot(col: 3, row: 3))
        XCTAssertEqual(r.slots["dock4"], GridSlot(col: 0, row: 4))
        XCTAssertEqual(r.rows, 5)
        assertNoOverlap(r)
    }

    func testMacPageTallListBecomesWideAndTwoRowsTall() {
        let items = [item("cpu", 0, 0, w: 2, h: 2), item("memory", 2, 0, w: 2, h: 2),
                     item("topApps", 4, 0, w: 1, h: 3),
                     item("gpu", 0, 2, w: 2), item("network", 2, 2, w: 2)]
        let r = CompactGrid.reflow(items)
        XCTAssertEqual(r.slots["cpu"], GridSlot(col: 0, row: 0, colSpan: 2, rowSpan: 2))
        XCTAssertEqual(r.slots["memory"], GridSlot(col: 2, row: 0, colSpan: 2, rowSpan: 2))
        XCTAssertEqual(r.slots["topApps"], GridSlot(col: 0, row: 2, colSpan: 4, rowSpan: 2))
        XCTAssertEqual(r.slots["gpu"], GridSlot(col: 0, row: 4, colSpan: 2))
        XCTAssertEqual(r.slots["network"], GridSlot(col: 2, row: 4, colSpan: 2))
        XCTAssertEqual(r.rows, 5)
        assertNoOverlap(r)
    }

    func testFaderKeepsItsShape() {
        let items = [item("card", 0, 0, w: 4, h: 3), item("volume", 4, 0, h: 3, kind: .fader)]
        let r = CompactGrid.reflow(items)
        XCTAssertEqual(r.slots["card"], GridSlot(col: 0, row: 0, colSpan: 4, rowSpan: 3))
        XCTAssertEqual(r.slots["volume"], GridSlot(col: 0, row: 3, colSpan: 1, rowSpan: 3))
        assertNoOverlap(r)
    }

    func testOddSizesAreCappedAndEmptyPageHasNoRows() {
        XCTAssertEqual(CompactGrid.reflow([]).rows, 0)
        let r = CompactGrid.reflow([item("wide", 0, 0, w: 9, h: 1), item("zero", 1, 1, w: 0, h: 0),
                                    item("fader", 2, 1, w: 7, kind: .fader)])
        XCTAssertEqual(r.slots["wide"], GridSlot(col: 0, row: 0, colSpan: 4, rowSpan: 1))
        XCTAssertEqual(r.slots["zero"], GridSlot(col: 0, row: 1))
        XCTAssertEqual(r.slots["fader"], GridSlot(col: 0, row: 2, colSpan: 4, rowSpan: 1))
        assertNoOverlap(r)
        // Two columns: sizes are only capped.
        let narrow = CompactGrid.reflow([item("a", 0, 0, w: 3), item("b", 3, 0)], columns: 2)
        XCTAssertEqual(narrow.slots["a"], GridSlot(col: 0, row: 0, colSpan: 2))
        XCTAssertEqual(narrow.slots["b"], GridSlot(col: 0, row: 1))
    }

    func testFromControlLayout() {
        let c = ControlLayout(controlID: "x", kind: .rotary, col: 2, row: 1, colSpan: 1, rowSpan: 2)
        XCTAssertEqual(CompactGrid.Item(c),
                       CompactGrid.Item(controlID: "x", kind: .rotary,
                                        slot: GridSlot(col: 2, row: 1, colSpan: 1, rowSpan: 2)))
    }
}
