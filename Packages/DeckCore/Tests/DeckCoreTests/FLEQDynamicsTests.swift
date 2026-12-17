import XCTest
@testable import DeckCore

/// Dynamic EQ on the EQ page: Pro-Q's per-band Dynamics Enabled and Dynamic Range (FLStudioEQ.swift,
/// protocol.md 7.5, security.md 5.13).
final class FLEQDynamicsTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let proQ = FLPluginTarget(index: 1, slot: 0)
    let t = FLEQTemplate.proQ4

    private func core() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        return HostCore(hostID: "h", registry: DeviceRegistry(),
                        config: try base.applying(.addTemplate(.flStudioMixer), grid: grid),
                        grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    private static func sysEx(_ data: [UInt8]) -> [UInt32] {
        FLStudioMixerTests.ump([0xF0] + FLStudioFeedback.sysExHeader + data + [0xF7])
    }

    private static func part(_ v: Double?) -> [UInt8] {
        guard let v else { return [0, 0, 0] }
        let s = FLStudioPlugin.step(v)
        return [1, UInt8(s >> 7), UInt8(s & 0x7F)]
    }

    /// SysEx 13 for a used, enabled band with these flags added and these values (6 from an older script, 7 now).
    private func band(_ b: UInt8, flags: UInt8 = 0, _ values: [Double?]) -> [UInt32] {
        Self.sysEx([13, UInt8(proQ.index), UInt8(proQ.slotByte), b, 3 | flags] + values.flatMap(Self.part))
    }

    private func states(_ core: HostCore) -> [String: ControlState] {
        core.controlStates().filter { $0.key.hasPrefix("deckos.flStudio.plugin.eq") }
            .reduce(into: [:]) { $0[String($1.key.dropFirst("deckos.flStudio.plugin.".count))] = $1.value }
    }

    private func midi(_ messages: [OutputMessage]) -> [[UInt8]] {
        messages.compactMap { if case .midi(let b) = $0 { return b } else { return nil } }
    }

    func testProQNamesAndScale() throws {
        XCTAssertEqual(t.fields[.dynamics]?.name, "Dynamics Enabled")
        XCTAssertEqual(t.fields[.dynamicRange]?.name, "Dynamic Range")
        XCTAssertEqual(try XCTUnwrap(t.fields[.dynamicRange]?.scale.real(0.425)), -4.5, accuracy: 1e-9)
        XCTAssertEqual(FLStudioEQ.text(t, .dynamicRange, 0.425), "-4.5 dB")
        XCTAssertEqual(FLStudioEQ.text(t, .dynamics, 1), "On")
        XCTAssertTrue(FLEQField.toggles.contains(.dynamics))
        XCTAssertEqual(FLEQField.valued.last, .dynamicRange, "added at the end: older reports stay readable")
    }

    func testReportsDynamicsAndRange() throws {
        let core = try core()
        _ = core.receiveFLStudio(FLStudioPluginTests.header(proQ, "Pro-Q 4", named: 600, flags: 2), now: 1)
        let words = band(0, flags: 8, [0.5, 0.6, 0.5, 0, 0.2, 0.5, 0.425])
            + band(1, [0.5, 0.5, 0.5, 0, 0.2, 0.5])  // an older script: no Dynamic Range
        XCTAssertTrue(core.receiveFLStudio(words, now: 2))
        let s = states(core)
        XCTAssertEqual(s["eq.0.dyn"]?.active, true)
        XCTAssertEqual(try XCTUnwrap(s["eq.0.dynRange"]?.value), 0.425, accuracy: 1e-4)
        XCTAssertEqual(s["eq.0.dynRange"]?.subtitle, "-4.5 dB")
        XCTAssertEqual(s["eq.1.used"]?.title, "2", "the older report is still read")
        XCTAssertNil(s["eq.1.dyn"]?.active)
        XCTAssertNil(s["eq.1.dynRange"]?.value)

        // Untrusted: unknown flag bits, too many values.
        _ = core.receiveFLStudio(Self.sysEx([UInt8(13), 1, 0, 0, 19] + [Double](repeating: 0.5, count: 7).flatMap(Self.part)),
                                 now: 3)
        _ = core.receiveFLStudio(band(0, [Double](repeating: 0.1, count: 8)), now: 3)
        XCTAssertEqual(states(core)["eq.0.dyn"]?.active, true, "bad reports change nothing")
    }

    func testWritesGoAsTheirFields() throws {
        let core = try core()
        _ = core.receiveFLStudio(FLStudioPluginTests.header(proQ, "Pro-Q 4")
            + band(3, [0.5, 0.5, 0.5, 0, 0.2, 0.5, 0.5]), now: 1)
        // Dynamic Range is field 10, a value like gain.
        let range = midi(core.setFLEQ(3, .dynamicRange, proQ, 0.425, now: 2))
        XCTAssertEqual(range.suffix(3).first, [0xBA, 89, 10])
        XCTAssertEqual(try XCTUnwrap(states(core)["eq.3.dynRange"]?.value), 0.425, accuracy: 1e-4)
        // Dynamics Enabled is field 9, a key.
        XCTAssertEqual(midi(core.toggleFLEQ(3, .dynamics, proQ, now: 3)).suffix(3),
                       [[0xBA, 89, 9], [0xBA, 90, 127], [0xBA, 91, 127]])
        XCTAssertEqual(states(core)["eq.3.dyn"]?.active, true)
        XCTAssertTrue(core.setFLEQ(3, .dynamics, proQ, 1, now: 4).isEmpty, "a key is not a fader")
    }

    func testCompareKeepsDynamics() {
        var band = FLEQBand(used: true, enabled: true, dynamics: true, values: [.gain: 0.6, .dynamicRange: 0.425])
        var values = FLEQCompare.values(t, bands: [0: band], gainScale: nil, output: nil)
        XCTAssertEqual(values[.band(0, .dynamics)], 1)
        XCTAssertEqual(values[.band(0, .dynamicRange)], 0.425)
        band.dynamics = false
        values = FLEQCompare.values(t, bands: [0: band], gainScale: nil, output: nil)
        XCTAssertEqual(values[.band(0, .dynamics)], 0)
        XCTAssertEqual(FLEQCompare.sendable([.band(0, .dynamicRange): 0.4, .band(0, .dynamics): 1], t, used: [0]).count, 2)
        // 0.5 dB a step, like gain.
        let next = try? XCTUnwrap(FLEQCompare.nudged(t, .dynamicRange, 0.425, steps: 1))
        XCTAssertEqual(next.flatMap { t.fields[.dynamicRange]?.scale.real($0) } ?? 0, -4, accuracy: 1e-9)
    }
}
