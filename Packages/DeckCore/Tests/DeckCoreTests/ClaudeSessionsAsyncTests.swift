import XCTest
@testable import DeckCore

/// Late async `PreToolUse`/`PostToolUse` hooks (security.md 5.4).
final class ClaudeSessionsAsyncTests: XCTestCase {
    private let now: Double = 1_800_000_000

    private func event(_ kind: ClaudeHookEvent.Kind, type: String? = nil) -> ClaudeHookEvent {
        ClaudeHookEvent(sessionID: "s1", kind: kind, notificationType: type)
    }

    private func status(_ t: ClaudeSessionTracker) -> ClaudeSessionStatus? {
        t.sessions["s1"]?.status
    }

    func testLatePostToolUseAfterStopKeepsIdle() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit), at: now)
        t.apply(event(.stop), at: now + 5)
        t.apply(event(.postToolUse), at: now + 5.3)
        XCTAssertEqual(status(t), .idle)
        XCTAssertEqual(t.sessions["s1"]?.since, now + 5)
        XCTAssertEqual(t.sessions["s1"]?.lastSeen, now + 5.3)
    }

    func testLatePreToolUseAfterPermissionPromptKeepsWaiting() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit), at: now)
        t.apply(event(.notification, type: "permission_prompt"), at: now + 2)
        t.apply(event(.preToolUse), at: now + 2.1)
        XCTAssertEqual(status(t), .waiting)
    }

    func testToolEventAfterWindowMovesBackToRunning() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit), at: now)
        t.apply(event(.notification, type: "permission_prompt"), at: now + 2)
        t.apply(event(.postToolUse), at: now + 3)
        XCTAssertEqual(status(t), .running)
    }

    func testUserPromptSubmitRightAfterStopIsNotHeldBack() {
        var t = ClaudeSessionTracker()
        t.apply(event(.stop), at: now)
        t.apply(event(.userPromptSubmit), at: now + 0.2)
        XCTAssertEqual(status(t), .running)
    }

    func testToolEventStartsUnknownSessionAsRunning() {
        var t = ClaudeSessionTracker()
        t.apply(event(.preToolUse), at: now)
        XCTAssertEqual(status(t), .running)
    }

    func testLateToolEventAfterSessionEndDoesNotReviveSession() {
        var t = ClaudeSessionTracker()
        t.apply(event(.userPromptSubmit), at: now)
        t.apply(event(.sessionEnd), at: now + 5)
        t.apply(event(.postToolUse), at: now + 5.1)
        XCTAssertNil(t.sessions["s1"])
        t.apply(event(.sessionStart), at: now + 5.2)
        XCTAssertEqual(status(t), .idle)
    }

    func testToolEventAfterSessionEndWindowStartsSession() {
        var t = ClaudeSessionTracker()
        t.apply(event(.sessionEnd), at: now)
        t.apply(event(.preToolUse), at: now + 2)
        XCTAssertEqual(status(t), .running)
    }

    func testClockGoingBackDoesNotHoldToolEvents() {
        var t = ClaudeSessionTracker()
        t.apply(event(.stop), at: now)
        t.apply(event(.preToolUse), at: now - 100)
        XCTAssertEqual(status(t), .running)
    }
}
