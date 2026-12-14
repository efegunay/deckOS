import XCTest
@testable import DeckCore

final class FinalCutShuttleDownshiftTests: XCTestCase {
    func testDownshiftKeepsPlaybackInTheSameDirectionUntilRelease() {
        let directions: [(FinalCutShuttle.Direction, FinalCutKey, FinalCutKey)] = [
            (.forward, .forward, .forwardHalfSpeed),
            (.reverse, .reverse, .reverseHalfSpeed),
        ]

        for (direction, play, halfSpeed) in directions {
            var shuttle = FinalCutShuttle(direction: direction, anchorY: 500, supportsHalfSpeed: true)
            XCTAssertEqual(shuttle.move(y: 350, now: 1), Array(repeating: play, count: 6))
            XCTAssertEqual(shuttle.move(y: 380, now: 1.1), [halfSpeed] + Array(repeating: play, count: 5))
            XCTAssertEqual(shuttle.level, 5)
            XCTAssertEqual(shuttle.move(y: 530, now: 1.2), [halfSpeed, play])
            XCTAssertEqual(shuttle.level, 1)
            XCTAssertEqual(shuttle.stop(), [.stop])
        }
    }

    func testHalfSpeedBindingsUseOptionWithTheDirectionKey() {
        XCTAssertEqual(FinalCutKey.forwardHalfSpeed.shortcut, KeyboardShortcut(keyCode: 37, modifiers: [.option]))
        XCTAssertEqual(FinalCutKey.reverseHalfSpeed.shortcut, KeyboardShortcut(keyCode: 38, modifiers: [.option]))
    }
}
