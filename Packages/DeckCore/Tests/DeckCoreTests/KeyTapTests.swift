import XCTest
@testable import DeckCore

/// Swipe that starts on a key (protocol.md 6.1 "Dokunuş", 7.1 `controls[].tap`): the host marks
/// keys whose action runs once; the remote classifies their touches with `StackTouch`.
final class KeyTapTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    private func layout(_ controls: [ControlConfig], extraPages: [PageConfig] = []) -> Layout {
        HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: controls)] + extraPages)
            .layout(grid: grid)
    }

    func testOneShotActionKeysAreMarkedTap() {
        let l = layout([
            ControlConfig(controlID: "app", kind: .key, col: 0, row: 0, action: .openApp(bundleID: "com.apple.Music")),
            ControlConfig(controlID: "page", kind: .key, col: 1, row: 0, action: .page(.next)),
            ControlConfig(controlID: "mute", kind: .key, col: 2, row: 0, action: .systemMute),
            ControlConfig(controlID: "tile", kind: .key, col: 3, row: 0, action: .mediaKey(.playPause),
                          show: .mediaNowPlaying),
        ])
        XCTAssertEqual(l.pages[0].controls.map(\.tap), [true, true, true, true])
    }

    func testKeysWithoutActionAndFadersAreNotMarked() {
        let l = layout([
            ControlConfig(controlID: "info", kind: .key, col: 0, row: 0, show: .weather),
            ControlConfig(controlID: "vol", kind: .fader, col: 1, row: 0, action: .systemVolume(step: nil)),
            ControlConfig(controlID: "knob", kind: .rotary, col: 2, row: 0, action: .systemVolume(step: nil)),
        ])
        XCTAssertEqual(l.pages[0].controls.map(\.tap), [nil, nil, nil])
    }

    func testEveryCurrentActionRunsOnce() {
        // Until a held action exists (push to talk), every action is one-shot.
        let actions: [Action] = [.openApp(bundleID: "a"), .openURL("https://example.com"), .systemMute,
                                 .mediaKey(.next), .page(.back), .mixrOutputMute, .shell(command: "true")]
        XCTAssertTrue(actions.allSatisfy(\.runsOnce))
    }

    func testDynamicPageKeysAreTapAndFadersAreNot() {
        let l = layout([ControlConfig(controlID: "k", kind: .key, col: 0, row: 0)], extraPages: [
            PageConfig(pageID: "apps", title: "Uygulamalar", controls: [], dynamic: .apps),
            PageConfig(pageID: "audio", title: "Ses", controls: [], dynamic: .audio),
        ])
        let generated = l.pages.dropFirst().flatMap(\.controls)
        XCTAssertFalse(generated.isEmpty)
        let titles: Set = [DynamicSlot.appMenuTitle.controlID, DynamicSlot.audioMenuTitle.controlID]
        for c in generated {
            let expected: Bool? = c.kind == .key && !titles.contains(c.controlID) ? true : nil
            XCTAssertEqual(c.tap, expected, c.controlID)
        }
        XCTAssertNil(l.pages[0].controls[0].tap, "a key without an action")
    }

    func testTapRoundTripsAndIsAbsentWhenNotSet() throws {
        let marked = ControlLayout(controlID: "a", kind: .key, col: 0, row: 0, tap: true)
        let plain = ControlLayout(controlID: "b", kind: .key, col: 1, row: 0)
        XCTAssertEqual(try JSONDecoder().decode(ControlLayout.self, from: JSONEncoder().encode(marked)), marked)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("tap"))
        // An older host's layout has no field: the remote sends `down` at once.
        let old = #"{"controlID":"c","kind":"key","col":0,"row":0,"colSpan":1,"rowSpan":1}"#
        XCTAssertNil(try JSONDecoder().decode(ControlLayout.self, from: Data(old.utf8)).tap)
    }

    // The remote's classification (StackTouch), as used for `tap` keys.

    func testQuickTapSendsDownThenUpWithStartTime() {
        var t = StackTouch(start: 10)
        XCTAssertEqual(t.move(dx: 2, dy: 1, now: 10.05), [])
        XCTAssertEqual(t.end(dx: 2, dy: 1, now: 10.1), [.down(t: 10), .up])
    }

    func testSwipeOnAKeySendsNothing() {
        var t = StackTouch(start: 10)
        XCTAssertEqual(t.move(dx: -40, dy: 3, now: 10.1), [])
        XCTAssertTrue(t.isSwipe)
        XCTAssertEqual(t.tick(now: 10.4), [], "no late down once it is a swipe")
        XCTAssertEqual(t.end(dx: -120, dy: 5, now: 10.3), [.swipe(.left)])
    }

    func testHoldSendsDownAfterDelayAndUpOnLift() {
        var t = StackTouch(start: 10)
        XCTAssertEqual(t.tick(now: 10.2), [])
        XCTAssertEqual(t.tick(now: 10.3), [.down(t: 10)])
        XCTAssertEqual(t.move(dx: -80, dy: 0, now: 10.5), [], "a held key never turns into a swipe")
        XCTAssertFalse(t.isSwipe)
        XCTAssertEqual(t.end(dx: -80, dy: 0, now: 10.6), [.up])
    }
}
