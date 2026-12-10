import XCTest
@testable import DeckCore

/// Claude Code session list from Claude Code hooks (protocol.md 7.6, security.md 5.4).
final class ClaudeSessionsTests: XCTestCase {
    let now: Double = 1_796_918_400

    func hook(_ event: String, session: String = "s1", cwd: String? = "/Users/efe/deckOS",
              type: String? = nil, extra: String = "") -> Data {
        var fields = ["\"session_id\":\"\(session)\"", "\"hook_event_name\":\"\(event)\""]
        if let cwd { fields.append("\"cwd\":\"\(cwd)\"") }
        if let type { fields.append("\"notification_type\":\"\(type)\"") }
        if !extra.isEmpty { fields.append(extra) }
        return Data(("{" + fields.joined(separator: ",") + "}").utf8)
    }

    func event(_ e: String, session: String = "s1", cwd: String? = "/Users/efe/deckOS",
               type: String? = nil) -> ClaudeHookEvent {
        ClaudeHookEvent.parse(hook(e, session: session, cwd: cwd, type: type))!
    }

    // MARK: Parsing

    func testParseKeepsOnlyFolderNameAndIgnoresContent() throws {
        let data = hook("PreToolUse", extra: #""tool_input":{"command":"rm -rf /"},"transcript_path":"/x/t.jsonl""#)
        let e = try XCTUnwrap(ClaudeHookEvent.parse(data))
        XCTAssertEqual(e, ClaudeHookEvent(sessionID: "s1", kind: .preToolUse, folder: "deckOS"))
    }

    func testParseRejectsBadInput() {
        XCTAssertNil(ClaudeHookEvent.parse(Data("not json".utf8)))
        XCTAssertNil(ClaudeHookEvent.parse(hook("Stop", session: "../etc")), "session id charset")
        XCTAssertNil(ClaudeHookEvent.parse(hook("Stop", session: String(repeating: "a", count: 65))))
        XCTAssertNil(ClaudeHookEvent.parse(hook("SubagentStop")), "event we do not use")
        XCTAssertNil(ClaudeHookEvent.parse(Data(#"{"session_id":5,"hook_event_name":"Stop"}"#.utf8)))
        // A wrong-typed cwd is dropped, the event stays.
        let e = ClaudeHookEvent.parse(Data(#"{"session_id":"s","hook_event_name":"Stop","cwd":true}"#.utf8))
        XCTAssertEqual(e?.folder, nil)
        XCTAssertEqual(e?.kind, .stop)
    }

    func testFolderNameIsCleanedAndShort() {
        XCTAssertNil(event("Stop", cwd: "/").folder)
        XCTAssertEqual(event("Stop", cwd: "/a/b/").folder, "b")
        let long = "/x/" + String(repeating: "k", count: 50)
        XCTAssertEqual(event("Stop", cwd: long).folder?.count, ClaudeHookEvent.maxFolderLength)
        XCTAssertEqual(ClaudeHookEvent.parse(hook("Stop", cwd: "/x/a\\u0007b"))?.folder, "ab")
    }

    // MARK: Tracker

    func testStatusFollowsHooks() {
        var t = ClaudeSessionTracker()
        t.apply(event("SessionStart"), at: now)
        XCTAssertEqual(t.sessions["s1"]?.status, .idle)
        t.apply(event("UserPromptSubmit"), at: now + 10)
        XCTAssertEqual(t.sessions["s1"]?.status, .running)
        t.apply(event("Notification", type: "permission_prompt"), at: now + 20)
        XCTAssertEqual(t.sessions["s1"]?.status, .waiting)
        XCTAssertEqual(t.sessions["s1"]?.since, now + 20)
        t.apply(event("Notification", type: "auth_success"), at: now + 25)
        XCTAssertEqual(t.sessions["s1"]?.status, .waiting, "other notifications change nothing")
        XCTAssertEqual(t.sessions["s1"]?.since, now + 20)
        t.apply(event("PostToolUse"), at: now + 30)
        XCTAssertEqual(t.sessions["s1"]?.status, .running)
        t.apply(event("PreToolUse"), at: now + 31)
        XCTAssertEqual(t.sessions["s1"]?.since, now + 30, "same status keeps its start")
        t.apply(event("Stop"), at: now + 40)
        XCTAssertEqual(t.sessions["s1"]?.status, .idle)
        t.apply(event("SessionEnd"), at: now + 50)
        XCTAssertNil(t.sessions["s1"])
        XCTAssertTrue(t.hasData)
    }

    func testListOrderStaleAndCap() {
        var t = ClaudeSessionTracker()
        t.apply(event("Stop", session: "idle"), at: now)
        t.apply(event("UserPromptSubmit", session: "run"), at: now + 5)
        t.apply(event("Notification", session: "wait", type: "permission_prompt"), at: now + 9)
        XCTAssertEqual(t.list(now: now + 10).map(\.sessionID), ["wait", "run", "idle"])
        XCTAssertEqual(t.list(now: now + ClaudeSessionTracker.staleAfter + 6).map(\.sessionID), ["wait"])

        var full = ClaudeSessionTracker()
        for i in 0..<(ClaudeSessionTracker.maxSessions + 5) {
            full.apply(event("Stop", session: "s\(i)"), at: now)
        }
        XCTAssertEqual(full.sessions.count, ClaudeSessionTracker.maxSessions)
    }

    // MARK: Tile

    func testSessionListTile() throws {
        var t = ClaudeSessionTracker()
        t.apply(event("Notification", session: "a", cwd: "/p/deckOS", type: "permission_prompt"), at: now - 180)
        t.apply(event("UserPromptSubmit", session: "b", cwd: "/p/mixr"), at: now - 30)
        t.apply(event("Stop", session: "c", cwd: nil), at: now - 3_900)
        let d = DashboardState(now: now, sessions: t.list(now: now))
        let s = d.state(for: .claudeSessionList, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.title, "Claude oturumları")
        XCTAssertEqual(s.subtitle, "1 bekliyor\n1 çalışıyor · 1 boşta")
        XCTAssertEqual(s.rows, [TileRow(label: "deckOS", status: "waiting", detail: "3 dk"),
                                TileRow(label: "mixr", status: "running", detail: "<1 dk"),
                                TileRow(label: "Adsız oturum", status: "idle", detail: "1 sa 5 dk")])
    }

    func testSessionListSingleStatusHasOneLine() {
        var t = ClaudeSessionTracker()
        t.apply(event("UserPromptSubmit", session: "a"), at: now)
        t.apply(event("UserPromptSubmit", session: "b"), at: now)
        let s = DashboardState(now: now, sessions: t.list(now: now))
            .state(for: .claudeSessionList, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.subtitle, "2 çalışıyor")
    }

    func testSessionListEmptyStates() {
        let none = DashboardState().state(for: .claudeSessionList, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(none.subtitle, "Veri bekleniyor")
        let empty = DashboardState(sessions: []).state(for: .claudeSessionList, title: nil, overVPN: false,
                                                       pairedDevices: 1)
        XCTAssertEqual(empty.subtitle, "Oturum yok")
        XCTAssertNil(empty.rows)
    }

    func testDuration() {
        XCTAssertEqual(DashboardState.duration(-5), "<1 dk")
        XCTAssertEqual(DashboardState.duration(59), "<1 dk")
        XCTAssertEqual(DashboardState.duration(3_600), "1 sa")
        XCTAssertEqual(DashboardState.duration(2 * 86_400 + 5), "2 g")
    }

    func testRowsCapAndPatchCoding() throws {
        var t = ClaudeSessionTracker()
        for i in 0..<9 { t.apply(event("Stop", session: "s\(i)"), at: now) }
        let s = DashboardState(now: now, sessions: t.list(now: now))
            .state(for: .claudeSessionList, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.rows?.count, ControlState.maxRows)

        let old = ControlState(title: "A", rows: [TileRow(label: "x", status: "idle")])
        let new = ControlState(title: "A", rows: [TileRow(label: "x", status: "waiting", detail: "1 dk")])
        let data = try JSONEncoder().encode(ControlStatePatch(diff: old, new))
        let decoded = try JSONDecoder().decode(ControlStatePatch.self, from: data)
        XCTAssertEqual(old.applying(decoded), new)
    }

    func testHooksPathRouting() throws {
        let body = "{}"
        let text = "POST /v1/claude/hooks HTTP/1.1\r\nHost: 127.0.0.1:4318\r\nContent-Type: application/json\r\n"
            + "Content-Length: \(body.utf8.count)\r\n\r\n\(body)"
        guard case .request(let r) = LocalHTTP.parse(Data(text.utf8)) else { return XCTFail("unparsed") }
        let both: Set<String> = [LocalHTTP.metricsPath, LocalHTTP.hooksPath]
        XCTAssertNil(LocalHTTP.checkLocalRequest(r, port: 4318, paths: both))
        XCTAssertEqual(LocalHTTP.checkMetricsRequest(r, port: 4318), 404)
    }
}
