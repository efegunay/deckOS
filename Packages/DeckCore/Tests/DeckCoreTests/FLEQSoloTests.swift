import XCTest
@testable import DeckCore

/// The EQ page's solo key (FLStudioEQ.swift, protocol.md 7.5): the mixer's solo of the track the plug-in is on,
/// so the spectrum (FL Studio's whole output) shows that track. The track comes from the script, not the iPad (K1).
final class FLEQSoloTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let solo = DynamicSlot.flStudioPlugin(.eqSolo)

    private func core(_ target: FLPluginTarget) throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        let core = HostCore(hostID: "h", registry: DeviceRegistry(),
                            config: try base.applying(.addTemplate(.flStudioMixer), grid: grid),
                            grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
        let words = FLStudioPluginTests.header(target, "Pro-Q 4", named: 600)
            + FLStudioEQTests.band(target, 0, [0.5, 0.6, 0.5, 0, 0.2, 0.5])
        XCTAssertTrue(core.receiveFLStudio(words, now: 1))
        return core
    }

    func testSoloKeyIsTheMixerSoloOfThePluginsTrack() throws {
        let core = try core(FLPluginTarget(index: 5, slot: 2))
        let key = core.dynamicControl(solo, view: DynamicView())
        XCTAssertEqual(key.behavior, .flStudioSwitch(.solo, 5))
        XCTAssertEqual(key.state.title, DynamicText.solo)
        XCTAssertEqual(key.state.enabled, true)
        XCTAssertNil(key.state.active)
        XCTAssertNotNil(key.state.subtitle, "the track's name")
        XCTAssertTrue(core.controlStates().keys.contains(solo.controlID), "on the FL Studio page")

        // A press sends the mixer's own solo message for track 5 and shows it at once.
        let sent = core.toggleFLStudio(.solo, 5, now: 2)
        XCTAssertEqual(sent, [midiControlChange(channel: FLStudioSwitch.solo.channel, FLStudioMixer.firstCC + 5, 127)])
        XCTAssertEqual(core.dynamicControl(solo, view: DynamicView()).state.active, true)
    }

    func testHiddenWhereThereIsNoMixerTrackToSolo() throws {
        for target in [FLPluginTarget(index: 3, slot: -1),     // channel rack instrument
                       FLPluginTarget(index: 0, slot: 1),      // Master: no solo in FL Studio
                       FLPluginTarget(index: FLStudioMixer.tracks + 1, slot: 0)] {  // past the mixer page
            let core = try core(target)
            XCTAssertEqual(core.dynamicControl(.flStudioPlugin(.eqHeader), view: DynamicView()).state.hidden, nil,
                           "the EQ page is there")
            XCTAssertEqual(core.dynamicControl(solo, view: DynamicView()).state.hidden, true, "\(target)")
        }
    }
}

