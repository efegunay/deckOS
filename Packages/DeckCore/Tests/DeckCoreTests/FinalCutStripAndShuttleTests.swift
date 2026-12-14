import XCTest
@testable import DeckCore

final class FinalCutStripAndShuttleTests: XCTestCase {
    func testJogStripPrecisionHeightAndAnchorStability() {
        // Height grows 1:1 upward, stays flat below startY, and keeps the original anchor.
        let base = 60.0
        let maxH = 240.0
        let startY = 500.0
        XCTAssertEqual(FinalCutJogStrip.expandedHeight(baseHeight: base, maxHeight: maxH, startY: startY, currentY: 500), 60)
        XCTAssertEqual(FinalCutJogStrip.expandedHeight(baseHeight: base, maxHeight: maxH, startY: startY, currentY: 440), 120)
        XCTAssertEqual(FinalCutJogStrip.expandedHeight(baseHeight: base, maxHeight: maxH, startY: startY, currentY: 470), 90)
        XCTAssertEqual(FinalCutJogStrip.expandedHeight(baseHeight: base, maxHeight: maxH, startY: startY, currentY: 580), 60)
        // Moving back up while still below startY does not shift the anchor.
        XCTAssertEqual(FinalCutJogStrip.expandedHeight(baseHeight: base, maxHeight: maxH, startY: startY, currentY: 530), 60)
        XCTAssertEqual(FinalCutJogStrip.expandedHeight(baseHeight: base, maxHeight: maxH, startY: startY, currentY: 490), 70)
        XCTAssertEqual(FinalCutJogStrip.precisionScale(height: 120, baseHeight: base), 2.0)

        var strip = FinalCutJogStrip(x: 100, now: 1)
        // Fast scrub at 1x triggers 10-frame jump.
        XCTAssertEqual(strip.move(x: 140, now: 1.02, precisionScale: 1.0), .forwardTen)
        // Rate limit blocks immediate follow-up.
        XCTAssertNil(strip.move(x: 142, now: 1.03, precisionScale: 1.0))
        // At 2.5x precision (detent = 30 pt), small drag is below detent; larger drag fires 1 frame even when fast.
        XCTAssertNil(strip.move(x: 150, now: 1.15, precisionScale: 2.5))
        XCTAssertEqual(strip.move(x: 185, now: 1.25, precisionScale: 2.5), .nextFrame)
        XCTAssertEqual(strip.move(x: 135, now: 1.35, precisionScale: 2.5), .previousFrame)
        XCTAssertNil(strip.move(x: .nan, now: 1.45, precisionScale: 2.5))
    }

    func testJogStripBaseTenFramesAndFineThreshold() {
        XCTAssertFalse(FinalCutJogStrip.isFineMode(precisionScale: 1.0))
        XCTAssertFalse(FinalCutJogStrip.isFineMode(precisionScale: 1.49))
        XCTAssertTrue(FinalCutJogStrip.isFineMode(precisionScale: 1.5))
        XCTAssertFalse(FinalCutJogStrip.isFineMode(precisionScale: .nan))

        // Slow drags at base height and below fine threshold jump 10 frames.
        var strip = FinalCutJogStrip(x: 100, now: 1.0)
        XCTAssertEqual(strip.move(x: 115, now: 1.2, precisionScale: 1.0), .forwardTen)
        XCTAssertEqual(strip.move(x: 95, now: 1.4, precisionScale: 1.4), .backTen)

        // Crossing 1.5x switches to single-frame fine precision.
        XCTAssertEqual(strip.move(x: 120, now: 1.6, precisionScale: 1.5), .nextFrame)
        XCTAssertEqual(strip.move(x: 95, now: 1.8, precisionScale: 1.5), .previousFrame)
    }

