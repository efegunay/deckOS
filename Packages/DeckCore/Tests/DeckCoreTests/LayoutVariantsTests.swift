import XCTest
@testable import DeckCore

/// Per-device, per-orientation page layouts (config.md "Layouts", protocol.md 7.1 "Layout
/// variants"): file format, config rules, resolution of controls a variant leaves out, and what
/// remotes receive.
final class LayoutVariantsTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func key(_ id: String, _ col: Int, _ row: Int, w: Int = 1, h: Int = 1, stack: String? = nil) -> ControlConfig {
        ControlConfig(controlID: id, kind: .key, col: col, row: row, colSpan: w, rowSpan: h,
                      show: stack == nil ? nil : .weather, stack: stack)
    }

    func config(_ controls: [ControlConfig], layouts: [LayoutVariant: [String: VariantSlot]]) -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: controls, layouts: layouts)])
    }

    func at(_ col: Int, _ row: Int, _ w: Int = 1, _ h: Int = 1) -> VariantSlot {
        .at(GridSlot(col: col, row: row, colSpan: w, rowSpan: h))
    }

    // MARK: File format

    func testFileFormatRoundTripsAndOldFilesStayTheSame() throws {
        let json = """
        { "schemaVersion": 1, "settings": {}, "pages": [ { "pageID": "p", "title": "P",
          "controls": [ { "controlID": "a", "kind": "key", "col": 0, "row": 0 },
                        { "controlID": "b", "kind": "key", "col": 1, "row": 0 } ],
          "layouts": { "phonePortrait": { "a": { "col": 3, "row": 5 }, "b": { "hidden": true } },
                       "padPortrait": { "a": { "col": 0, "row": 0, "colSpan": 3, "rowSpan": 2 } } } } ] }
        """
        let c = try HostConfig.decode(Data(json.utf8))
        XCTAssertNoThrow(try c.validate(grid: grid))
        XCTAssertEqual(c.pages[0].layouts[.phonePortrait], ["a": at(3, 5), "b": .hidden])
        XCTAssertEqual(c.pages[0].layouts[.padPortrait]?["a"], at(0, 0, 3, 2))
        XCTAssertEqual(try HostConfig.decode(c.encoded()), c)

        // A page without layouts writes no `layouts` key: old files are rewritten as before.
        let plain = config([key("a", 0, 0)], layouts: [:])
        XCTAssertFalse(String(decoding: try plain.encoded(), as: UTF8.self).contains("layouts"))
        // Spans of 1 are left out.
        let slot = String(decoding: try JSONEncoder().encode(at(1, 2)), as: UTF8.self)
        XCTAssertFalse(slot.contains("Span"))
    }

    func testUnknownVariantOrHiddenWithPositionDoesNotLoad() {
        let unknown = """
        { "schemaVersion": 1, "settings": {}, "pages": [ { "pageID": "p", "title": "P",
          "controls": [], "layouts": { "watch": {} } } ] }
        """
        XCTAssertThrowsError(try HostConfig.decode(Data(unknown.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(VariantSlot.self,
                                                      from: Data(#"{"hidden":true,"col":0,"row":0}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(VariantSlot.self, from: Data(#"{"col":0}"#.utf8)))
        XCTAssertEqual(try JSONDecoder().decode(VariantSlot.self, from: Data(#"{"hidden":false,"col":1,"row":2}"#.utf8)),
                       at(1, 2))
    }

    // MARK: Config rules

    func testBrokenLayoutsAreRefused() {
        let controls = [key("a", 0, 0), key("b", 1, 0), key("s1", 2, 0, w: 2, h: 2, stack: "st"),
                        key("s2", 2, 0, w: 2, h: 2, stack: "st")]
        func refused(_ layouts: [LayoutVariant: [String: VariantSlot]], _ id: String?, line: UInt = #line) {
            XCTAssertThrowsError(try config(controls, layouts: layouts).validate(grid: grid), line: line) {
                XCTAssertEqual($0 as? ConfigError, .invalidLayout(pageID: "p", controlID: id), line: line)
            }
        }
        refused([.phonePortrait: ["zz": at(0, 0)]], "zz")                       // unknown control
        refused([.phonePortrait: ["a": at(4, 0)]], "a")                          // 4 columns only
        refused([.phonePortrait: ["a": at(0, 5, 1, 2)]], "a")                    // 6 rows only
        refused([.padPortrait: ["a": at(2, 0, 2, 1)]], "a")                      // 3 columns only
        refused([.phoneLandscape: ["a": at(-1, 0)]], "a")
        refused([.phoneLandscape: ["a": at(0, 0, 0, 1)]], "a")
        refused([.phoneLandscape: ["a": at(Int.max, 0)]], "a")                  // no overflow trap
        refused([.phonePortrait: ["a": at(0, 0, 1, Int.max)]], "a")
        refused([.phonePortrait: ["a": at(0, 0, 2, 1), "b": at(1, 0)]], "b")     // overlap
        refused([.phonePortrait: ["s1": at(0, 1, 2, 2), "s2": at(0, 1, 2, 1)]], "s1") // stack split
        refused([.phonePortrait: ["s1": at(0, 1, 2, 2)]], "s1")                  // stack member left out

        // Valid: a stack at one place, hidden controls anywhere, every grid edge reached.
        XCTAssertNoThrow(try config(controls, layouts: [
            .phonePortrait: ["s1": at(0, 4, 4, 2), "s2": at(0, 4, 4, 2), "a": at(3, 0), "b": .hidden],
            .padPortrait: ["a": at(2, 4)],
            .phoneLandscape: ["a": at(4, 2)],
        ]).validate(grid: grid))
    }

    func testDynamicPageCannotHaveLayouts() {
        let c = HostConfig(pages: [PageConfig(pageID: "main", title: "M", controls: [key("a", 0, 0)]),
                                   PageConfig(pageID: "apps", title: "Apps", controls: [], dynamic: .apps,
                                              layouts: [.phonePortrait: [:]])])
        XCTAssertThrowsError(try c.validate(grid: grid)) {
            XCTAssertEqual($0 as? ConfigError, .invalidLayout(pageID: "apps", controlID: nil))
        }
    }

    // MARK: Resolution

    func testControlsLeftOutGoToTheFirstFreePlaceInReadingOrder() {
        // "c" was added on the iPad after the phone layout was made; "d" is 3 wide.
        let page = PageConfig(pageID: "p", title: "P", controls: [
            key("a", 0, 0), key("b", 1, 0), key("d", 0, 1, w: 3), key("c", 2, 0),
        ], layouts: [.phonePortrait: ["a": at(0, 0), "b": at(2, 0)]])
        let resolved = page.resolvedLayout(.phonePortrait)
        XCTAssertEqual(resolved?["a"], at(0, 0))
        XCTAssertEqual(resolved?["b"], at(2, 0))
        XCTAssertEqual(resolved?["c"], at(1, 0))      // row 0 comes before row 1 in base order
        XCTAssertEqual(resolved?["d"], at(0, 1, 3, 1))
        XCTAssertNil(page.resolvedLayout(.padPortrait))
    }

    func testNoRoomHidesAndSizesAreCappedAndStacksMoveTogether() {
        var controls = (0 ..< 4).map { key("k\($0)", $0, 0) }
        controls += [key("wide", 0, 1, w: 5), key("s1", 0, 2, stack: "st"), key("s2", 0, 2, stack: "st")]
        // iPhone landscape 5 x 3: all but one cell taken by k0-k3 (row 0) and a wide card.
        let page = PageConfig(pageID: "p", title: "P", controls: controls, layouts: [
            .phoneLandscape: ["k0": at(0, 0), "k1": at(1, 0), "k2": at(2, 0), "k3": at(3, 0)],
            .padPortrait: [:],
        ])
        let land = page.resolvedLayout(.phoneLandscape)!
        XCTAssertEqual(land["wide"], at(0, 1, 5, 1))
        XCTAssertEqual(land["s1"], at(4, 0))
        XCTAssertEqual(land["s1"], land["s2"])
        // iPad portrait is 3 wide: the 5-wide card is capped to 3.
        let portrait = page.resolvedLayout(.padPortrait)!
        XCTAssertEqual(portrait["wide"], at(0, 2, 3, 1))
        // A page with no room left hides the rest.
        let crowded = PageConfig(pageID: "p", title: "P", controls: controls, layouts: [
            .phoneLandscape: ["k0": at(0, 0, 5, 3)],
        ])
        let hidden = crowded.resolvedLayout(.phoneLandscape)!
        XCTAssertEqual(hidden["wide"], .hidden)
        XCTAssertEqual(hidden["s1"], .hidden)
        XCTAssertEqual(hidden["s2"], .hidden)
    }

    // MARK: What remotes receive

    func testLayoutCarriesOnlyCustomizedVariants() throws {
        let c = config([key("a", 0, 0), key("b", 1, 0)],
                       layouts: [.phonePortrait: ["a": at(3, 0), "b": .hidden]])
        let controls = c.layout(grid: grid).pages[0].controls
        XCTAssertEqual(controls[0].variants, ["phonePortrait": at(3, 0)])
        XCTAssertEqual(controls[1].variants, ["phonePortrait": .hidden])
        XCTAssertEqual(controls[0].slot(in: .phonePortrait), at(3, 0))
        XCTAssertNil(controls[0].slot(in: .padPortrait))
        // The base position is unchanged.
        XCTAssertEqual(controls[0].col, 0)

        // No layouts: no `variants` on the wire, exactly as before.
        let plain = config([key("a", 0, 0)], layouts: [:]).layout(grid: grid).pages[0].controls[0]
        XCTAssertNil(plain.variants)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("variants"))
    }

    func testRemoteIgnoresVariantNamesItDoesNotKnowAndOldHosts() throws {
        let fromNewer = #"{"controlID":"a","kind":"key","col":0,"row":0,"colSpan":1,"rowSpan":1,"#
            + #""variants":{"phonePortrait":{"col":1,"row":1},"watch":{"col":0,"row":0}}}"#
        let layout = try JSONDecoder().decode(ControlLayout.self, from: Data(fromNewer.utf8))
        XCTAssertEqual(layout.slot(in: .phonePortrait), at(1, 1))
        XCTAssertNil(layout.slot(in: .phoneLandscape))
        let fromOlder = #"{"controlID":"a","kind":"key","col":0,"row":0,"colSpan":1,"rowSpan":1}"#
        XCTAssertNil(try JSONDecoder().decode(ControlLayout.self, from: Data(fromOlder.utf8)).variants)
    }

    func testChangingAVariantChangesTheLayout() {
        let a = config([key("a", 0, 0)], layouts: [.phonePortrait: ["a": at(0, 0)]])
        let b = config([key("a", 0, 0)], layouts: [.phonePortrait: ["a": at(1, 0)]])
        // A different layout means a new `layoutRevision` (protocol.md 7.1).
        XCTAssertNotEqual(a.layout(grid: grid), b.layout(grid: grid))
    }
}