/// Band solo and the whole plug-in's settings from the page (FLStudioEQ.swift, protocol.md 7.5).
final class FLEQGlobalsTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let proQ = FLPluginTarget(index: 1, slot: 0)

    private func core() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        let core = HostCore(hostID: "h", registry: DeviceRegistry(),
                            config: try base.applying(.addTemplate(.flStudioMixer), grid: grid),
                            grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
        let words = FLStudioPluginTests.header(proQ, "Pro-Q 4", named: 600)
            + FLStudioEQTests.band(proQ, 0, [0.5, 0.6, 0.5, 0, 0.2, 0.5])
        XCTAssertTrue(core.receiveFLStudio(words, now: 1))
        return core
    }

    private func midi(_ messages: [OutputMessage]) -> [[UInt8]] {
        messages.compactMap { if case .midi(let b) = $0 { return b } else { return nil } }
    }

    private func control(_ core: HostCore, _ slot: FLPluginSlot) -> DynamicControl {
        core.dynamicControl(.flStudioPlugin(slot), view: DynamicView())
    }

    func testBandSoloIsAKeySentAsField8() throws {
        let core = try core()
        XCTAssertEqual(control(core, .eq(0, .solo)).behavior, .flStudioEQ(0, .solo, proQ))
        XCTAssertNil(control(core, .eq(0, .solo)).state.active)
        XCTAssertEqual(midi(core.toggleFLEQ(0, .solo, proQ, now: 2)).suffix(4),
                       [[0xBA, 88, 0], [0xBA, 89, 8], [0xBA, 90, 127], [0xBA, 91, 127]])
        XCTAssertEqual(control(core, .eq(0, .solo)).state.active, true)
        // A report already on its way does not turn it back off; a later one wins.
        _ = core.receiveFLStudio(FLStudioEQTests.band(proQ, 0, [0.5, 0.6, 0.5, 0, 0.2, 0.5]), now: 2.1)
        XCTAssertEqual(control(core, .eq(0, .solo)).state.active, true)
        _ = core.receiveFLStudio(FLStudioEQTests.band(proQ, 0, [0.5, 0.6, 0.5, 0, 0.2, 0.5]), now: 10)
        XCTAssertNil(control(core, .eq(0, .solo)).state.active)
        // Solo is never moved as a value, and a band not in use has none.
        XCTAssertTrue(core.setFLEQ(0, .solo, proQ, 1, now: 11).isEmpty)
        XCTAssertTrue(core.toggleFLEQ(5, .solo, proQ, now: 11).isEmpty)
        XCTAssertTrue(core.toggleFLEQ(0, .gain, proQ, now: 11).isEmpty)
    }

    func testGlobalsAreFadersAndKeysOfTheShownPlugin() throws {
        let core = try core()
        XCTAssertEqual(control(core, .eqScale).behavior, .flStudioEQGlobal(.gainScale, proQ))
        XCTAssertEqual(control(core, .eqOutput).behavior, .flStudioEQGlobal(.output, proQ))
        XCTAssertEqual(control(core, .eqBypass).behavior, .flStudioEQGlobal(.bypass, proQ))
        XCTAssertEqual(control(core, .eqAutoGain).behavior, .flStudioEQGlobal(.autoGain, proQ))
        XCTAssertTrue(FLPluginSlot.eqScale.isFader && FLPluginSlot.eqOutput.isFader)
        XCTAssertFalse(FLPluginSlot.eqBypass.isFader)

        // Gain scale to 75 %: the global field, then the value.
        // Band 127 first, so a script from before CC 92 writes nothing (no band of its last band and field).
        XCTAssertEqual(midi(core.setFLEQGlobal(.gainScale, proQ, 0.75, now: 3)).suffix(4),
                       [[0xBA, 88, 127], [0xBA, 92, 2], [0xBA, 90, 95], [0xBA, 91, 127]])
        XCTAssertEqual(try XCTUnwrap(control(core, .eqScale).state.value), 0.75, accuracy: 1e-4)
        XCTAssertEqual(control(core, .eqScale).state.subtitle, "150 %")
        XCTAssertTrue(core.setFLEQGlobal(.gainScale, proQ, 0.75, now: 3).isEmpty, "the same step")
        XCTAssertEqual(midi(core.toggleFLEQGlobal(.bypass, proQ, now: 3)).suffix(3),
                       [[0xBA, 92, 1], [0xBA, 90, 127], [0xBA, 91, 127]])
        XCTAssertEqual(control(core, .eqBypass).state.active, true)

        // A report on its way keeps what was just moved; later ones win.
        // SysEx 14: flags 2 (auto gain on), gain scale and output 0.5 (8192: 64, 0).
        let globals = FLStudioMixerTests.ump([0xF0] + FLStudioFeedback.sysExHeader + [14, 1, 0, 2, 1, 64, 0, 1, 64, 0, 0xF7])
        _ = core.receiveFLStudio(globals, now: 3.1)
        XCTAssertEqual(control(core, .eqBypass).state.active, true)
        XCTAssertEqual(try XCTUnwrap(control(core, .eqScale).state.value), 0.75, accuracy: 1e-4)
        XCTAssertEqual(control(core, .eqAutoGain).state.active, true, "auto gain from the report")
        _ = core.receiveFLStudio(globals, now: 10)
        XCTAssertNil(control(core, .eqBypass).state.active)
        XCTAssertEqual(try XCTUnwrap(control(core, .eqScale).state.value), 0.5, accuracy: 1e-4)

        // Keys are not faders and faders not keys; another plug-in is not touched.
        XCTAssertTrue(core.setFLEQGlobal(.bypass, proQ, 1, now: 11).isEmpty)
        XCTAssertTrue(core.toggleFLEQGlobal(.output, proQ, now: 11).isEmpty)
        XCTAssertTrue(core.setFLEQGlobal(.output, FLPluginTarget(index: 2, slot: 0), 0.3, now: 11).isEmpty)
    }
}
