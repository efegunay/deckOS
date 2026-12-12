import XCTest
@testable import DeckCore

/// Home's "Needs You" tile (protocol.md 7.6 `home.needsYou`).
final class NeedsYouTests: XCTestCase {
    private func session(_ id: String, _ folder: String?, _ status: ClaudeSessionStatus, since: Double,
                         finishedAt: Double? = nil) -> ClaudeSessionInfo {
        var s = ClaudeSessionInfo(sessionID: id, folder: folder, status: status, since: since, lastSeen: since,
                                  started: 0)
        s.finishedAt = finishedAt
        return s
    }

    private func state(claude: [ClaudeSessionInfo]?, codex: [ClaudeSessionInfo]?, now: Double = 10_000) -> ControlState {
        var d = DashboardState(now: now, sessions: claude)
        if let codex { d.codexActivity = CodexActivitySnapshot(sessions: codex) }
        return d.state(for: .homeNeedsYou, title: nil, overVPN: false, pairedDevices: 1)
    }

    func testSourceDecodesAndHasATitle() throws {
        XCTAssertEqual(DashboardSource(rawValue: "home.needsYou"), .homeNeedsYou)
        XCTAssertEqual(DashboardSource.homeNeedsYou.defaultTitle, "Needs You")
    }

    func testNothingWaiting() {
        let s = state(claude: [session("a", "deckos", .running, since: 9_000)], codex: nil)
        XCTAssertEqual(s.title, "Needs You")
        XCTAssertEqual(s.subtitle, "Nothing waiting")
        XCTAssertEqual(s.rows, [])
        XCTAssertNil(s.badge)
        XCTAssertEqual(state(claude: nil, codex: nil).subtitle, "Nothing waiting")
    }

    func testWaitingFirstFromBothToolsThenFinished() {
        let now = 10_000.0
        let claude = [
            session("a", "deckos", .waiting, since: now - 120),
            session("b", "site", .idle, since: now - 60, finishedAt: now - 60),
            session("c", "old", .idle, since: now - 3_600, finishedAt: now - 3_600),
            session("d", "fresh", .idle, since: now - 30),
            session("e", "busy", .running, since: now - 10),
        ]
        let codex = [
            session("x", "mixr", .waiting, since: now - 600),
            session("y", nil, .idle, since: now - 300, finishedAt: now - 300),
        ]
        let s = state(claude: claude, codex: codex, now: now)
        XCTAssertEqual(s.rows?.map(\.label), ["mixr", "deckos", "site", "Codex"])
        XCTAssertEqual(s.rows?.map(\.tool), ["codex", "claude", "claude", "codex"])
        XCTAssertEqual(s.rows?.map(\.status), ["waiting", "waiting", "done", "done"])
        XCTAssertEqual(s.rows?[0].detail, "Waiting · 10 min")
        XCTAssertEqual(s.rows?[2].detail, "Done · 1 min")
        XCTAssertNil(s.rows?[0].info)
        XCTAssertEqual(s.subtitle, "2 waiting\n2 finished")
        XCTAssertEqual(s.badge, "2")
        XCTAssertTrue(DashboardState(now: now, sessions: claude).raises(.homeNeedsYou))
        XCTAssertFalse(DashboardState(now: now, sessions: [claude[1]]).raises(.homeNeedsYou))
    }

    func testAtMostMaxRows() {
        let many = (0 ..< 10).map { session("s\($0)", "f\($0)", .waiting, since: Double($0)) }
        XCTAssertEqual(state(claude: many, codex: nil).rows?.count, ControlState.maxRows)
    }

    func testTrackerMarksAFinishedTurnOnlyAfterStop() {
        var t = ClaudeSessionTracker()
        t.apply(ClaudeHookEvent(sessionID: "s1", kind: .sessionStart, folder: "deckos"), at: 100)
        XCTAssertNil(t.sessions["s1"]?.finishedAt)
        t.apply(ClaudeHookEvent(sessionID: "s1", kind: .userPromptSubmit), at: 110)
        XCTAssertNil(t.sessions["s1"]?.finishedAt)
        t.apply(ClaudeHookEvent(sessionID: "s1", kind: .stop), at: 200)
        XCTAssertEqual(t.sessions["s1"]?.finishedAt, 200)
        t.apply(ClaudeHookEvent(sessionID: "s1", kind: .userPromptSubmit), at: 300)
        XCTAssertNil(t.sessions["s1"]?.finishedAt)
    }

    func testRowToolRoundTripsAndIsOmittedWhenNil() throws {
        let row = TileRow(label: "deckos", status: "done", detail: "Done · 1 min", tool: "claude")
        let data = try JSONEncoder().encode(row)
        XCTAssertEqual(try JSONDecoder().decode(TileRow.self, from: data), row)
        let plain = String(decoding: try JSONEncoder().encode(TileRow(label: "a", status: "idle")), as: UTF8.self)
        XCTAssertFalse(plain.contains("tool"))
    }
}
