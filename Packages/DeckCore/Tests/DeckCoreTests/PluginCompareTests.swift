import XCTest
@testable import DeckCore

final class PluginCompareTests: XCTestCase {
    typealias K = FLEQParamKey

    func testHistoryUndoRedo() {
        var h = PluginHistory<String>()
        XCTAssertNil(h.undo())
        h.record([PluginChange(key: "gain", old: 0.5, new: 0.6)])
        h.record([PluginChange(key: "freq", old: 0.2, new: 0.2)])  // unchanged: dropped
        XCTAssertEqual(h.undoStack.count, 1)
        h.record([PluginChange(key: "gain", old: 0.6, new: 0.7), PluginChange(key: "gain", old: 0.7, new: 0.8)])
        XCTAssertEqual(h.undo(), ["gain": 0.6])
        XCTAssertEqual(h.undo(), ["gain": 0.5])
        XCTAssertFalse(h.canUndo)
        XCTAssertEqual(h.redo(), ["gain": 0.6])
        h.record([PluginChange(key: "q", old: 0.1, new: 0.3)])
        XCTAssertFalse(h.canRedo, "a new change drops redo")
    }

    func testHistoryLimit() {
        var h = PluginHistory<Int>()
        for i in 0..<(PluginHistory<Int>.limit + 10) { h.record([PluginChange(key: i, old: 0, new: 1)]) }
        XCTAssertEqual(h.undoStack.count, PluginHistory<Int>.limit)
        XCTAssertEqual(h.undoStack.first?.first?.key, 10)
    }

    func testSnapshotWritesOnlyDifferences() {
        let s = PluginSnapshot(["a": 0.5, "b": 0.25, "c": 1])
        XCTAssertEqual(s.writes(from: ["a": 0.5, "b": 0.3]), ["b": 0.25, "c": 1])
        XCTAssertEqual(s.writes(from: ["a": 0.5 + 1e-6, "b": 0.25, "c": 1, "d": 0]), [:])
    }

    func testABSwitching() {
        var ab = PluginAB<String>()
        // First switch to B copies A: nothing to send.
        XCTAssertEqual(ab.switchTo(.b, current: ["g": 0.5]), [:])
        XCTAssertEqual(ab.active, .b)
        XCTAssertFalse(ab.otherDiffers(current: ["g": 0.5]))
        // Edit B, go back to A: A's value comes back.
        XCTAssertEqual(ab.switchTo(.a, current: ["g": 0.7]), ["g": 0.5])
        XCTAssertTrue(ab.otherDiffers(current: ["g": 0.5]))
        XCTAssertEqual(ab.switchTo(.a, current: ["g": 0.5]), [:], "already on A")
        XCTAssertEqual(ab.switchTo(.b, current: ["g": 0.5]), ["g": 0.7])
        ab.copyToOther(current: ["g": 0.7])
        XCTAssertEqual(ab.switchTo(.a, current: ["g": 0.7]), [:])
    }

    func testNoteNames() {
        XCTAssertEqual(PluginNote.name(hz: 440), "A4")
        XCTAssertEqual(PluginNote.name(hz: 261.6256), "C4")
        XCTAssertEqual(PluginNote.name(hz: 3100), "G7 −20¢")
        XCTAssertEqual(PluginNote.name(hz: 30), "B0 −49¢")
        XCTAssertEqual(PluginNote.name(hz: 0), "")
        XCTAssertEqual(PluginNote.snapped(hz: 3100), 3135.96, accuracy: 0.01)
    }

    func testScrubGetsFinerOffTheField() {
        XCTAssertEqual(PluginScrub.delta(dx: 100, width: 200, offField: 0), 0.25, accuracy: 1e-9)
        XCTAssertEqual(PluginScrub.delta(dx: 100, width: 200, offField: 60), 0.125, accuracy: 1e-9)
        XCTAssertEqual(PluginScrub.delta(dx: 100, width: 200, offField: -6000), 0.025, accuracy: 1e-9)
        XCTAssertEqual(PluginScrub.delta(dx: 100, width: 0, offField: 0), 0)
    }