    func testShuttleStepsThroughSpeedsWithHysteresisAndStopsOnRelease() {
        XCTAssertEqual(FinalCutKey.stop.shortcut, KeyboardShortcut(keyCode: 40, modifiers: []))
        XCTAssertEqual(FinalCutShuttle.speedMultiplier(forLevel: 0), 0)
        XCTAssertEqual(FinalCutShuttle.speedMultiplier(forLevel: 1), 1)
        XCTAssertEqual(FinalCutShuttle.speedMultiplier(forLevel: 3), 4)
        XCTAssertEqual(FinalCutShuttle.speedMultiplier(forLevel: -6), 32)

        var forward = FinalCutShuttle(direction: .forward, anchorY: 500)
        // Touch-down immediately starts 1x playback; sliding below anchor stays at 1x.
        XCTAssertEqual(forward.move(y: 500, now: 1.0), [.forward])
        XCTAssertEqual(forward.level, 1)
        XCTAssertEqual(forward.move(y: 530, now: 1.1), [])
        XCTAssertEqual(forward.level, 1)

        // Slide upward: level 1 (1x) -> level 3 (4x) adds two more forward taps without stopping.
        XCTAssertEqual(forward.move(y: 448, now: 1.2), [.forward, .forward])
        XCTAssertEqual(forward.level, 3)

        // Small downward jitter below level 3 threshold (52) within hysteresis (6) keeps level 3.
        XCTAssertEqual(forward.move(y: 452, now: 1.3), [])
        XCTAssertEqual(forward.level, 3)

        // Stepping down below hysteresis resets via stop then re-engages level 1.
        XCTAssertEqual(forward.move(y: 490, now: 1.4), [.stop, .forward])
        XCTAssertEqual(forward.level, 1)

        // Releasing stops playback immediately; second stop is a no-op.
        XCTAssertEqual(forward.stop(), [.stop])
        XCTAssertEqual(forward.level, 0)
        XCTAssertEqual(forward.stop(), [])
        XCTAssertEqual(forward.move(y: .nan, now: 1.5), [])

        // Reverse button accelerates upward to 32x and stops on release.
        var reverse = FinalCutShuttle(direction: .reverse, anchorY: 500)
        XCTAssertEqual(reverse.move(y: 350, now: 2.0), Array(repeating: .reverse, count: 6))
        XCTAssertEqual(reverse.level, 6)
        XCTAssertEqual(reverse.stop(), [.stop])
    }

    func testTrimSelectAndZoomBindings() {
        XCTAssertEqual(FinalCutKey.trimStart.shortcut, KeyboardShortcut(keyCode: 33, modifiers: [.option]))
        XCTAssertEqual(FinalCutKey.trimEnd.shortcut, KeyboardShortcut(keyCode: 30, modifiers: [.option]))
        XCTAssertEqual(FinalCutKey.delete.shortcut, KeyboardShortcut(keyCode: 51, modifiers: []))
        XCTAssertEqual(FinalCutKey.selectClip.shortcut, KeyboardShortcut(keyCode: 8, modifiers: []))
        XCTAssertEqual(FinalCutKey.snapping.shortcut, KeyboardShortcut(keyCode: 45, modifiers: []))
        XCTAssertEqual(FinalCutKey.disableClip.shortcut, KeyboardShortcut(keyCode: 9, modifiers: []))
        XCTAssertEqual(FinalCutKey.zoomIn.shortcut, KeyboardShortcut(keyCode: 24, modifiers: [.command]))
        XCTAssertEqual(FinalCutKey.zoomOut.shortcut, KeyboardShortcut(keyCode: 27, modifiers: [.command]))
        XCTAssertEqual(FinalCutKey.zoomToFit.shortcut, KeyboardShortcut(keyCode: 6, modifiers: [.shift]))
    }

    func testShuttleHalfSpeedSelection() {
        var shuttle = FinalCutShuttle(direction: .forward, anchorY: 500,
                                      supportsHalfSpeed: true, allowHalfSpeedSelection: true)
        XCTAssertEqual(shuttle.move(y: 500, now: 1.0), [.forward])
        XCTAssertFalse(shuttle.isHalfSpeed)
        XCTAssertEqual(shuttle.move(y: 520, now: 1.1), [.forwardHalfSpeed])
        XCTAssertTrue(shuttle.isHalfSpeed)
        XCTAssertEqual(shuttle.move(y: 500, now: 1.2), [.forward])
        XCTAssertFalse(shuttle.isHalfSpeed)
        XCTAssertEqual(shuttle.stop(), [.stop])
    }
}
