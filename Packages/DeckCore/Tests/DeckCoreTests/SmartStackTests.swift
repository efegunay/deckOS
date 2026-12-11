import XCTest
@testable import DeckCore

/// Smart stacks (protocol.md 7.6 "Yığın"): config rules, raise, front selection with the
/// 15 s touch grace, and touch classification.
final class SmartStackTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    func key(_ id: String, col: Int = 3, row: Int = 0, w: Int = 2, h: Int = 2, stack: String? = "sag",
             show: DashboardSource? = .weather, kind: ControlKind = .key) -> ControlConfig {
        ControlConfig(controlID: id, kind: kind, col: col, row: row, colSpan: w, rowSpan: h, show: show, stack: stack)
    }

    func config(_ controls: [ControlConfig]) -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: controls)])
    }

    // MARK: Config rules

    func testValidStackLoadsAndReachesTheLayout() throws {
        let c = config([key("a", show: .mediaNowPlaying), key("b", show: .claudeSessionList), key("c"),
                        key("x", col: 0, stack: nil, show: nil)])
        XCTAssertNoThrow(try c.validate(grid: grid))
        let layout = c.layout(grid: grid)
        XCTAssertEqual(layout.pages[0].controls.map(\.stack), ["sag", "sag", "sag", nil])
        let groups = SmartStack.groups(in: layout.pages[0].controls)
        XCTAssertEqual(groups.map(\.name), ["sag"])
        XCTAssertEqual(groups[0].members.map(\.controlID), ["a", "b", "c"])
        // Round trip through JSON keeps `stack`; an unstacked control has no key for it.
        let data = try JSONEncoder().encode(layout.pages[0].controls[3])
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("stack"))
        let decoded = try HostConfig.decode(c.encoded())
        XCTAssertEqual(decoded.pages[0].controls[0].stack, "sag")
    }

    func testBrokenStacksAreRefused() {
        func refused(_ controls: [ControlConfig], line: UInt = #line) {
            XCTAssertThrowsError(try config(controls).validate(grid: grid), line: line) {
                XCTAssertEqual($0 as? ConfigError, .invalidStack(pageID: "p", stack: controls.first { $0.stack != nil }!.stack!),
                               line: line)
            }
        }
        refused([key("a")])                                                   // one member
        refused((0..<7).map { key("k\($0)") })                                // seven
        refused([key("a"), key("b", col: 2)])                                 // different slot
        refused([key("a"), key("b", w: 1)])                                   // different size
        refused([key("a"), key("b", show: nil, kind: .fader)])                // not a key
        refused([key("a", stack: "bad name"), key("b", stack: "bad name")])   // name
        refused([key("a", stack: String(repeating: "x", count: 33)), key("b", stack: String(repeating: "x", count: 33))])
        // Another control partly inside the slot.
        refused([key("a"), key("b"), key("x", col: 4, row: 1, w: 1, h: 2, stack: nil, show: nil)])
        refused([key("a"), key("b"), key("x", col: 2, row: 0, w: 2, h: 1, stack: nil, show: nil)])
    }

    func testRemoteIgnoresABrokenStack() {
        let controls = [key("a"), key("b", col: 1)].map(\.layout)
        XCTAssertTrue(SmartStack.groups(in: controls).isEmpty)
    }

    // MARK: raise from the host

    func testHostRaisesOnlyStackedSessionAndMusicTiles() {
        let c = config([key("a", show: .mediaNowPlaying), key("b", show: .claudeSessionList), key("c"),
                        key("lone", col: 0, stack: nil, show: .claudeSessionList)])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: c, grid: grid,
                            app: AppInfo(name: "DeckHost", version: "0.1.0", build: "1"))
        XCTAssertNil(core.controlStates()["b"]?.raise)
        core.dashboard.sessions = [ClaudeSessionInfo(sessionID: "s", folder: "x", status: .waiting, since: 0, lastSeen: 0)]
        var states = core.controlStates()
        XCTAssertEqual(states["b"]?.raise, true)
        XCTAssertNil(states["lone"]?.raise, "not in a stack")
        XCTAssertNil(states["a"]?.raise)
        _ = core.dashboard.nowPlaying.update(NowPlayingSample(app: .music, status: .playing, title: "Şarkı"), now: 1)
        states = core.controlStates()
        XCTAssertEqual(states["a"]?.raise, true)
        XCTAssertNil(states["c"]?.raise)
        let patch = ControlStatePatch(diff: states["a"]!, ControlState())
        XCTAssertEqual(patch.raise, .delete)
    }

    // MARK: Front selection

    func testFrontIsFirstRaisedElseFirst() {
        XCTAssertEqual(SmartStack(members: ["a", "b", "c"], raised: []).front, "a")
        XCTAssertEqual(SmartStack(members: ["a", "b", "c"], raised: ["c", "b"]).front, "b")
    }

    func testTurnWithoutWrap() {
        var s = SmartStack(members: ["a", "b"], raised: [])
        XCTAssertFalse(s.turn(-1, now: 0))
        XCTAssertTrue(s.turn(1, now: 0))
        XCTAssertEqual(s.front, "b")
        XCTAssertFalse(s.turn(1, now: 0))
    }

    func testRisingEdgeTurnsAndFallingEdgeStays() {
        var s = SmartStack(members: ["a", "b", "c"], raised: [])
        XCTAssertTrue(s.update(raised: ["c"], now: 100))
        XCTAssertEqual(s.front, "c")
        XCTAssertFalse(s.update(raised: [], now: 101))
        XCTAssertEqual(s.front, "c", "falling edge keeps the tile")
        s.turn(-1, now: 102)
        XCTAssertFalse(s.update(raised: [], now: 200))
        XCTAssertEqual(s.front, "b")
        // Still raised, no new edge: the user's choice stays.
        var t = SmartStack(members: ["a", "b"], raised: ["b"])
        t.turn(-1, now: 0)
        XCTAssertFalse(t.update(raised: ["b"], now: 100))
        XCTAssertEqual(t.front, "a")
    }

    func testTouchGraceDelaysTheTurn() {
        var s = SmartStack(members: ["a", "b"], raised: [])
        s.touched(now: 100)
        XCTAssertFalse(s.update(raised: ["b"], now: 105))
        XCTAssertEqual(s.nextDue, 115)
        XCTAssertFalse(s.tick(now: 114))
        s.touched(now: 112)                         // another press pushes it back
        XCTAssertFalse(s.tick(now: 120))
        XCTAssertTrue(s.tick(now: 127))
        XCTAssertEqual(s.front, "b")
        XCTAssertNil(s.nextDue)
        // Raise ended before the grace ran out: nothing happens.
        var t = SmartStack(members: ["a", "b"], raised: [])
        t.turn(0, now: 100)
        t.update(raised: ["b"], now: 101)
        t.update(raised: [], now: 102)
        XCTAssertFalse(t.tick(now: 200))
        XCTAssertEqual(t.front, "a")
    }

    func testStacksFollowSnapshotsAndPatches() throws {
        func view(revision: Int, raised: Bool) -> RemoteViewState {
            let controls = [key("a"), key("b")].map(\.layout)
            let layout = Layout(grid: grid, pages: [PageLayout(pageID: "p", title: "P", controls: controls)],
                                currentPageID: "p")
            return RemoteViewState(snapshot: SnapshotBody(epoch: "e", revision: revision, layoutRevision: 1,
                                                          layout: layout,
                                                          states: ["b": ControlState(raise: raised ? true : nil)]))
        }
        var stacks = SmartStacks()
        stacks.update(view(revision: 1, raised: false), now: 0)
        let k = try XCTUnwrap(stacks.key(of: "b", pageID: "p"))
        XCTAssertEqual(stacks.stacks[k]?.front, "a")
        XCTAssertTrue(stacks.update(view(revision: 2, raised: true), now: 50))
        XCTAssertEqual(stacks.stacks[k]?.front, "b")
        XCTAssertTrue(stacks.turn(k, -1, now: 60))
        stacks.update(view(revision: 3, raised: true), now: 61)
        XCTAssertEqual(stacks.stacks[k]?.front, "a", "no new edge")
        // A new snapshot starts over: the raised tile is in front again.
        stacks.update(view(revision: 1, raised: true), now: 62)
        XCTAssertEqual(stacks.stacks[k]?.front, "b")
    }

    // MARK: Touch classification

    func testTap() {
        var t = StackTouch(start: 10)
        XCTAssertEqual(t.move(dx: 3, dy: 2, now: 10.1), [])
        XCTAssertEqual(t.end(dx: 4, dy: 2, now: 10.15), [.down(t: 10), .up])
    }

    func testHoldSendsDownAtStartTimeAndSurvivesMoves() {
        var t = StackTouch(start: 10)
        XCTAssertEqual(t.tick(now: 10.2), [])
        XCTAssertEqual(t.tick(now: 10.3), [.down(t: 10)])
        XCTAssertTrue(t.isHolding)
        XCTAssertEqual(t.move(dx: 50, dy: 0, now: 11), [])
        XCTAssertEqual(t.end(dx: 50, dy: 0, now: 12), [.up])
    }

    func testMoveAfterHoldDelayWithoutTickIsAHold() {
        var t = StackTouch(start: 10)
        XCTAssertEqual(t.move(dx: 40, dy: 0, now: 10.5), [.down(t: 10)])
        XCTAssertEqual(t.end(dx: 40, dy: 0, now: 11), [.up])
    }

    func testSwipesSendNoInput() {
        var v = StackTouch(start: 0)
        XCTAssertEqual(v.move(dx: 2, dy: -15, now: 0.1), [])
        XCTAssertTrue(v.isSwipe)
        XCTAssertEqual(v.tick(now: 0.5), [])
        XCTAssertEqual(v.end(dx: 5, dy: -60, now: 0.6), [.swipe(.up)])
        var h = StackTouch(start: 0)
        XCTAssertEqual(h.end(dx: 90, dy: 10, now: 0.1), [.swipe(.right)], "a flick with no move event")
        var d = StackTouch(start: 0)
        _ = d.move(dx: 0, dy: 20, now: 0.05)
        XCTAssertEqual(d.end(dx: 0, dy: 40, now: 0.1), [.swipe(.down)])
        XCTAssertEqual(d.end(dx: 0, dy: 40, now: 0.2), [], "ended once")
    }
}

/// Review follow-up: two rising edges inside the touch grace.
final class SmartStackGraceOrderTests: XCTestCase {
    func testEarlierMemberWinsWhenTwoRiseDuringTheGrace() {
        var s = SmartStack(members: ["a", "b", "c"], raised: [])
        s.touched(now: 0)
        s.update(raised: ["b"], now: 1)
        s.update(raised: ["b", "c"], now: 2)
        XCTAssertTrue(s.tick(now: 15))
        XCTAssertEqual(s.front, "b")
        var t = SmartStack(members: ["a", "b", "c"], raised: [])
        t.touched(now: 0)
        t.update(raised: ["c"], now: 1)
        t.update(raised: ["b", "c"], now: 2)
        XCTAssertTrue(t.tick(now: 15))
        XCTAssertEqual(t.front, "b")
    }
}
