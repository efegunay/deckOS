@testable import DeckCore
import XCTest

/// No Now Playing script goes to an app DeckHost is quitting (security.md 5.6).
final class PlaybackQuitGuardTests: XCTestCase {
    func testAllowsScriptsWithoutQuit() {
        var guardState = PlaybackQuitGuard()
        XCTAssertTrue(guardState.allowsScripts(.music, now: 0))
        XCTAssertTrue(guardState.allowsScripts(.spotify, now: 100))
    }

    func testBlocksWhileQuittingOnlyThatApp() {
        var guardState = PlaybackQuitGuard()
        guardState.quitRequested(.music, now: 100)
        XCTAssertFalse(guardState.allowsScripts(.music, now: 100))
        XCTAssertFalse(guardState.allowsScripts(.music, now: 105))
        XCTAssertTrue(guardState.allowsScripts(.spotify, now: 105))
    }

    func testTerminationKeepsAShortBlock() {
        var guardState = PlaybackQuitGuard()
        guardState.quitRequested(.music, now: 100)
        guardState.terminated(.music, now: 101)
        XCTAssertFalse(guardState.allowsScripts(.music, now: 102.5))
        XCTAssertTrue(guardState.allowsScripts(.music, now: 101 + PlaybackQuitGuard.afterTerminate))
    }

    func testRefusedQuitTimesOut() {
        var guardState = PlaybackQuitGuard()
        guardState.quitRequested(.spotify, now: 0)
        XCTAssertFalse(guardState.allowsScripts(.spotify, now: PlaybackQuitGuard.quitTimeout - 0.1))
        XCTAssertTrue(guardState.allowsScripts(.spotify, now: PlaybackQuitGuard.quitTimeout))
        XCTAssertTrue(guardState.allowsScripts(.spotify, now: PlaybackQuitGuard.quitTimeout + 1))
    }

    func testTerminationWithoutQuitDoesNotBlock() {
        var guardState = PlaybackQuitGuard()
        guardState.terminated(.music, now: 50)
        XCTAssertTrue(guardState.allowsScripts(.music, now: 50))
    }

    func testRelaunchAfterBlockIsReadAgain() {
        var guardState = PlaybackQuitGuard()
        guardState.quitRequested(.music, now: 0)
        guardState.terminated(.music, now: 1)
        XCTAssertTrue(guardState.allowsScripts(.music, now: 4))
        // A later end of the app (the user's own Cmd-Q) does not block again.
        guardState.terminated(.music, now: 20)
        XCTAssertTrue(guardState.allowsScripts(.music, now: 20))
    }
}
