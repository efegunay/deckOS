import XCTest
@testable import DeckCore

/// The EQ page of the FL Studio Plugin area (FLStudioEQ.swift, protocol.md 7.5, security.md 5.13).
final class FLStudioEQTests: XCTestCase {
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

    /// SysEx 13 for a used band: frequency, gain, Q, shape, slope, stereo as 0...1.
    static func band(_ target: FLPluginTarget, _ b: UInt8, enabled: Bool = true, _ values: [Double?]) -> [UInt32] {
        sysEx([13, UInt8(target.index), UInt8(target.slotByte), b, enabled ? 3 : 1] + values.flatMap(part))
    }

    private func states(_ core: HostCore) -> [String: ControlState] {
        core.controlStates().filter { $0.key.hasPrefix("deckos.flStudio.plugin.eq") }
            .reduce(into: [:]) { $0[String($1.key.dropFirst("deckos.flStudio.plugin.".count))] = $1.value }
    }

    private func midi(_ messages: [OutputMessage]) -> [[UInt8]] {
        messages.compactMap { if case .midi(let b) = $0 { return b } else { return nil } }
    }

    // MARK: Values

    func testScalesMatchWhatWasMeasured() {
        let f = t.fields
        // FL Studio's 0.6 wrote +6 dB; its 0.4349 read as Pro-Q's own 8.35 (log2 Hz).
        XCTAssertEqual(try XCTUnwrap(f[.gain]?.scale.real(0.6)), 6, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(f[.frequency]?.scale.real(0.4349)), pow(2, 8.35), accuracy: 2, "text rounded to 0.01")
        XCTAssertEqual(try XCTUnwrap(f[.frequency]?.scale.real(0)), 10, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(f[.frequency]?.scale.real(1)), 30000, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(f[.frequency]?.scale.value(ofReal: 1000)), (log2(1000) - 3.321928) / 11.550746,
                       accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(f[.q]?.scale.real(0.5)), 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(f[.q]?.scale.real(0)), 0.025, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(f[.q]?.scale.real(1)), 40, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(f[.slope]?.scale.real(0.25)), 15, accuracy: 1e-9, "2.5 of 10 is 15 dB/oct")
        XCTAssertEqual(f[.slope]?.scale.real(0.2), 12)
        XCTAssertNil(f[.slope]?.scale.real(1), "Brickwall")
        XCTAssertEqual(f[.shape]?.scale.real(1.0 / 9), 1)
        XCTAssertEqual(f[.stereo]?.scale.value(ofChoice: 3), 0.75)
        XCTAssertEqual(t.outputDB(0.75), 18, accuracy: 1e-9)
        XCTAssertEqual(t.outputDB(0), -.infinity)
        XCTAssertEqual(t.paramName(band: 23, .stereo), "Band 24 Stereo Placement")
        XCTAssertEqual(FLEQTemplate.matching("FabFilter Pro-Q 4"), t)
        XCTAssertNil(FLEQTemplate.matching("Pro-Q 3"), "only the plug-in measured")
    }

    func testTexts() {
        XCTAssertEqual(FLStudioEQ.text(t, .frequency, t.fields[.frequency]!.scale.value(ofReal: 3100)), "3.10 kHz")
        XCTAssertEqual(FLStudioEQ.text(t, .frequency, t.fields[.frequency]!.scale.value(ofReal: 220)), "220 Hz")
        XCTAssertEqual(FLStudioEQ.text(t, .gain, 0.5 + 3.5 / 60), "+3.5 dB")
        XCTAssertEqual(FLStudioEQ.text(t, .q, 0.5), "1.00")
        XCTAssertEqual(FLStudioEQ.text(t, .shape, 2.0 / 9), "Low Cut")
        XCTAssertEqual(FLStudioEQ.text(t, .slope, 0.4), "24 dB/oct")
        XCTAssertEqual(FLStudioEQ.text(t, .slope, 1), "Brickwall")
        XCTAssertEqual(FLStudioEQ.text(t, .stereo, 1), "Side")
        XCTAssertEqual(FLStudioEQ.text(t, .gain, nil), "")
    }

    // MARK: Curve

