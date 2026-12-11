import XCTest
@testable import DeckCore

/// Late async tool hooks ordered by the hook's own time (security.md 5.4, Codex finding B5).
final class ClaudeSessionsOrderTests: XCTestCase {
    private let now: Double = 1_800_000_000

    /// An event that Claude Code ran at `ran` (whole seconds, as the script sends it).
    private func event(_ kind: ClaudeHookEvent.Kind, ran: Double, type: String? = nil,
                       session: String = "s1") -> ClaudeHookEvent {
        ClaudeHookEvent(sessionID: session, kind: kind, notificationType: type, time: ran.rounded(.down))
    }

    private func status(_ t: ClaudeSessionTracker, _ id: String = "s1") -> ClaudeSessionStatus? {
        t.sessions[id]?.status
    }

    func testParseReadsTime() {
        let body = #"{"session_id":"a-1","hook_event_name":"Stop","notification_type":"","cwd":"x","#
            + #""time":1800000000}"#
        XCTAssertEqual(ClaudeHookEvent.parse(Data(body.utf8))?.time, 1_800_000_000)
        for bad in [#""1800000000""#, "0", "-5", "null"] {
            let b = #"{"session_id":"a-1","hook_event_name":"Stop","time":"# + bad + "}"
            let e = ClaudeHookEvent.parse(Data(b.utf8))
            XCTAssertNotNil(e, bad)
            XCTAssertNil(e?.time, bad)
        }
        let old = #"{"session_id":"a-1","hook_event_name":"Stop","notification_type":"","cwd":"x"}"#
        XCTAssertNil(ClaudeHookEvent.parse(Data(old.utf8))?.time)
    }

    /// SessionEnd at t=10, tool events run before it arrive 0.5, 1.1 and 3 s later.
    func testLateToolEventsNeverReviveAnEndedSession() {
        for delay in [0.5, 1.1, 3, 30, 600] {
            var t = ClaudeSessionTracker()
            t.apply(event(.userPromptSubmit, ran: now), at: now)
            t.apply(event(.postToolUse, ran: now + 9), at: now + 9)
            t.apply(event(.sessionEnd, ran: now + 10), at: now + 10)
            t.apply(event(.postToolUse, ran: now + 9.5), at: now + 10 + delay)
            t.apply(event(.preToolUse, ran: now + 9.5), at: now + 10 + delay)
            XCTAssertNil(t.sessions["s1"], "delay \(delay)")
            XCTAssertEqual(t.list(now: now + 10 + delay).count, 0, "delay \(delay)")
        }
    }

