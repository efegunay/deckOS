import XCTest
@testable import DeckCore

/// The five-tab default (DefaultConfig.swift), layout update 4 (LayoutMigration.swift) and "Use New
/// Layout…" (NewLayout.swift, config.md "Use New Layout").
final class NewLayoutTests: XCTestCase {
    private let grid = Grid(columns: 5, rows: 3)

    private func sources(_ config: HostConfig) -> [DashboardSource: Int] {
        var count: [DashboardSource: Int] = [:]
        for control in config.pages.flatMap(\.controls) {
            if let show = control.show { count[show, default: 0] += 1 }
        }
        return count
    }

    // MARK: The default

    func testDefaultHasNeedsYouOnHomeAndNoTokenOrMacPage() throws {
        let config = HostConfig.defaultConfig
        XCTAssertNoThrow(try config.validate(grid: grid))
        XCTAssertEqual(config.pages.map(\.pageID), ["ana", "claude", "audio", "muzik", "main", "apps"])
        let home = config.pages[0]
        XCTAssertEqual(home.controls.first?.show, .homeNeedsYou)
        XCTAssertTrue(home.controls.allSatisfy { $0.show != nil }, "no app keys on Home")
        let count = sources(config)
        XCTAssertNil(count[.claudeTokenRate])
        XCTAssertNil(count[.clock])
        for source in [DashboardSource.macCPU, .macMemory, .macGPU, .macNetwork, .macTopApps, .weather,
                       .calendarNext] {
            XCTAssertEqual(count[source], 1, "\(source)")
        }
        // Now Playing (Home stack + Music page) and the Claude rings (Home + Claude page) are shown
        // twice on purpose; everything else once.
        let twice: Set<DashboardSource> = [.mediaNowPlaying, .claudeRings]
        for source in twice { XCTAssertEqual(count[source], 2, "\(source)") }
        XCTAssertEqual(count.filter { !twice.contains($0.key) && $0.value > 1 }.map(\.key), [])
        // Deck holds the app keys and shortcuts, and no page keys.
        let deck = try XCTUnwrap(config.pages.first { $0.pageID == "main" })
        XCTAssertTrue(deck.controls.contains { $0.action == .openApp(bundleID: "com.apple.Safari") })
        for control in config.pages.flatMap(\.controls) {
            if case .page? = control.action { XCTFail("page key: \(control.controlID)") }
        }
        // Every page's layouts fit their variant.
        for page in config.pages { XCTAssertNoThrow(try page.validateLayouts(), page.pageID) }
    }

    func testRemoteTabsOfTheDefault() {
        let layout = HostConfig.defaultConfig.layout(grid: grid)
        let tabs = PageTabs.tabs(for: layout.pages)
        XCTAssertEqual(tabs.map(\.title), ["Home", "Claude", "Audio", "Deck"])
        let withCodex = HostConfig.defaultConfig.addingCodexPage(grid: grid)!.layout(grid: grid)
        XCTAssertEqual(PageTabs.tabs(for: withCodex.pages).map(\.title), ["Home", "AI", "Audio", "Deck"])
    }

    func testCodexPageHasNoTokenTile() {
        let page = CodexPage.page
        XCTAssertFalse(page.controls.contains { $0.show == .codexTokenRate })
        XCTAssertNoThrow(try page.validateLayouts())
        XCTAssertTrue(CodexPage.pageV3.controls.contains { $0.show == .codexTokenRate })
    }

