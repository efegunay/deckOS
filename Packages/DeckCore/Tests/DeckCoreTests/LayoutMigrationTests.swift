import XCTest
@testable import DeckCore

/// Layouts added on update (config.md "Layouts after an update", LayoutMigration.swift).
final class LayoutMigrationTests: XCTestCase {
    private let grid = Grid(columns: 5, rows: 3)

    /// docs/examples/phonebox-config.json, written by scripts/pano-layout.py.
    private func example() throws -> HostConfig {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/examples/phonebox-config.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("\(url.path) not found: run from a full repo checkout (CI does)")
        }
        let config = try HostConfig.decode(try Data(contentsOf: url))
        try config.validate(grid: grid)
        return config
    }

    private func withoutLayouts(_ config: HostConfig) -> HostConfig {
        var copy = config
        for i in copy.pages.indices { copy.pages[i].layouts = [:] }
        copy.layoutVersion = 0
        return copy
    }

    private func key(_ id: String, _ col: Int, _ row: Int, cs: Int = 1, rs: Int = 1, show: DashboardSource? = nil,
                     stack: String? = nil, action: Action? = nil) -> ControlConfig {
        ControlConfig(controlID: id, kind: .key, col: col, row: row, colSpan: cs, rowSpan: rs, action: action,
                      show: show, stack: stack)
    }

    private func home(extra: [ControlConfig] = []) -> PageConfig {
        PageConfig(pageID: "ana", title: "Home", controls: [
            key("anaSaat", 0, 0, cs: 3, rs: 2, show: .clock),
            key("anaMuzik", 3, 0, cs: 2, rs: 2, show: .mediaNowPlaying, stack: "anaYigin"),
            key("anaHava", 3, 0, cs: 2, rs: 2, show: .weather, stack: "anaYigin"),
        ] + extra)
    }

    // The same layouts as the script: an old file gets exactly what pano-layout.py writes.
    func testAddsTheScriptsLayoutsToAnOldFile() throws {
        let full = try example()
        let (migrated, added) = withoutLayouts(full).addingMissingLayouts(grid: grid)
        for (old, new) in zip(full.pages, migrated.pages) {
            XCTAssertEqual(new.layouts, old.layouts, old.pageID)
        }
        XCTAssertEqual(added.count, 8)
        XCTAssertEqual(migrated.layoutVersion, HostConfig.currentLayoutVersion)
        XCTAssertNoThrow(try migrated.validate(grid: grid))
    }

    // A Claude page from before the rings tile gets the layouts the script wrote for it then.
    func testOlderClaudePageGetsItsOwnLayouts() throws {
        let claude = PageConfig(pageID: "claude", title: "Claude", controls: [
            key("claude5Saat", 0, 0, show: .claudeFiveHour), key("claudeHafta", 1, 0, show: .claudeSevenDay),
            key("claudeBaglam", 2, 0, show: .claudeSessions),
            key("claudeToken", 3, 0, cs: 2, rs: 2, show: .claudeTokenRate),
            key("claudeOturumlar", 0, 1, cs: 3, rs: 2, show: .claudeSessionList),
            key("claudeMacDisi", 3, 2, cs: 2, show: .claudeOffMac),
        ])
        let (migrated, added) = HostConfig(pages: [claude]).addingMissingLayouts(grid: grid)
        XCTAssertEqual(added, ["claude: padPortrait", "claude: phonePortrait"])
        let pad = try XCTUnwrap(migrated.pages[0].layouts[.padPortrait])
        XCTAssertEqual(pad["claudeHafta"], .at(GridSlot(col: 1, row: 0)))
        XCTAssertEqual(pad["claudeOturumlar"], .at(GridSlot(col: 0, row: 2, colSpan: 3, rowSpan: 2)))
        XCTAssertEqual(migrated.pages[0].layouts[.phonePortrait]?["claudeBaglam"],
                       .at(GridSlot(col: 2, row: 2, colSpan: 2)))
    }

    func testKeepsALayoutTheUserMade() throws {
        var page = home()
        let own: [String: VariantSlot] = ["anaSaat": .hidden]
        page.layouts[.padPortrait] = own
        let config = HostConfig(pages: [page])
        let (migrated, added) = config.addingMissingLayouts(grid: grid)
        XCTAssertEqual(migrated.pages[0].layouts[.padPortrait], own)
        XCTAssertNotNil(migrated.pages[0].layouts[.phonePortrait])
        XCTAssertEqual(added, ["ana: phonePortrait"])
    }

    // Runs once: after it (or after pano-layout.py), a layout reset to automatic stays automatic.
    func testDoesNothingOnceTheVersionIsCurrent() {
        let config = HostConfig(pages: [home()], layoutVersion: HostConfig.currentLayoutVersion)
        XCTAssertFalse(config.needsLayoutUpdate)
        let (migrated, added) = config.addingMissingLayouts(grid: grid)
        XCTAssertEqual(migrated, config)
        XCTAssertEqual(added, [])
    }

    // Without a Dashboard page the host does not rewrite the file at all.
    func testHasDashboardPages() {
        let deck = PageConfig(pageID: "main", title: "Deck", controls: [key("lock", 0, 0)])
        let apps = PageConfig(pageID: "ana", title: "Apps", controls: [], dynamic: .apps)
        XCTAssertFalse(HostConfig(pages: [deck, apps]).hasDashboardPages)
        XCTAssertTrue(HostConfig(pages: [deck, home()]).hasDashboardPages)
    }

    func testOnlyLayoutsAndTheVersionChange() {
        let deck = PageConfig(pageID: "main", title: "Deck", controls: [key("lock", 0, 0, action: .system(.lockScreen))])
        let apps = PageConfig(pageID: "apps", title: "Apps", controls: [], dynamic: .apps)
        let config = HostConfig(pages: [home(), deck, apps])
        let (migrated, _) = config.addingMissingLayouts(grid: grid)
        XCTAssertEqual(migrated.pages.map(\.pageID), ["ana", "main", "apps"])
        XCTAssertEqual(migrated.pages.map(\.controls), config.pages.map(\.controls))
        XCTAssertEqual(migrated.pages[1], deck)
        XCTAssertEqual(migrated.pages[2], apps)
        XCTAssertEqual(migrated.settings, config.settings)
    }

    // A stack member the script does not know shares the stack's place; Dock keys go to the
    // iPhone's bottom row, a 5th one is hidden there; a page key is not a Dock key.
    func testStackMembersAndDockKeys() throws {
        let extra = [
            key("anaKod", 3, 0, cs: 2, rs: 2, show: .codexFiveHour, stack: "anaYigin"),
            key("e", 4, 2, action: .openApp(bundleID: "e")), key("a", 0, 2, action: .openApp(bundleID: "a")),
            key("b", 1, 2, action: .openApp(bundleID: "b")), key("c", 2, 2, action: .openApp(bundleID: "c")),
            key("d", 3, 2, action: .openApp(bundleID: "d")),
        ]
        let (migrated, _) = HostConfig(pages: [home(extra: extra)]).addingMissingLayouts(grid: grid)
        let phone = try XCTUnwrap(migrated.pages[0].layouts[.phonePortrait])
        XCTAssertEqual(phone["anaKod"], phone["anaMuzik"])
        XCTAssertEqual(phone["a"], .at(GridSlot(col: 0, row: 5)))
        XCTAssertEqual(phone["d"], .at(GridSlot(col: 3, row: 5)))
        XCTAssertEqual(phone["e"], .hidden)
        XCTAssertEqual(migrated.pages[0].layouts[.padPortrait]?["anaKod"],
                       migrated.pages[0].layouts[.padPortrait]?["anaMuzik"])
        XCTAssertNil(migrated.pages[0].layouts[.padPortrait]?["a"], "placed automatically")
    }

    // A page with a Dashboard ID but none of its tiles, or a layout that would not fit, is left alone.
    func testSkipsPagesThatAreNotTheDashboards() {
        let other = PageConfig(pageID: "claude", title: "Mine", controls: [key("x", 0, 0)])
        // "anaHava" is not in the stack here, so the script's layouts would put it on "anaMuzik".
        let home = PageConfig(pageID: "ana", title: "Home", controls: [
            key("anaMuzik", 0, 0, cs: 2, show: .mediaNowPlaying), key("anaHava", 2, 0, show: .weather),
        ])
        let (migrated, added) = HostConfig(pages: [other, home]).addingMissingLayouts(grid: grid)
        XCTAssertEqual(migrated.pages[0], other)
        XCTAssertEqual(migrated.pages[1], home)
        XCTAssertEqual(added, [])
        XCTAssertEqual(migrated.layoutVersion, HostConfig.currentLayoutVersion)
    }

    func testLayoutVersionCoding() throws {
        func decode(_ extra: String) throws -> HostConfig {
            try HostConfig.decode(Data(#"{"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[]}]\#(extra)}"#.utf8))
        }
        XCTAssertEqual(try decode("").layoutVersion, 0)
        XCTAssertEqual(try decode(#","layoutVersion":1"#).layoutVersion, 1)
        XCTAssertEqual(try decode(#","layoutVersion":"x""#).layoutVersion, 0)
        XCTAssertEqual(try decode(#","layoutVersion":-3"#).layoutVersion, 0)
        let none = String(decoding: try decode("").encoded(), as: UTF8.self)
        XCTAssertFalse(none.contains("layoutVersion"), "absent stays absent")
        let one = String(decoding: try decode(#","layoutVersion":1"#).encoded(), as: UTF8.self)
        XCTAssertTrue(one.contains(#""layoutVersion" : 1"#))
    }
}
