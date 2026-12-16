import XCTest
@testable import DeckCore

/// The Plugin area of the FL Studio page (FLStudioPlugin.swift, protocol.md 7.5, security.md 5.13).
final class FLStudioPluginTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let proQ = FLPluginTarget(index: 1, slot: 0)
    let sytrus = FLPluginTarget(index: 0, slot: -1)

    private func core() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        return HostCore(hostID: "h", registry: DeviceRegistry(),
                        config: try base.applying(.addTemplate(.flStudioMixer), grid: grid),
                        grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    private static func hex(_ text: String) -> [UInt8] {
        Array(text.utf8.map { String(format: "%02x", $0) }.joined().utf8)
    }

    private static func sysEx(_ data: [UInt8]) -> [UInt32] {
        FLStudioMixerTests.ump([0xF0] + FLStudioFeedback.sysExHeader + data + [0xF7])
    }

    static func header(_ t: FLPluginTarget, _ name: String, named: Int = 3, flags: UInt8 = 0) -> [UInt32] {
        sysEx([8, UInt8(t.index), UInt8(t.slotByte), UInt8(named >> 7), UInt8(named & 0x7F), flags] + hex(name))
    }

    static func knob(_ t: FLPluginTarget, _ i: UInt8, param: Int?, value: Int? = nil, _ name: String = "",
                     _ text: String = "") -> [UInt32] {
        let head: [UInt8] = [9, UInt8(t.index), UInt8(t.slotByte), i]
        guard let param else { return sysEx(head + [127, 127, 0, 0, 0]) }
        let v = value ?? 0
        let known: UInt8 = value == nil ? 0 : 1
        let numbers: [UInt8] = [UInt8(param >> 7), UInt8(param & 0x7F), known, UInt8(v >> 7), UInt8(v & 0x7F)]
        let texts: [UInt8] = hex(name) + [0x20] + hex(text)
        return sysEx(head + numbers + texts)
    }

    private func states(_ core: HostCore) -> [String: ControlState] {
        core.controlStates().filter { $0.key.hasPrefix("deckos.flStudio.plugin.") }
            .reduce(into: [:]) { $0[String($1.key.dropFirst("deckos.flStudio.plugin.".count))] = $1.value }
    }

    private func midi(_ messages: [OutputMessage]) -> [[UInt8]] {
        messages.compactMap { if case .midi(let b) = $0 { return b } else { return nil } }
    }

    func testReportsBecomeTheArea() throws {
        let core = try core()
        XCTAssertEqual(states(core)["header"]?.hidden, true, "nothing until FL Studio names a plug-in")
        var words: [UInt32] = Self.header(proQ, "Pro-Q 4", named: 600, flags: 2)
        words += Self.knob(proQ, 0, param: 2, value: 8192, "Band 1 Frequency", "8.35 ")
        words += Self.knob(proQ, 1, param: 13, value: nil, "Band 1 Attack", "50.00")
        words += Self.knob(proQ, 2, param: nil)
        words += Self.knob(proQ, 8, param: 4, value: 16383, "Band 1 Q", "1.00")
        words += Self.sysEx([12, 2, 0, 0, 127] + Self.hex("Sytrus"))
        words += Self.sysEx([12, 2, 1, 1, 0] + Self.hex("Pro-Q 4"))
        XCTAssertTrue(core.receiveFLStudio(words, now: 1))
        let s = states(core)
        XCTAssertEqual(s["header"], ControlState(title: "Pro-Q 4", enabled: true, subtitle: "600", active: true))
        XCTAssertEqual(s["knob.0"]?.title, "Band 1 Frequency")
        XCTAssertEqual(try XCTUnwrap(s["knob.0"]?.value), 0.5, accuracy: 0.001)
        XCTAssertEqual(s["knob.0"]?.subtitle, "8.35")
        XCTAssertEqual(s["knob.1"]?.title, "Band 1 Attack")
        XCTAssertNil(s["knob.1"]?.value, "a VST value in the plug-in's own units: position unknown")
        XCTAssertEqual(s["knob.2"]?.hidden, true)
        XCTAssertEqual(s["knob.2.learn"]?.title, DynamicText.learn)
        XCTAssertEqual(s["knob.2.learn"]?.enabled, true, "something to learn")
        XCTAssertEqual(s["knob.0.learn"]?.hidden, true)
        XCTAssertEqual(s["last"]?.title, "Band 1 Q")
        XCTAssertEqual(s["last"]?.value, 1)
        XCTAssertEqual(s["put"]?.title, "3", "the first empty knob")
        XCTAssertEqual(s["chip.0"], ControlState(title: "Sytrus", enabled: true, subtitle: DynamicText.channelRack))
        XCTAssertEqual(s["chip.1"], ControlState(title: "Pro-Q 4", enabled: true, subtitle: "Slot 1", active: true))
        XCTAssertEqual(s["chip.2"]?.hidden, true)
        XCTAssertEqual(s["preset.next"]?.hidden, true, "no presets reported")

        // Another plug-in: its knobs are not the old ones; fewer chips; a report for another plug-in is dropped.
        XCTAssertTrue(core.receiveFLStudio(Self.header(sytrus, "Sytrus", flags: 1) + Self.knob(proQ, 3, param: 1, "X")
                                           + Self.sysEx([12, 1, 0, 0, 127] + Self.hex("Sytrus")), now: 2))
        let t = states(core)
        XCTAssertEqual(t["header"]?.active, nil)
        XCTAssertEqual((0..<8).filter { t["knob.\($0)"]?.hidden != true }, [])
        XCTAssertEqual(t["last"]?.hidden, true)
        XCTAssertEqual(t["put"]?.hidden, true)
        XCTAssertEqual(t["knob.3.learn"]?.enabled, false, "nothing moved yet")
        XCTAssertEqual(t["preset.next"]?.title, DynamicText.nextPreset)
        XCTAssertEqual(t["chip.1"]?.hidden, true)
        XCTAssertEqual(t["chip.0"]?.active, true)

        // No plug-in at all; FL Studio gone.
        XCTAssertTrue(core.receiveFLStudio(Self.sysEx([8, 127, 127, 0, 0, 0]), now: 3))
        XCTAssertEqual(states(core)["header"]?.hidden, true)
        XCTAssertTrue(core.receiveFLStudio(Self.header(sytrus, "Sytrus"), now: 4))
        XCTAssertTrue(core.expireFLStudio(now: 100))
        XCTAssertEqual(states(core)["header"]?.hidden, true)
    }

    func testFeedbackDropsBadPluginReports() {
        var f = FLStudioFeedback()
        let bad: [[UInt32]] = [
            Self.sysEx([8, 1, 0, 0]),                                  // cut
            Self.sysEx([8, 1, 25, 0, 3, 0]),                           // no slot 25
            Self.sysEx([8, 1, 0, 0, 3, 0, 0x34]),                      // a digit missing
            Self.sysEx([9, 1, 0, 9, 0, 1, 1, 0, 0, 0x20]),            // knob 9
            Self.sysEx([9, 1, 0, 0, 32, 0, 1, 0, 0, 0x20]),           // parameter 4096
            Self.sysEx([9, 1, 0, 0, 0, 1, 1, 0, 0] + Self.hex("A").dropLast() + [0x20]),
            Self.sysEx([12, 13]),                                      // too many chips
            Self.sysEx([12, 2, 2, 0, 0]),                              // place past the count
            Self.sysEx([12, 2, 0, 0, 30]),
        ]
        for words in bad { XCTAssertEqual(f.receive(words), [], "\(words)") }
        // Names and texts are capped and cleaned like track names.
        XCTAssertEqual(f.receive(Self.knob(proQ, 0, param: 7, value: 99999 & 0x3FFF, String(repeating: "N", count: 34),
                                           "\u{202E}-3.0dB" + String(repeating: "x", count: 10))),
                       [.pluginKnob(proQ, 0, FLPluginKnob(param: 7, value: 99999 & 0x3FFF,
                                                          name: String(repeating: "N", count: 32),
                                                          text: "-3.0dB" + String(repeating: "x", count: 7)))])
        XCTAssertEqual(f.receive(Self.sysEx([12, 0])), [.pluginChips(count: 0, place: 0, nil)])
    }

    func testKnobSendsFourteenBitsAfterThePlugin() throws {
        let core = try core()
        _ = core.receiveFLStudio(Self.header(proQ, "Pro-Q 4") + Self.knob(proQ, 0, param: 2, value: 0, "Freq")
                                 + Self.knob(proQ, 8, param: 300, value: nil, "Gain"), now: 1)
        XCTAssertEqual(midi(core.setFLPlugin(0, proQ, param: 2, 0.5, now: 2)),
                       [[0xBA, 118, 1], [0xBA, 119, 0], [0xBA, 20, 64], [0xBA, 52, 0]])
        XCTAssertEqual(core.setFLPlugin(0, proQ, param: 2, 0.5, now: 2), [], "the same step")
        XCTAssertEqual(core.setFLPlugin(0, proQ, param: 3, 0.7, now: 2), [], "the knob is another parameter now")
        XCTAssertEqual(core.setFLPlugin(0, sytrus, param: 2, 0.7, now: 2), [], "another plug-in")
        XCTAssertEqual(midi(core.setFLPlugin(8, proQ, param: 300, 1, now: 2)),
                       [[0xBA, 118, 1], [0xBA, 119, 0], [0xBA, 86, 2], [0xBA, 87, 44],
                        [0xBA, 28, 127], [0xBA, 60, 127]], "last moved, unknown before")
        XCTAssertEqual(states(core)["last"]?.value, 1)

        // A report already on its way does not turn the knob back; a later one does.
        _ = core.receiveFLStudio(Self.knob(proQ, 0, param: 2, value: 0, "Freq", "20 Hz"), now: 2.1)
        XCTAssertEqual(states(core)["knob.0"]?.value, 8192.0 / 16383, "the 14-bit step that was sent")
        XCTAssertEqual(states(core)["knob.0"]?.subtitle, "20 Hz")
        _ = core.receiveFLStudio(Self.knob(proQ, 0, param: 2, value: 0, "Freq"), now: 3)
        XCTAssertEqual(states(core)["knob.0"]?.value, 0)

        XCTAssertEqual(midi(core.flPluginPreset(proQ, next: false)), [[0xBA, 118, 1], [0xBA, 119, 0], [0xBA, 85, 0]])
        XCTAssertEqual(core.flPluginPreset(sytrus, next: true), [])
        XCTAssertEqual(midi(core.selectFLPlugin(sytrus)), [[0xBA, 118, 0], [0xBA, 119, 127]])
    }

    func testLearnKeepsKnobsPerPlugin() throws {
        let core = try core()
        _ = core.receiveFLStudio(Self.header(proQ, "Pro-Q 4") + Self.knob(proQ, 0, param: 2, value: 0, "Freq")
                                 + Self.knob(proQ, 1, param: 3, value: 0, "Gain"), now: 1)
        XCTAssertEqual(core.learnFLPlugin(5, proQ), [], "nothing moved in FL Studio yet")
        XCTAssertNil(core.takeFLPluginKnobsChange())
        _ = core.receiveFLStudio(Self.knob(proQ, 8, param: 4100 - 5, value: 100, "Band 24 Q"), now: 2)
        let sent = midi(core.learnFLPlugin(5, proQ))
        XCTAssertEqual(sent.prefix(2), [[0xBA, 118, 1], [0xBA, 119, 0]])
        XCTAssertEqual(Array(sent.dropFirst(2)), [
            [0xBA, 102, 0], [0xBA, 110, 2], [0xBA, 103, 0], [0xBA, 111, 3], [0xBA, 104, 127], [0xBA, 112, 127],
            [0xBA, 105, 127], [0xBA, 113, 127], [0xBA, 106, 127], [0xBA, 114, 127], [0xBA, 107, 31], [0xBA, 115, 127],
            [0xBA, 108, 127], [0xBA, 116, 127], [0xBA, 109, 127], [0xBA, 117, 127]])
        XCTAssertEqual(states(core)["knob.5"]?.title, "Band 24 Q", "shown at once")
        let kept = try XCTUnwrap(core.takeFLPluginKnobsChange())
        XCTAssertEqual(kept.plugins["Pro-Q 4"], [2, 3, nil, nil, nil, 4095, nil, nil])
        XCTAssertNil(core.takeFLPluginKnobsChange(), "once")
        XCTAssertEqual(try JSONDecoder().decode(FLPluginKnobs.self, from: JSONEncoder().encode(kept)), kept)

        // DeckHost started again: FL Studio shows Pro-Q 4 with its first parameters; deckOS puts the kept ones back,
        // once per plug-in shown.
        let again = try self.core()
        again.flPluginKnobs = kept
        _ = again.receiveFLStudio(Self.header(proQ, "Pro-Q 4") + Self.header(proQ, "Pro-Q 4"), now: 1)
        XCTAssertEqual(midi(again.takeFLPluginMessages()), sent)
        XCTAssertEqual(again.takeFLPluginMessages(), [])
        _ = again.receiveFLStudio(Self.header(sytrus, "Sytrus") + Self.header(proQ, "Pro-Q 4"), now: 2)
        XCTAssertEqual(midi(again.takeFLPluginMessages()), sent, "Sytrus has none kept; Pro-Q 4 again")
    }

    func testStoredKnobsAreChecked() throws {
        var stored = FLPluginKnobs()
        stored.plugins = ["Pro-Q 4": [1, 5000, -2], "": [1], String(repeating: "x", count: 33): [1],
                          "Sytrus": [1, 2, 3, 4, 5, 6, 7, 8, 9]]
        let checked = FLPluginKnobs(checking: stored)
        XCTAssertEqual(checked.plugins, ["Pro-Q 4": [1, nil, nil, nil, nil, nil, nil, nil],
                                         "Sytrus": [1, 2, 3, 4, 5, 6, 7, 8]])
    }

    func testAreaIsOnTheFLPage() throws {
        let ids = try core().config.layout(grid: grid).pages.flatMap(\.controls).map(\.controlID)
        for slot in FLPluginSlot.all { XCTAssertTrue(ids.contains(DynamicSlot.flStudioPlugin(slot).controlID)) }
        XCTAssertEqual(Set(FLPluginSlot.all.map(\.id)).count, FLPluginSlot.all.count)
    }
}
