import XCTest
@testable import DeckCore

/// `PhoneLayout.blocks(horizontalFaders:)`: the iPhone draws a fader as a full-width bar one row
/// tall, so it never sits as a lone half card (protocol.md 7.1 "Compact remotes").
final class PhoneLayoutFaderTests: XCTestCase {
    func item(_ id: String, _ col: Int, _ row: Int, w: Int = 1, h: Int = 1, kind: ControlKind = .key,
              icon: Bool = false, full: Bool = false) -> PhoneLayout.Item {
        PhoneLayout.Item(controlID: id, kind: kind, slot: GridSlot(col: col, row: row, colSpan: w, rowSpan: h),
                         isIcon: icon, prefersFull: full)
    }

    func testMusicPageFaderIsFullWidthBar() {
        let items = [item("music", 0, 0, w: 4, h: 3, full: true), item("vol", 4, 0, h: 3, kind: .fader)]
        XCTAssertEqual(PhoneLayout.blocks(items, horizontalFaders: true), [
            .card("music", rows: 3),
            .card("vol", rows: 1),
        ])
    }

    func testFaderFlushesPendingHalfAndSplitsIcons() {
        let items = [item("cpu", 0, 0, w: 2), item("vol", 2, 0, h: 2, kind: .fader),
                     item("a", 3, 0, icon: true), item("b", 4, 0, icon: true), item("mem", 0, 1, w: 2)]
        XCTAssertEqual(PhoneLayout.blocks(items, horizontalFaders: true), [
            .pair("cpu", nil, rows: 1),
            .card("vol", rows: 1),
            .icons(["a", "b"]),
            .pair("mem", nil, rows: 1),
        ])
    }

    func testDefaultKeepsHalfFader() {
        let items = [item("vol", 0, 0, h: 2, kind: .fader)]
        XCTAssertEqual(PhoneLayout.blocks(items), [.pair("vol", nil, rows: 2)])
    }
}