    func testCurveShapes() {
        func band(_ shape: FLEQShape, _ hz: Double = 1000, gain: Double = 0, q: Double = 0.7071,
                  slope: Double? = 12) -> FLEQFilter {
            FLEQFilter(shape: shape, frequency: hz, gain: gain, q: q, slope: slope)
        }
        XCTAssertEqual(FLEQCurve.gain(band(.bell, gain: 6, q: 2), at: 1000), 6, accuracy: 1e-6)
        XCTAssertEqual(FLEQCurve.gain(band(.bell, gain: -9, q: 2), at: 1000), -9, accuracy: 1e-6)
        XCTAssertEqual(FLEQCurve.gain(band(.bell, gain: 6, q: 2), at: 20), 0, accuracy: 0.05, "far away: flat")
        XCTAssertEqual(FLEQCurve.gain(band(.lowCut), at: 1000), -3.01, accuracy: 0.01)
        XCTAssertEqual(FLEQCurve.gain(band(.lowCut), at: 20000), 0, accuracy: 0.01)
        // 12 dB/oct: ten octaves down is 120 dB down; 24 dB/oct twice that.
        XCTAssertEqual(FLEQCurve.gain(band(.lowCut), at: 1000 / 1024), -120.4, accuracy: 0.2)
        XCTAssertEqual(FLEQCurve.gain(band(.lowCut, slope: 24), at: 1000 / 1024), -240.8, accuracy: 0.5)
        XCTAssertEqual(FLEQCurve.gain(band(.highCut, slope: 6), at: 1000), -3.01, accuracy: 0.01)
        XCTAssertEqual(FLEQCurve.gain(band(.lowCut, slope: 0), at: 100), 0, "0 dB/oct does nothing")
        XCTAssertLessThan(FLEQCurve.gain(band(.highCut, slope: nil), at: 1200), -20, "Brickwall")
        XCTAssertEqual(FLEQCurve.gain(band(.highShelf, gain: 4), at: 20000), 4, accuracy: 0.05)
        XCTAssertEqual(FLEQCurve.gain(band(.highShelf, gain: 4), at: 1000), 2, accuracy: 0.01)
        XCTAssertEqual(FLEQCurve.gain(band(.lowShelf, gain: -6), at: 20), -6, accuracy: 0.05)
        XCTAssertLessThan(FLEQCurve.gain(band(.notch, q: 4), at: 1000), -60)
        XCTAssertEqual(FLEQCurve.gain(band(.bandPass, q: 1), at: 1000), 0, accuracy: 1e-6)
        XCTAssertEqual(FLEQCurve.gain(band(.tiltShelf, gain: 6), at: 20000), 3, accuracy: 0.1)
        XCTAssertEqual(FLEQCurve.gain(band(.tiltShelf, gain: 6), at: 20), -3, accuracy: 0.1)
        XCTAssertEqual(FLEQCurve.gain(band(.flatTilt, gain: 6), at: 1000), 0, accuracy: 1e-9)
        XCTAssertEqual(FLEQCurve.gain(band(.allPass, gain: 6), at: 1000), 0)
    }

    /// Read off Pro-Q 4's own display (FL Studio, 2026-12-16) for the same band values.
    func testCurveMatchesProQDisplay() {
        let bell = FLEQFilter(shape: .bell, frequency: 235, gain: -19.4, q: 0.76, slope: 12)
        XCTAssertEqual(FLEQCurve.gain(bell, at: 100), -9.6, accuracy: 0.6)
        XCTAssertEqual(FLEQCurve.gain(bell, at: 1000), -4.4, accuracy: 0.6)
        let cut = FLEQFilter(shape: .lowCut, frequency: 160, gain: 0, q: 0.72, slope: 20)
        XCTAssertEqual(FLEQCurve.gain(cut, at: 160), -5.5, accuracy: 0.6)
        XCTAssertEqual(FLEQCurve.gain(cut, at: 100), -16.4, accuracy: 1.2)
        XCTAssertEqual(FLEQCurve.gain(cut, at: 50), -33.5, accuracy: 1.2)
    }