    // MARK: EQ

    let t = FLEQTemplate.proQ4

    private func v(_ field: FLEQField, _ real: Double) -> Double { t.fields[field]!.scale.value(ofReal: real) }

    func testEQNudges() throws {
        let f = v(.frequency, 1000)
        XCTAssertEqual(t.fields[.frequency]!.scale.real(try XCTUnwrap(FLEQCompare.nudged(t, .frequency, f, steps: 12)))!,
                       2000, accuracy: 0.01)
        XCTAssertEqual(t.fields[.gain]!.scale.real(try XCTUnwrap(FLEQCompare.nudged(t, .gain, v(.gain, 3), steps: -1)))!,
                       2.5, accuracy: 1e-9)
        XCTAssertEqual(t.fields[.q]!.scale.real(try XCTUnwrap(FLEQCompare.nudged(t, .q, v(.q, 1), steps: 6)))!,
                       2, accuracy: 1e-9)
        XCTAssertEqual(FLEQCompare.nudged(t, .gain, v(.gain, 30), steps: 1), 1, "clamped")
        XCTAssertNil(FLEQCompare.nudged(t, .shape, 0.5, steps: 1))
        let snapped = try XCTUnwrap(FLEQCompare.snappedToNote(t, v(.frequency, 3100)))
        XCTAssertEqual(FLEQCompare.note(t, snapped), "G7")
    }

    func testEQSnapshotValues() {
        let bands: [Int: FLEQBand] = [
            0: FLEQBand(used: true, enabled: true, values: [.frequency: 0.3, .gain: 0.5, .q: 0.5, .shape: 0, .solo: 1]),
            2: FLEQBand(used: true, enabled: false, values: [.frequency: 0.6]),
            3: FLEQBand(used: false, enabled: true, values: [.frequency: 0.9]),
        ]
        let values = FLEQCompare.values(t, bands: bands, gainScale: 0.5, output: nil)
        XCTAssertEqual(values[.band(0, .enabled)], 1)
        XCTAssertEqual(values[.band(0, .frequency)], 0.3)
        XCTAssertNil(values[.band(0, .solo)], "solo is not a setting")
        XCTAssertEqual(values[.band(2, .enabled)], 0)
        XCTAssertEqual(values[.band(3, .enabled)], 0, "unused band")
        XCTAssertNil(values[.band(3, .frequency)])
        XCTAssertEqual(values[.band(23, .enabled)], 0)
        XCTAssertEqual(values[.global(.gainScale)], 0.5)
        XCTAssertNil(values[.global(.output)])
    }

    func testEQSendableOnlyToUsedBandsAndKnownKeys() {
        let writes: [K: Double] = [
            .band(0, .gain): 0.6, .band(1, .gain): 0.6, .band(0, .used): 1, .band(0, .solo): 1,
            .global(.output): 0.5, .global(.bypass): 1, .band(0, .q): 1.5, .band(0, .frequency): .nan,
        ]
        XCTAssertEqual(FLEQCompare.sendable(writes, t, used: [0]), [.band(0, .gain): 0.6, .global(.output): 0.5])
    }

    func testEQABRecallTurnsOffBandAddedSince() {
        var ab = PluginAB<K>()
        let before = FLEQCompare.values(t, bands: [0: FLEQBand(used: true, values: [.gain: 0.5])],
                                        gainScale: 0.5, output: 0.5)
        _ = ab.switchTo(.b, current: before)
        let now = FLEQCompare.values(t, bands: [0: FLEQBand(used: true, values: [.gain: 0.7]),
                                                1: FLEQBand(used: true, values: [.gain: 0.6])],
                                     gainScale: 0.5, output: 0.5)
        let writes = FLEQCompare.sendable(ab.switchTo(.a, current: now), t, used: [0, 1])
        XCTAssertEqual(writes, [.band(0, .gain): 0.5, .band(1, .enabled): 0])
    }
}