    func testResumeAfterSessionEndStillWorks() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit, ran: now), at: now)
        t.apply(event(.sessionEnd, ran: now + 10), at: now + 10)
        t.apply(event(.sessionStart, ran: now + 20), at: now + 20)
        XCTAssertEqual(status(t), .idle)
        // A late tool event from before the end still does not count.
        t.apply(event(.postToolUse, ran: now + 9), at: now + 21)
        XCTAssertEqual(status(t), .idle)
        t.apply(event(.userPromptSubmit, ran: now + 22), at: now + 22)
        t.apply(event(.preToolUse, ran: now + 23), at: now + 23)
        XCTAssertEqual(status(t), .running)
    }

    func testPromptAfterEndStartsTheSessionAgain() {
        var t = ClaudeSessionTracker()
        t.apply(event(.sessionEnd, ran: now), at: now)
        t.apply(event(.userPromptSubmit, ran: now + 0.2), at: now + 0.2)
        XCTAssertEqual(status(t), .running)
    }

    func testLateToolEventAfterStopKeepsIdleHoweverLate() {
        for delay in [0.3, 1.5, 3, 20] {
            var t = ClaudeSessionTracker()
            t.apply(event(.userPromptSubmit, ran: now), at: now)
            t.apply(event(.stop, ran: now + 5), at: now + 5)
            t.apply(event(.postToolUse, ran: now + 4), at: now + 5 + delay)
            XCTAssertEqual(status(t), .idle, "delay \(delay)")
            XCTAssertEqual(t.sessions["s1"]?.since, now + 5)
            XCTAssertEqual(t.sessions["s1"]?.lastSeen, now + 5 + delay)
        }
    }

    func testLatePreToolUseAfterPermissionPromptKeepsWaiting() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit, ran: now), at: now)
        t.apply(event(.notification, ran: now + 8, type: "permission_prompt"), at: now + 8)
        // The PreToolUse of the tool being asked about, run at +2, arrives 1.5 s late.
        t.apply(event(.preToolUse, ran: now + 2), at: now + 9.5)
        XCTAssertEqual(status(t), .waiting)
        // Approved: the tool runs and its PostToolUse moves the session back to running.
        t.apply(event(.postToolUse, ran: now + 12), at: now + 12.2)
        XCTAssertEqual(status(t), .running)
    }

    func testSameSecondCountsAsBefore() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit, ran: now), at: now)
        t.apply(event(.stop, ran: now + 5.9), at: now + 5.9)
        t.apply(event(.postToolUse, ran: now + 5.1), at: now + 6.5)
        XCTAssertEqual(status(t), .idle)
    }

    func testNewToolActivityAfterStopIsNotHeldBack() {
        var t = ClaudeSessionTracker()
        t.apply(event(.stop, ran: now), at: now)
        t.apply(event(.preToolUse, ran: now + 1), at: now + 1.2)
        XCTAssertEqual(status(t), .running)
        t.apply(event(.stop, ran: now + 3), at: now + 3)
        t.apply(event(.userPromptSubmit, ran: now + 3.2), at: now + 3.2)
        XCTAssertEqual(status(t), .running)
    }

    func testUntrustedTimeIsClamped() {
        var t = ClaudeSessionTracker()
        // A time in the future counts as now; a tool event run later than the clamp still moves.
        t.apply(event(.stop, ran: now + 10_000), at: now)
        t.apply(event(.preToolUse, ran: now + 2), at: now + 2)
        XCTAssertEqual(status(t), .running)
        // A time far in the past counts as a minute ago: older than the Stop, so late.
        t.apply(event(.stop, ran: now + 3), at: now + 3)
        t.apply(event(.postToolUse, ran: 1), at: now + 4)
        XCTAssertEqual(status(t), .idle)
    }

    /// Mac asleep between the script's `date` and `curl`: the event arrives minutes late.
    func testToolEventMoreThanAMinuteLateKeepsTheState() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit, ran: now), at: now)
        t.apply(event(.stop, ran: now + 10), at: now + 10)
        t.apply(event(.postToolUse, ran: now + 9), at: now + 100)
        XCTAssertEqual(status(t), .idle)
        t.apply(event(.userPromptSubmit, ran: now + 200), at: now + 200)
        t.apply(event(.notification, ran: now + 208, type: "permission_prompt"), at: now + 208)
        t.apply(event(.preToolUse, ran: now + 202), at: now + 400)
        XCTAssertEqual(status(t), .waiting)
    }

    func testEndedSessionsAreBounded() {
        var t = ClaudeSessionTracker()
        let n = ClaudeSessionTracker.maxEnded + 10
        for i in 0..<n {
            t.apply(event(.sessionEnd, ran: now + Double(i), session: "e\(i)"), at: now + Double(i))
        }
        // The newest ended sessions are still remembered.
        t.apply(event(.postToolUse, ran: now, session: "e\(n - 1)"), at: now + Double(n))
        XCTAssertNil(t.sessions["e\(n - 1)"])
        // The oldest were dropped: a tool event can start them as unknown sessions again.
        t.apply(event(.postToolUse, ran: now + Double(n), session: "e0"), at: now + Double(n))
        XCTAssertEqual(status(t, "e0"), .running)
        // Remembered ends expire with the stale time.
        let later = now + Double(n) + ClaudeSessionTracker.staleAfter + 1
        t.apply(event(.postToolUse, ran: later, session: "e\(n - 1)"), at: later)
        XCTAssertEqual(status(t, "e\(n - 1)"), .running)
    }
}