    func testResponseSumsScalesAndAddsOutput() {
        let bands = [FLEQFilter(shape: .bell, frequency: 100, gain: 6, q: 4, slope: 12),
                     FLEQFilter(shape: .bell, frequency: 5000, gain: -4, q: 4, slope: 12),
                     FLEQFilter(shape: .lowCut, frequency: 20, gain: 12, q: 0.7071, slope: 12)]
        let r = FLEQCurve.response(bands, gainScale: 0.5, outputDB: 1, at: [100, 5000])
        XCTAssertEqual(r[0], 1 + 3, accuracy: 0.05, "gains halved, cuts are not")
        XCTAssertEqual(r[1], 1 - 2, accuracy: 0.05)
        XCTAssertEqual(FLEQCurve.frequencies(3, low: 10, high: 1000), [10, 100, 1000])
        // From the page's 0...1 values: shape and slope are choices.
        let filter = try? XCTUnwrap(FLEQFilter(t, values: [.shape: 0, .frequency: 0.5, .gain: 0.6, .q: 0.5, .slope: 0.4]))
        XCTAssertEqual(filter?.shape, .bell)
        XCTAssertEqual(filter?.gain ?? 0, 6, accuracy: 1e-9)
        XCTAssertEqual(filter?.slope, 24)
        XCTAssertNil(FLEQFilter(t, values: [.shape: 0, .gain: 0.5, .q: 0.5]), "no frequency: not drawn")
    }

    // MARK: From FL Studio

    func testReportsBecomeThePage() throws {
        let core = try core()
        var words = FLStudioPluginTests.header(proQ, "Pro-Q 4", named: 600, flags: 2)
        XCTAssertTrue(core.receiveFLStudio(words, now: 1))
        XCTAssertEqual(states(core)["eq"]?.hidden, true, "the name alone is not enough: the script reports bands")

        words = Self.band(proQ, 0, [0.5, 0.6, 0.5, 0, 0.2, 0.5])
        words += Self.sysEx([13, 1, 0, 1, 0])  // band 2 not used
        words += Self.band(proQ, 2, enabled: false, [0.3, nil, 0.5, 2.0 / 9, 0.4, 0.5])
        words += Self.sysEx([14, 1, 0, 1] + Self.part(0.5) + Self.part(0.75) + Self.part(2.0 / 3))
        XCTAssertTrue(core.receiveFLStudio(words, now: 2))
        let s = states(core)
        XCTAssertEqual(s["eq"]?.active, true, "bypassed")
        XCTAssertEqual(s["eq"]?.title, "Pro-Q 4")
        XCTAssertEqual(try XCTUnwrap(s["eq"]?.value.flatMap(t.displayRange.scale.real)), 12, accuracy: 0.01,
                       "Pro-Q's display range: the page draws ±12 dB like the plug-in")
        XCTAssertEqual(try XCTUnwrap(s["eq.scale"]?.value), 0.5, accuracy: 1e-4)
        XCTAssertEqual(try XCTUnwrap(s["eq.output"]?.value), 0.75, accuracy: 1e-4)
        XCTAssertEqual(s["eq.0.used"]?.title, "1")
        XCTAssertEqual(s["eq.0.on"]?.active, true)
        XCTAssertEqual(try XCTUnwrap(s["eq.0.gain"]?.value), 0.6, accuracy: 1e-4)
        XCTAssertEqual(s["eq.0.gain"]?.subtitle, "+6.0 dB")
        XCTAssertEqual(s["eq.0.shape"]?.subtitle, "Bell")
        XCTAssertEqual(s["eq.0.slope"]?.subtitle, "12 dB/oct")
        XCTAssertEqual(s["eq.0.stereo"]?.subtitle, "Stereo")
        XCTAssertEqual(s["eq.1.freq"]?.hidden, true)
        XCTAssertEqual(s["eq.1.used"]?.hidden, true)
        XCTAssertNil(s["eq.2.on"]?.active, "off")
        XCTAssertNil(s["eq.2.gain"]?.value, "unknown")
        XCTAssertEqual(s["eq.2.shape"]?.subtitle, "Low Cut")
        XCTAssertEqual(s["eq.23.freq"]?.hidden, true)

        // Untrusted: a band the template does not have, a short or long message, another plug-in.
        for bad in [Self.band(proQ, 24, [0.5, 0.5, 0.5, 0, 0, 0]),
                    Self.sysEx([13, 1, 0, 3, 3, 1, 64]),
                    Self.sysEx([13, 1, 0, 1, 0, 1]),
                    Self.sysEx([13, 1, 0, 3, 4]),
                    Self.sysEx([14, 1, 0, 0, 1, 64, 0]),
                    Self.band(FLPluginTarget(index: 2, slot: 0), 3, [0.5, 0.5, 0.5, 0, 0, 0])] {
            _ = core.receiveFLStudio(bad, now: 3)
        }
        XCTAssertEqual(states(core).filter { $0.value.hidden != true }.keys.sorted(), s.filter { $0.value.hidden != true }.keys.sorted())

        // Another plug-in in front: the page goes until it reports bands.
        _ = core.receiveFLStudio(FLStudioPluginTests.header(proQ, "Pro-L 2"), now: 4)
        XCTAssertEqual(states(core)["eq"]?.hidden, true)
        _ = core.receiveFLStudio(Self.band(proQ, 0, [0.5, 0.5, 0.5, 0, 0, 0]), now: 5)
        XCTAssertEqual(states(core)["eq"]?.hidden, true, "Pro-L 2 has no template")
    }

