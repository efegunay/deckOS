import XCTest
@testable import DeckCore

/// The iPhone's portrait column (protocol.md 7.1 "Compact remotes"): icon runs, full and half
/// cards, pairs, stacks drawn once.
final class PhoneLayoutTests: XCTestCase {
    func key(_ id: String, _ col: Int, _ row: Int) -> PhoneLayout.Item {
        PhoneLayout.Item(controlID: id, kind: .key, slot: GridSlot(col: col, row: row), isIcon: true)
    }

    func card(_ id: String, _ col: Int, _ row: Int, w: Int = 1, h: Int = 1, full: Bool = false,
              kind: ControlKind = .key) -> PhoneLayout.Item {
        PhoneLayout.Item(controlID: id, kind: kind, slot: GridSlot(col: col, row: row, colSpan: w, rowSpan: h),
                         isIcon: false, prefersFull: full)
    }

    func testHomePage() {
        var items = [card("clock", 0, 0, w: 3, h: 2)]
        for id in ["music", "sessions", "weather"] { items.append(card(id, 3, 0, w: 2, h: 2, full: true)) }
        for col in 0 ..< 5 { items.append(key("dock\(col)", col, 2)) }
        XCTAssertEqual(PhoneLayout.blocks(items.reversed()), [
            .card("clock", rows: 2),
            .card("music", rows: 2),
            .icons(["dock0", "dock1", "dock2", "dock3", "dock4"]),
        ])
    }

    func testMacPagePairsHalvesAndWidensTallList() {
        let items = [card("cpu", 0, 0, w: 2, h: 2), card("memory", 2, 0, w: 2, h: 2),
                     card("topApps", 4, 0, h: 3), card("gpu", 0, 2, w: 2), card("network", 2, 2, w: 2)]
        XCTAssertEqual(PhoneLayout.blocks(items), [
            .pair("cpu", "memory", rows: 2),
            .card("topApps", rows: 3),
            .pair("gpu", "network", rows: 1),
        ])
    }

    func testClaudePageMixedHeightsAndLoneHalf() {
        let items = [card("five", 0, 0), card("week", 1, 0), card("ctx", 2, 0),
                     card("tokens", 3, 0, w: 2, h: 2), card("sessions", 0, 1, w: 3, h: 2),
                     card("offMac", 3, 2, w: 2)]
        XCTAssertEqual(PhoneLayout.blocks(items), [
            .pair("five", "week", rows: 1),
            .pair("ctx", "tokens", rows: 2),
            .card("sessions", rows: 2),
            .pair("offMac", nil, rows: 1),
        ])
    }

    func testFaderIsHalfAndTwoRowsAndIconsSplitAroundCards() {
        let items = [card("np", 0, 0, w: 4, h: 3), card("vol", 4, 0, h: 3, kind: .fader),
                     key("a", 0, 3), card("t", 1, 3), key("b", 2, 3), key("c", 3, 3)]
        XCTAssertEqual(PhoneLayout.blocks(items), [
            .card("np", rows: 3),
            .pair("vol", nil, rows: 2),
            .icons(["a"]),
            .pair("t", nil, rows: 1),
            .icons(["b", "c"]),
        ])
    }

    func testIconOnlyForKeysAndEmpty() {
        XCTAssertEqual(PhoneLayout.blocks([]), [])
        // A rotary marked as an icon is still a card: only keys are icons.
        let rotary = PhoneLayout.Item(controlID: "r", kind: .rotary, slot: GridSlot(col: 0, row: 0), isIcon: true)
        XCTAssertEqual(PhoneLayout.blocks([rotary]), [.pair("r", nil, rows: 1)])
    }

    func testPrefersFullBeatsIconAndBlockIDs() {
        let stackLead = PhoneLayout.Item(controlID: "s", kind: .key,
                                         slot: GridSlot(col: 3, row: 0, colSpan: 2, rowSpan: 2),
                                         isIcon: true, prefersFull: true)
        let blocks = PhoneLayout.blocks([key("a", 0, 0), stackLead, key("b", 0, 1), card("t", 1, 1)])
        XCTAssertEqual(blocks, [.icons(["a"]), .card("s", rows: 2), .icons(["b"]), .pair("t", nil, rows: 1)])
        XCTAssertEqual(blocks.map(\.id), ["a", "s", "b", "t"])
    }
}
