import XCTest
@testable import DeckCore

/// Editing automatic page rules from the Mac panel (config.md "Automatic Pages").
final class AutoPagesEditingTests: XCTestCase {
    let base = HostConfig(pages: [
        PageConfig(pageID: "ana", title: "Home", controls: []),
        PageConfig(pageID: "claude", title: "Claude", controls: []),
        PageConfig(pageID: "muzik", title: "Music", controls: []),
    ])

    func testAddKeepsOrderAndSurvivesTheFile() throws {
        let c = try base
            .applying(.add(AutoPageRule(when: .claudeWaiting, page: "claude")))
            .applying(.add(AutoPageRule(when: .appFront, app: " us.zoom.xos ", page: "ana")))
            .applying(.add(AutoPageRule(when: .mediaPlaying, page: "muzik")))
        XCTAssertEqual(c.autoPages, [AutoPageRule(when: .claudeWaiting, page: "claude"),
                                     AutoPageRule(when: .appFront, app: "us.zoom.xos", page: "ana"),
                                     AutoPageRule(when: .mediaPlaying, page: "muzik")])
        XCTAssertEqual(try HostConfig.decode(c.encoded()).autoPages, c.autoPages)
        XCTAssertEqual(c.pages, base.pages, "nothing else changes")
    }

    func testAddRefusesBadRules() {
        func refused(_ rule: AutoPageRule, _ error: AutoPageEditError, on config: HostConfig? = nil,
                     line: UInt = #line) {
            XCTAssertThrowsError(try (config ?? base).applying(.add(rule)), line: line) {
                XCTAssertEqual($0 as? AutoPageEditError, error, line: line)
            }
        }
        refused(AutoPageRule(when: .claudeWaiting, page: "missing"), .unknownPage("missing"))
        refused(AutoPageRule(when: .claudeWaiting, page: "deckos.appMenu"), .unknownPage("deckos.appMenu"))
        refused(AutoPageRule(when: .appFront, page: "ana"), .badApp)
        refused(AutoPageRule(when: .appFront, app: "zoom", page: "ana"), .badApp)
        refused(AutoPageRule(when: .appFront, app: "com.x;rm -rf", page: "ana"), .badApp)
        refused(AutoPageRule(when: .mediaPlaying, app: "com.apple.Music", page: "ana"), .badApp)
        let one = try! base.applying(.add(AutoPageRule(when: .mediaPlaying, page: "muzik")))
        refused(AutoPageRule(when: .mediaPlaying, page: "ana"), .duplicate, on: one)
        var full = base
        full.autoPages = (0..<AutoPages.maxRules).map {
            AutoPageRule(when: .appFront, app: "com.example.a\($0)", page: "ana")
        }
        refused(AutoPageRule(when: .claudeWaiting, page: "claude"), .tooManyRules, on: full)
    }

    func testRemoveAndMove() throws {
        var c = base
        c.autoPages = [AutoPageRule(when: .claudeWaiting, page: "claude"),
                       AutoPageRule(when: .mediaPlaying, page: "muzik")]
        let moved = try c.applying(.move(index: 1, by: -1))
        XCTAssertEqual(moved.autoPages.map(\.when), [.mediaPlaying, .claudeWaiting])
        XCTAssertEqual(try c.applying(.remove(index: 0)).autoPages.map(\.when), [.mediaPlaying])
        for edit in [AutoPageEdit.remove(index: 2), .move(index: 0, by: -1), .move(index: 1, by: 1),
                     .move(index: 0, by: 2)] {
            XCTAssertThrowsError(try c.applying(edit)) { XCTAssertEqual($0 as? AutoPageEditError, .badIndex) }
        }
    }

    func testIdleHomeMinutes() throws {
        XCTAssertEqual(try base.applying(.idleHome(minutes: 0)).settings.idleHomeMinutes, 0)
        XCTAssertEqual(try base.applying(.idleHome(minutes: 15)).settings.idleHomeMinutes, 15)
        XCTAssertThrowsError(try base.applying(.idleHome(minutes: -1)))
        XCTAssertThrowsError(try base.applying(.idleHome(minutes: AutoPages.maxIdleHomeMinutes + 1)))
        XCTAssertTrue(AutoPages.idleHomeChoices.allSatisfy { (0...AutoPages.maxIdleHomeMinutes).contains($0) })
    }

    func testBundleIDCheck() {
        XCTAssertTrue(AutoPages.isBundleID("us.zoom.xos"))
        XCTAssertTrue(AutoPages.isBundleID("com.microsoft.VSCode"))
        for bad in ["", "zoom", ".com.x", "com.x.", "com x.y", "com/x.y", "çom.x"] {
            XCTAssertFalse(AutoPages.isBundleID(bad), bad)
        }
    }
}