    // MARK: To FL Studio

    func testMovingAFieldSendsBandFieldAndValue() throws {
        let core = try core()
        _ = core.receiveFLStudio(FLStudioPluginTests.header(proQ, "Pro-Q 4")
            + Self.band(proQ, 3, [0.5, 0.5, 0.5, 0, 0.2, 0.5]), now: 1)
        XCTAssertEqual(midi(core.setFLEQ(3, .gain, proQ, 0.6, now: 2)),
                       [[0xBA, 118, 1], [0xBA, 119, 0], [0xBA, 88, 3], [0xBA, 89, 3], [0xBA, 90, 76], [0xBA, 91, 102]])
        XCTAssertEqual(try XCTUnwrap(states(core)["eq.3.gain"]?.value), 0.6, accuracy: 1e-4, "shown at once")
        XCTAssertTrue(core.setFLEQ(3, .gain, proQ, 0.6, now: 2.01).isEmpty, "the same step")
        // A report already on its way does not move it back; a later one does.
        _ = core.receiveFLStudio(Self.band(proQ, 3, [0.5, 0.5, 0.5, 0, 0.2, 0.5]), now: 2.1)
        XCTAssertEqual(try XCTUnwrap(states(core)["eq.3.gain"]?.value), 0.6, accuracy: 1e-4)
        _ = core.receiveFLStudio(Self.band(proQ, 3, [0.5, 0.55, 0.5, 0, 0.2, 0.5]), now: 3)
        XCTAssertEqual(try XCTUnwrap(states(core)["eq.3.gain"]?.value), 0.55, accuracy: 1e-4)

        // Choices land on a choice: 0.3 of 10 shapes is High Shelf (3/9).
        let shape = midi(core.setFLEQ(3, .shape, proQ, 0.3, now: 4))
        XCTAssertEqual(shape.suffix(3), [[0xBA, 89, 5], [0xBA, 90, 42], [0xBA, 91, 85]])
        XCTAssertEqual(states(core)["eq.3.shape"]?.subtitle, "High Shelf")

        // The on/off key.
        XCTAssertEqual(midi(core.toggleFLEQ(3, proQ, now: 5)).suffix(3), [[0xBA, 89, 1], [0xBA, 90, 0], [0xBA, 91, 0]])
        XCTAssertNil(states(core)["eq.3.on"]?.active)
        XCTAssertEqual(midi(core.toggleFLEQ(3, proQ, now: 6)).suffix(2), [[0xBA, 90, 127], [0xBA, 91, 127]])

        // Not sent: "used", a band not in use, another plug-in, a value that is not a number.
        XCTAssertTrue(core.setFLEQ(3, .used, proQ, 0, now: 7).isEmpty)
        XCTAssertTrue(core.setFLEQ(4, .gain, proQ, 0.7, now: 7).isEmpty)
        XCTAssertTrue(core.setFLEQ(3, .gain, FLPluginTarget(index: 2, slot: 0), 0.7, now: 7).isEmpty)
        XCTAssertTrue(core.toggleFLEQ(4, proQ, now: 7).isEmpty)
        XCTAssertEqual(midi(core.setFLEQ(3, .q, proQ, .nan, now: 8)).suffix(2), [[0xBA, 90, 0], [0xBA, 91, 0]])
    }
}