    /// docs/examples/phonebox-config.json is still version 3's default, kept to recognise it.
    func testLayoutV3IsThePhoneboxExample() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/examples/phonebox-config.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("\(url.path) not found: run from a full repo checkout (CI does)")
        }
        XCTAssertEqual(layoutV3ConfigJSON + "\n", try String(contentsOf: url, encoding: .utf8))
    }

    // MARK: Update 4

    private func v3File(codex: Bool = false, autoPages: [AutoPageRule] = []) -> HostConfig {
        var config = HostConfig.layoutV3Config
        config.layoutVersion = 3
        config.settings = HostSettings(allowVPN: true, weatherCity: "Ankara")
        config.autoPages = autoPages
        if codex {
            let i = config.pages.firstIndex { $0.pageID == "claude" }! + 1
            config.pages.insert(CodexPage.pageV3, at: i)
        }
        return config
    }

    func testUntouchedV3FileGetsTheNewDefault() {
        let rule = AutoPageRule(when: .mediaPlaying, page: "muzik")
        let (updated, added) = v3File(autoPages: [rule]).addingMissingLayouts(grid: grid)
        XCTAssertEqual(added, ["default pages (five tabs)"])
        XCTAssertEqual(updated.pages, HostConfig.defaultConfig.pages)
        XCTAssertEqual(updated.settings, v3File().settings, "settings stay")
        XCTAssertEqual(updated.autoPages, [rule])
        XCTAssertEqual(updated.layoutVersion, 4)
        XCTAssertNoThrow(try updated.validate(grid: grid))
        XCTAssertEqual(updated.addingMissingLayouts(grid: grid).config, updated, "runs once")
    }

    func testUntouchedV3FileWithCodexKeepsTheCodexPage() {
        let (updated, _) = v3File(codex: true).addingMissingLayouts(grid: grid)
        XCTAssertEqual(updated.pages.map(\.pageID), ["ana", "claude", "codex", "audio", "muzik", "main", "apps"])
        XCTAssertEqual(updated.pages[2], CodexPage.page)
    }

    func testVersion2DefaultAlsoMoves() {
        var old = v3File()
        let i = old.pages.firstIndex { $0.pageID == "claude" }!
        old.pages[i] = DashboardLayouts.claudePageV2
        old.layoutVersion = 2
        let (updated, added) = old.addingMissingLayouts(grid: grid)
        XCTAssertEqual(added, ["default pages (five tabs)"])
        XCTAssertEqual(updated.pages, HostConfig.defaultConfig.pages)
    }

    func testEditedV3FileIsLeftAlone() {
        var renamed = v3File()
        renamed.pages[0].title = "Start"
        var codex = v3File(codex: true)
        codex.pages[2].title = "My Codex"
        let rule = v3File(autoPages: [AutoPageRule(when: .appFront, app: "com.apple.Xcode", page: "durum")])
        for old in [renamed, codex, rule] {
            let (updated, added) = old.addingMissingLayouts(grid: grid)
            XCTAssertEqual(updated.pages, old.pages)
            XCTAssertEqual(added, [])
            XCTAssertEqual(updated.layoutVersion, 4)
        }
    }

    // MARK: Use New Layout

    /// Drops layout entries of controls no longer on the page.
    private func pruneLayouts(_ page: inout PageConfig) {
        let ids = Set(page.controls.map(\.controlID))
        for v in page.layouts.keys { page.layouts[v] = page.layouts[v]?.filter { ids.contains($0.key) } }
    }

    func testEditedFileMovesItsOwnKeysToDeck() throws {
        var old = v3File(codex: true, autoPages: [
            AutoPageRule(when: .appFront, app: "com.apple.Xcode", page: "durum"),
            AutoPageRule(when: .mediaPlaying, page: "muzik"),
            AutoPageRule(when: .appFront, app: "com.figma.Desktop", page: "mine"),
        ])
        // A key of the user's on Home, one on the old Mac page, a page key and a duplicate of a
        // default key; a page of the user's own.
        old.pages[0].controls.removeAll { $0.controlID == "calculator" }
        old.pages[0].controls.append(ControlConfig(controlID: "xcode", kind: .key, col: 4, row: 2, title: "Xcode",
                                                   action: .openApp(bundleID: "com.apple.dt.Xcode")))
        let mac = old.pages.firstIndex { $0.pageID == "durum" }!
        old.pages[mac].controls.append(ControlConfig(controlID: "calculator", kind: .key, col: 4, row: 2,
                                                     title: "Browser", action: .openApp(bundleID: "org.mozilla.firefox")))
        old.pages[mac].controls.removeAll { $0.controlID == "durumEnCokCPU" }
        old.pages[mac].controls.append(ControlConfig(controlID: "toMine", kind: .key, col: 4, row: 0,
                                                     title: "Mine ›", action: .page(.go(pageID: "mine"))))
        old.pages[mac].controls.append(ControlConfig(controlID: "spot2", kind: .key, col: 4, row: 1,
                                                     title: "Spot", action: .keyboardShortcut(
                                                        KeyboardShortcut(keyCode: 49, modifiers: [.command]))))
        pruneLayouts(&old.pages[0])
        pruneLayouts(&old.pages[mac])
        let mine = PageConfig(pageID: "mine", title: "Mine", controls: [
            ControlConfig(controlID: "figma", kind: .key, col: 0, row: 0, action: .openApp(bundleID: "com.figma.Desktop")),
        ])
        old.pages.append(mine)
        XCTAssertNoThrow(try old.validate(grid: grid))

        let result = try old.usingNewLayout(grid: grid)
        let config = result.config
        XCTAssertNoThrow(try config.validate(grid: grid))
        XCTAssertEqual(config.pages.map(\.pageID), ["ana", "claude", "codex", "audio", "muzik", "main", "apps", "mine"])
        XCTAssertEqual(config.pages[2], CodexPage.page)
        XCTAssertEqual(config.pages.last, mine, "the user's own page stays as it is")
        XCTAssertEqual(result.movedKeys, ["Xcode", "Browser"])
        XCTAssertEqual(result.droppedControls, ["Mine ›"])
        XCTAssertEqual(result.removedRules, 1)
        XCTAssertEqual(config.autoPages.map(\.page), ["muzik", "mine"])
        XCTAssertEqual(config.settings, old.settings)
        XCTAssertEqual(config.layoutVersion, HostConfig.currentLayoutVersion)
        let deck = try XCTUnwrap(config.pages.first { $0.pageID == "main" })
        let xcode = try XCTUnwrap(deck.controls.first { $0.controlID == "xcode" })
        XCTAssertEqual([xcode.col, xcode.row], [4, 1], "first free cell")
        // Its ID was taken by the default Calculator key: renamed, action kept.
        let browser = try XCTUnwrap(deck.controls.first { $0.action == .openApp(bundleID: "org.mozilla.firefox") })
        XCTAssertEqual(browser.controlID, "calculator2")
        XCTAssertEqual([browser.col, browser.row], [0, 2])
    }

    func testKeysThatDoNotFitAreReported() throws {
        var old = HostConfig.defaultConfig
        let deck = old.pages.firstIndex { $0.pageID == "main" }!
        // Fill the free cells of Deck, then put 2 more keys on Deck at a custom page.
        old.pages[deck].controls.append(ControlConfig(controlID: "k41", kind: .key, col: 4, row: 1,
                                                      action: .openApp(bundleID: "a.k41")))
        for col in 0 ..< 5 {
            old.pages[deck].controls.append(ControlConfig(controlID: "k\(col)2", kind: .key, col: col, row: 2,
                                                          action: .openApp(bundleID: "a.k\(col)2")))
        }
        XCTAssertNoThrow(try old.validate(grid: grid))
        let result = try old.usingNewLayout(grid: grid)
        XCTAssertEqual(result.movedKeys.count, 6)
        XCTAssertEqual(result.droppedControls, [])
        // Running it on today's default changes nothing.
        let again = try HostConfig.defaultConfig.usingNewLayout(grid: grid)
        XCTAssertEqual(again.config.pages, HostConfig.defaultConfig.pages)
        XCTAssertEqual(again.movedKeys, [])
    }

    func testFullDeckDropsTheRest() throws {
        var old = HostConfig.layoutV3Config
        let home = old.pages.firstIndex { $0.pageID == "ana" }!
        // Home's dock row: 5 own keys; old Deck (main) row 1 and 2: 9 own keys. Default Deck has 6
        // free cells.
        old.pages[home].controls.removeAll { $0.row == 2 && $0.show == nil }
        for col in 0 ..< 5 {
            old.pages[home].controls.append(ControlConfig(controlID: "h\(col)", kind: .key, col: col, row: 2,
                                                          title: "H\(col)", action: .openApp(bundleID: "h.\(col)")))
        }
        pruneLayouts(&old.pages[home])
        let main = old.pages.firstIndex { $0.pageID == "main" }!
        for i in 0 ..< 9 {
            let col = (i + 1) % 5, row = 1 + (i + 1) / 5
            old.pages[main].controls.append(ControlConfig(controlID: "m\(i)", kind: .key, col: col, row: row,
                                                          title: "M\(i)", action: .openApp(bundleID: "m.\(i)")))
        }
        XCTAssertNoThrow(try old.validate(grid: grid))
        let result = try old.usingNewLayout(grid: grid)
        XCTAssertEqual(result.movedKeys, ["H0", "H1", "H2", "H3", "H4", "M0"])
        XCTAssertEqual(result.droppedControls, (1 ..< 9).map { "M\($0)" })
        XCTAssertNoThrow(try result.config.validate(grid: grid))
    }

    // Tiles the user added to a replaced page, a page key to the old Mac page on a kept page, and
    // a second Apps page are removed and listed; running it again changes nothing more.
    func testTilesPageKeysAndDynamicPagesAreListed() throws {
        var old = HostConfig.layoutV3Config
        let mac = old.pages.firstIndex { $0.pageID == "durum" }!
        old.pages[mac].controls.removeAll { $0.controlID == "durumEnCokCPU" }
        pruneLayouts(&old.pages[mac])
        old.pages[mac].controls.append(ControlConfig(controlID: "p", kind: .key, col: 4, row: 0, title: "Build",
                                                     show: .push, push: "build"))
        old.pages.append(PageConfig(pageID: "mine", title: "Mine", controls: [
            ControlConfig(controlID: "toMac", kind: .key, col: 0, row: 0, title: "Mac ›",
                          action: .page(.go(pageID: "durum"))),
            ControlConfig(controlID: "fig", kind: .key, col: 1, row: 0, action: .openApp(bundleID: "com.figma.Desktop")),
        ]))
        old.pages.removeAll { $0.pageID == "apps" }
        old.pages.append(PageConfig(pageID: "windows", title: "Windows", controls: [], dynamic: .apps))
        XCTAssertNoThrow(try old.validate(grid: grid))
        let result = try old.usingNewLayout(grid: grid)
        XCTAssertEqual(result.droppedControls, ["Build", "Mac ›"])
        XCTAssertEqual(result.removedPages, ["Windows"])
        let mine = try XCTUnwrap(result.config.pages.first { $0.pageID == "mine" })
        XCTAssertEqual(mine.controls.map(\.controlID), ["fig"])
        XCTAssertNoThrow(try result.config.validate(grid: grid))
        let again = try result.config.usingNewLayout(grid: grid)
        XCTAssertEqual(again.config, result.config)
        XCTAssertEqual(again.movedKeys + again.droppedControls + again.removedPages, [])
    }

    func testInvalidResultThrowsTheReason() {
        var old = HostConfig.layoutV3Config
        // The user's own page uses a control ID of the new Home.
        old.pages.append(PageConfig(pageID: "mine", title: "Mine", controls: [
            ControlConfig(controlID: "anaIhtiyac", kind: .key, col: 0, row: 0, action: .system(.lockScreen)),
        ]))
        XCTAssertThrowsError(try old.usingNewLayout(grid: grid)) { error in
            XCTAssertEqual(error as? ConfigError, .duplicateControlID("anaIhtiyac"))
        }
    }
}
