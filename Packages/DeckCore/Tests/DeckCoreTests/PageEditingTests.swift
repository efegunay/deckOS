import XCTest
@testable import DeckCore

/// The Mac page editor's edits (config.md "Page Editor"): pages, keys, moves in the base layout
/// and in per-screen layouts, and what the editor refuses.
final class PageEditingTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func key(_ id: String, _ col: Int, _ row: Int, w: Int = 1, h: Int = 1, stack: String? = nil,
             action: Action? = nil) -> ControlConfig {
        ControlConfig(controlID: id, kind: .key, col: col, row: row, colSpan: w, rowSpan: h,
                      title: id, action: action, show: stack == nil ? nil : .weather, stack: stack)
    }

    var base: HostConfig {
        HostConfig(pages: [
            PageConfig(pageID: "home", title: "Home", controls: [
                key("a", 0, 0, action: .openApp(bundleID: "com.apple.Safari")),
                key("b", 1, 0),
                key("go", 4, 2, action: .page(.go(pageID: "deck"))),
                key("s1", 2, 1, w: 2, h: 2, stack: "st"), key("s2", 2, 1, w: 2, h: 2, stack: "st"),
            ]),
            PageConfig(pageID: "deck", title: "Deck", controls: [key("c", 0, 0)]),
            PageConfig(pageID: "apps", title: "Apps", controls: [], dynamic: .apps),
        ], autoPages: [AutoPageRule(when: .mediaPlaying, page: "deck")])
    }

    func apply(_ c: HostConfig, _ edits: PageEdit...) throws -> HostConfig {
        try edits.reduce(c) { try $0.applying($1, grid: grid) }
    }

    func refused(_ edit: PageEdit, _ error: PageEditError, on c: HostConfig? = nil, line: UInt = #line) {
        XCTAssertThrowsError(try (c ?? base).applying(edit, grid: grid), line: line) {
            XCTAssertEqual($0 as? PageEditError, error, line: line)
        }
    }

    // MARK: Pages

    func testAddRenameMoveRemovePages() throws {
        var c = try apply(base, .addPage(title: "Zoom Calls!"), .addPage(title: "Zoom Calls"))
        XCTAssertEqual(c.pages.map(\.pageID).suffix(2), ["zoom-calls", "zoom-calls-2"])
        c = try apply(c, .renamePage(pageID: "zoom-calls", title: " Meetings "), .movePage(pageID: "zoom-calls", to: 0))
        XCTAssertEqual(c.pages[0].pageID, "zoom-calls")
        XCTAssertEqual(c.pages[0].title, "Meetings")
        c = try apply(c, .removePage(pageID: "zoom-calls-2"))
        XCTAssertFalse(c.pages.contains { $0.pageID == "zoom-calls-2" })
        // An emoji-only title still gets an ID.
        XCTAssertEqual(try apply(base, .addPage(title: "🎧")).pages.last?.pageID, "page")
    }

    func testRemovingAPageInUseIsRefusedAndItsRulesGo() throws {
        refused(.removePage(pageID: "deck"), .pageInUse(by: "go"))
        let c = try apply(base, .removeControl(controlID: "go"), .removePage(pageID: "deck"))
        XCTAssertTrue(c.autoPages.isEmpty)
        refused(.removePage(pageID: "x"), .unknownPage)
        refused(.addPage(title: "  "), .emptyTitle)
        let one = HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [])])
        refused(.removePage(pageID: "p"), .lastPage, on: one)
    }

    // MARK: Keys

    func testAddAndUpdateKeys() throws {
        var c = try apply(base, .addKey(pageID: "deck", at: GridSlot(col: 1, row: 0), title: "Calculator",
                                        action: .openApp(bundleID: "com.apple.calculator")))
        let added = c.pages[1].controls.last!
        XCTAssertEqual(added.controlID, "calculator")
        XCTAssertEqual(added.slot, GridSlot(col: 1, row: 0))
        // A new action gets its own "Confirm on Mac" default from the editor; here it is set.
        c = try apply(c, .updateKey(controlID: "calculator", title: "Shot",
                                    action: .keyboardShortcut(KeyboardShortcut(keyCode: 21, modifiers: [.command, .shift])),
                                    confirmOnMac: false))
        XCTAssertEqual(c.pages[1].controls.last?.title, "Shot")
        XCTAssertEqual(c.pages[1].controls.last?.action?.kind, .keyboardShortcut)
        XCTAssertEqual(try HostConfig.decode(c.encoded()), c)

        refused(.addKey(pageID: "deck", at: GridSlot(col: 0, row: 0), title: "x", action: nil), .placeTaken)
        refused(.addKey(pageID: "deck", at: GridSlot(col: 4, row: 0, colSpan: 2), title: "x", action: nil), .placeTaken)
        refused(.addKey(pageID: "apps", at: GridSlot(col: 0, row: 0), title: "x", action: nil), .dynamicPage)
        // Scripts and Claude replies are written by hand only (K4, security.md 5.16).
        refused(.addKey(pageID: "deck", at: GridSlot(col: 1, row: 0), title: "x", action: .shell(command: "ls")),
                .actionNotEditable)
        refused(.updateKey(controlID: "c", title: nil, action: .claudeReply(text: "yes"), confirmOnMac: false),
                .actionNotEditable)
        // A page key to a page that does not exist fails validation.
        refused(.updateKey(controlID: "c", title: nil, action: .page(.go(pageID: "nope")), confirmOnMac: false),
                .invalid(.unknownPage(controlID: "c", pageID: "nope")))
    }

    func testAScriptAlreadyInTheFileKeepsItsActionWhenRenamed() throws {
        var c = base
        c.pages[1].controls[0].action = .shell(command: "ls")
        c = try apply(c, .updateKey(controlID: "c", title: "List", action: .shell(command: "ls"), confirmOnMac: true))
        XCTAssertEqual(c.pages[1].controls[0].title, "List")
    }

    func testRemoveControlAlsoLeavesItsLayouts() throws {
        var c = try apply(base, .customize(pageID: "deck", variant: .phonePortrait))
        XCTAssertNotNil(c.pages[1].layouts[.phonePortrait]?["c"])
        c = try apply(c, .removeControl(controlID: "c"))
        XCTAssertEqual(c.pages[1].layouts[.phonePortrait], [:])
    }

    // MARK: Moving

    func testMoveInBaseSwapsSameSizeAndMovesStacksAsOne() throws {
        var c = try apply(base, .moveControl(controlID: "a", variant: nil, to: GridSlot(col: 1, row: 0)))
        XCTAssertEqual(c.pages[0].controls.first { $0.controlID == "a" }?.slot, GridSlot(col: 1, row: 0))
        XCTAssertEqual(c.pages[0].controls.first { $0.controlID == "b" }?.slot, GridSlot(col: 0, row: 0))
        // Resize in place.
        c = try apply(c, .moveControl(controlID: "b", variant: nil, to: GridSlot(col: 0, row: 0, colSpan: 1, rowSpan: 2)))
        XCTAssertEqual(c.pages[0].controls.first { $0.controlID == "b" }?.rowSpan, 2)
        // The stack moves together.
        c = try apply(c, .moveControl(controlID: "s2", variant: nil, to: GridSlot(col: 3, row: 0, colSpan: 2, rowSpan: 2)))
        XCTAssertEqual(c.pages[0].controls.filter { $0.stack == "st" }.map(\.slot),
                       [GridSlot(col: 3, row: 0, colSpan: 2, rowSpan: 2), GridSlot(col: 3, row: 0, colSpan: 2, rowSpan: 2)])
        // A different size over another control, and outside the grid, are refused.
        refused(.moveControl(controlID: "a", variant: nil, to: GridSlot(col: 1, row: 0, colSpan: 2)), .placeTaken)
        refused(.moveControl(controlID: "a", variant: nil, to: GridSlot(col: 4, row: 2, colSpan: 2)), .placeTaken)
    }

    func testMoveInAVariantCustomizesItAndLeavesTheBase() throws {
        let c = try apply(base, .moveControl(controlID: "a", variant: .phonePortrait, to: GridSlot(col: 3, row: 5)))
        XCTAssertEqual(c.pages[0].layouts[.phonePortrait]?["a"], .at(GridSlot(col: 3, row: 5)))
        // Every control got a frozen place, so later base edits do not move it on the phone.
        XCTAssertEqual(Set(c.pages[0].layouts[.phonePortrait]!.keys), ["a", "b", "go", "s1", "s2"])
        XCTAssertEqual(c.pages[0].controls[0].slot, GridSlot(col: 0, row: 0))
        XCTAssertNil(c.pages[0].layouts[.padPortrait])
        // 4 columns on the phone.
        refused(.moveControl(controlID: "a", variant: .phonePortrait, to: GridSlot(col: 4, row: 0)), .placeTaken)
    }

    func testHideAndResetAVariant() throws {
        var c = try apply(base, .hideControl(controlID: "s1", variant: .phoneLandscape))
        XCTAssertEqual(c.pages[0].layouts[.phoneLandscape]?["s1"], .hidden)
        XCTAssertEqual(c.pages[0].layouts[.phoneLandscape]?["s2"], .hidden)
        // A hidden control dragged back gets a place again.
        c = try apply(c, .moveControl(controlID: "s1", variant: .phoneLandscape,
                                      to: GridSlot(col: 0, row: 1, colSpan: 2, rowSpan: 2)))
        XCTAssertEqual(c.pages[0].layouts[.phoneLandscape]?["s2"], .at(GridSlot(col: 0, row: 1, colSpan: 2, rowSpan: 2)))
        c = try apply(c, .resetLayout(pageID: "home", variant: .phoneLandscape))
        XCTAssertTrue(c.pages[0].layouts.isEmpty)
        refused(.customize(pageID: "apps", variant: .phonePortrait), .dynamicPage)
    }

    func testEditsKeepOtherFieldsAndValidate() throws {
        var c = base
        c.settings.allowVPN = true
        let edited = try apply(c, .renamePage(pageID: "home", title: "Start"))
        XCTAssertTrue(edited.settings.allowVPN)
        XCTAssertEqual(edited.autoPages, c.autoPages)
        XCTAssertNoThrow(try edited.validate(grid: grid))
    }

    func testReviewFollowUps() throws {
        // Removing a stack member removes the whole stack.
        let c = try apply(base, .removeControl(controlID: "s1"))
        XCTAssertFalse(c.pages[0].controls.contains { $0.stack == "st" })
        // A script turned off by an import runs again once replaced in the editor (K4).
        var imported = base
        imported.pages[1].controls[0].action = .shell(command: "ls")
        imported.pages[1].controls[0].enabled = false
        let fixed = try apply(imported, .updateKey(controlID: "c", title: "c", action: .mediaKey(.next),
                                                   confirmOnMac: false))
        XCTAssertTrue(fixed.pages[1].controls[0].enabled)
        // Keeping the script keeps it off.
        let kept = try apply(imported, .updateKey(controlID: "c", title: "x", action: .shell(command: "ls"),
                                                  confirmOnMac: true))
        XCTAssertFalse(kept.pages[1].controls[0].enabled)
        // IDs never end with a dash.
        let id = HostConfig.newID(String(repeating: "a", count: 31) + " bcd", prefix: "key", taken: [])
        XCTAssertEqual(id, String(repeating: "a", count: 31))
    }
}
