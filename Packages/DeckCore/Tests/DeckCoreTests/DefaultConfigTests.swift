import XCTest
@testable import DeckCore

/// The first-launch config and the update of an untouched earlier sample (DefaultConfig.swift,
/// config.md "Layouts after an update").
final class DefaultConfigTests: XCTestCase {
    private let grid = Grid(columns: 5, rows: 3)

    /// What earlier versions wrote at first launch: the sample, encoded, with no `layoutVersion`.
    private func legacyFile(autoPages: [AutoPageRule] = [], edit: ((inout [PageConfig]) -> Void)? = nil)
        throws -> HostConfig {
        var pages = HostConfig.legacySamplePages
        edit?(&pages)
        let written = HostConfig(pages: pages, settings: HostSettings(allowVPN: true, weatherCity: "Ankara"),
                                 autoPages: autoPages)
        return try HostConfig.decode(written.encoded())
    }

    func testDefaultIsTheExampleFileByteForByte() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/examples/phonebox-config.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("\(url.path) not found: run from a full repo checkout (CI does)")
        }
        let file = try String(contentsOf: url, encoding: .utf8)
        // A multi-line literal leaves out the file's last newline.
        XCTAssertEqual(defaultConfigJSON + "\n", file,
                       "regenerate the example with pano-layout.py and paste it into DefaultConfig.swift")
    }

    func testDefaultLoadsAtTheCurrentVersion() throws {
        let config = HostConfig.defaultConfig
        XCTAssertNoThrow(try config.validate(grid: grid))
        XCTAssertEqual(config.pages.map(\.title), ["Home", "Claude", "Mac", "Music", "Deck", "Apps", "Audio"])
        XCTAssertEqual(config.layoutVersion, HostConfig.currentLayoutVersion)
        XCTAssertFalse(config.needsLayoutUpdate)
        XCTAssertEqual(config.addingMissingLayouts(grid: grid).added, [])
    }

    func testUntouchedSampleGetsTheDefaultPages() throws {
        var old = try legacyFile(autoPages: [AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "audio")])
        // Written by a build with only update 1 (its first launch stamped 1), or by an older one (0).
        old.layoutVersion = 1
        XCTAssertTrue(old.needsLayoutUpdate)
        let (updated, added) = old.addingMissingLayouts(grid: grid)
        XCTAssertEqual(added.first, "default pages")
        XCTAssertEqual(updated.pages, HostConfig.defaultConfig.pages)
        XCTAssertEqual(updated.settings, old.settings, "settings stay")
        XCTAssertEqual(updated.autoPages, old.autoPages)
        XCTAssertEqual(updated.layoutVersion, HostConfig.currentLayoutVersion)
        XCTAssertNoThrow(try updated.validate(grid: grid))
    }

    // One changed title, a removed key or a rule to the old Media page: the user's file, left alone.
    func testEditedSampleIsLeftAlone() throws {
        let renamed = try legacyFile { $0[0].controls[0].title = "Browser" }
        let removed = try legacyFile { $0[1].controls.removeLast() }
        let rule = try legacyFile(autoPages: [AutoPageRule(when: .appFront, app: "com.apple.Music",
                                                           page: "media")])
        for old in [renamed, removed, rule] {
            let (updated, added) = old.addingMissingLayouts(grid: grid)
            XCTAssertEqual(updated.pages, old.pages)
            XCTAssertEqual(added, [])
            XCTAssertFalse(old.hasDashboardPages, "the host does not rewrite such a file")
        }
    }

    // A file already at version 2 (the user kept the sample on purpose after the update) stays.
    func testRunsOnlyOnce() throws {
        var old = try legacyFile()
        old.layoutVersion = HostConfig.currentLayoutVersion
        XCTAssertEqual(old.addingMissingLayouts(grid: grid).config, old)
    }
}
