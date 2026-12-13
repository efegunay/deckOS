import XCTest
@testable import DeckCore

final class LogicAccessibilityTests: XCTestCase {
    private let shown = DynamicView(showingLogic: true)
    private let grid = Grid(columns: 5, rows: 3)

    private func makeCore() throws -> HostCore {
        let config = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        return HostCore(hostID: "h", registry: DeviceRegistry(),
                        config: try config.applying(.addTemplate(.logicMixer), grid: grid),
                        grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    private func track(_ name: String, _ level: String = "-6.2 dB") -> LogicAXStrip {
        LogicAXStrip(kind: .track, name: name, level: level)
    }

    private func snapshot(_ strips: [LogicAXStrip]) -> LogicAXSnapshot {
        LogicAXSnapshot(strips: strips, tempo: 98.25, signature: "7/8")
    }

    private func lcd(_ shortName: String, core: HostCore, now: Double) {
        let name = Array((shortName + String(repeating: " ", count: 7)).utf8.prefix(7))
        let bytes: [UInt8] = [0xF0, 0x00, 0x00, 0x66, 0x14, 0x12, 0x00] + name + [0xF7]
        _ = core.receiveLogic(MIDIPackets.packets(bytes).flatMap { $0 }, now: now)
    }

    func testDecibelsNormalizeLogicDisplayWithoutRounding() {
        for (input, expected) in [
            ("0,0 dB", "0.0"), ("-6.2 dB", "-6.2"), ("−12,5 dB", "-12.5"),
            ("-∞ dB", "-∞"), ("+3,5 dB", "+3.5"), ("-6,25 dB", "-6.25"), ("+3 dB", "+3.0")
        ] {
            XCTAssertEqual(LogicAccessibility.decibels(input), expected, input)
        }
        for input in ["junk", "junk∞ dB", "+∞ dB", "NaN dB", "0x1p-1 dB", "1e2 dB", "--6 dB",
                      "1dB2", "-300 dB", "+99 dB", "-3.2", String(repeating: "1", count: 25) + " dB"] {
            XCTAssertNil(LogicAccessibility.decibels(input), input)
        }
    }

    func testTempoAndSignatureAreCheckedSeparately() {
        XCTAssertEqual(LogicAccessibility.tempoText(120, "4/4"), "120 BPM · 4/4")
        XCTAssertEqual(LogicAccessibility.tempoText(98.25, "7/8"), "98.25 BPM · 7/8")
        for signature in ["bad", "4//4", "0/4", "3/5", "4/00006/8", "4/4\n", "-1/4"] {
            XCTAssertEqual(LogicAccessibility.tempoText(120, signature), "120 BPM")
        }
        for tempo in [Double.nan, .infinity, 4, 991] {
            XCTAssertNil(LogicAccessibility.tempoText(tempo, "4/4"))
        }
    }

    func testSnapshotBoundsNamesAndSeparatesOutputFromMasterAndOtherOutputs() {
        let name = "  De\u{0000}luxe\u{202E} Classic\n "
        let view = LogicAccessibility.view(snapshot([
            LogicAXStrip(kind: .output, name: "Output 3–4", level: "-3.0 dB"),
            LogicAXStrip(kind: .output, name: "Stereo Out", level: "−0,7 dB"),
            LogicAXStrip(kind: .master, name: "Master", level: "0,0 dB"),
            track(name), track(String(repeating: "🎹", count: 1_000)),
        ] + Array(repeating: track("Room"), count: 10_000)), at: 9)
        XCTAssertEqual(view.outputDB, "-0.7")
        XCTAssertEqual(view.tracks.first?.name, "Deluxe Classic")
        XCTAssertEqual(view.tracks[1].name.count, LogicAccessibility.maxName)
        XCTAssertLessThanOrEqual(view.tracks[1].name.utf8.count, LogicAccessibility.maxNameBytes)
        let combining = "A" + String(repeating: "\u{0301}", count: 95)
        XCTAssertEqual(LogicAccessibility.clean(combining + "🎹", limit: 48), combining)
        XCTAssertEqual(view.tracks.count, LogicAccessibility.maxStrips - 3)
        let allTracks = LogicAccessibility.view(snapshot(Array(repeating: track("Bass"), count: 10_000)), at: 9)
        XCTAssertEqual(allTracks.tracks.count, LogicAccessibility.maxStrips)
    }

    func testMixerNamesAndDBFollowBankAndLCD() throws {
        let core = try makeCore()
        let tracks = [track("Deluxe Classic")] + Array(repeating: track("Keys"), count: 7)
            + [track("Room Microphone", "-3.5 dB")]
        XCTAssertTrue(core.receiveLogicAX(snapshot(tracks), now: 1))
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.title, "Deluxe Classic",
                       "before the display arrives, use the AX bank position")
        lcd("Deluxe", core: core, now: 1.1)
        _ = core.selectLogic(0)
        XCTAssertEqual(core.logicControl(.logicSelected, view: shown).state.title, "Deluxe Classic")
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "-6.2")
        XCTAssertEqual(core.logicControl(.logicTransport(.click), view: shown).state.subtitle, "98.25 BPM · 7/8")
        XCTAssertNil(core.logicControl(.logicTransport(.click), view: DynamicView()).state.subtitle)
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: DynamicView()).state.title, "Deluxe")

        lcd("Drums", core: core, now: 1.2)
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.title, "Drums",
                       "a different track with the same initial does not borrow the AX dB")
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, core.logic.db(0))

        _ = core.showLogicGroup(1)
        lcd("RoomMic", core: core, now: 1.4)
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.title, "Room Microphone")
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "-3.5")
    }

    func testLocalFaderAndBankChangeKeepOldAXDBFromReturning() throws {
        let core = try makeCore()
        let sample = snapshot([
            track("Deluxe Classic"), LogicAXStrip(kind: .output, name: "Stereo Out", level: "-0.7 dB")
        ])
        XCTAssertTrue(core.receiveLogicAX(sample, now: 1))
        XCTAssertEqual(core.logicControl(.logicMaster, view: shown).state.subtitle, "-0.7")
        _ = core.setLogicVolume(0, .begin, 1, now: 1.1)
        _ = core.setLogicVolume(LogicPro.master, .begin, 1, now: 1.1)
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "+6.0")
        XCTAssertEqual(core.logicControl(.logicMaster, view: shown).state.subtitle, "+6.0")
        _ = core.setLogicVolume(0, .end, 1, now: 1.2)
        _ = core.showLogicGroup(1)
        _ = core.showLogicGroup(0)
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "+6.0")
        XCTAssertEqual(core.logicControl(.logicMaster, view: shown).state.subtitle, "+6.0")
        XCTAssertFalse(core.receiveLogicAX(sample, now: 1.3), "the read started during the settle window")
        XCTAssertTrue(core.receiveLogicAX(sample, now: 2), "a newer identical snapshot restores the exact dB")
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "-6.2")
        XCTAssertEqual(core.logicControl(.logicMaster, view: shown).state.subtitle, "-0.7")
    }

    func testLostTouchReleasesTheExactDBAndMissingWindowFallsBack() throws {
        let core = try makeCore()
        lcd("Deluxe", core: core, now: 1)
        let sample = snapshot([track("Deluxe Classic")])
        _ = core.setLogicVolume(0, .begin, 1, now: 2)
        XCTAssertTrue(core.receiveLogicAX(sample, now: 3.5))
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "+6.0")
        XCTAssertTrue(core.advanceLogic(now: 5).changed)
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "-6.2")
        XCTAssertTrue(core.receiveLogicAX(nil, now: 5.1))
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.title, "Deluxe")
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.subtitle, "+6.0")
        XCTAssertNil(core.logicControl(.logicTransport(.click), view: shown).state.subtitle)
    }

    func testOldReadingAndLogicGoingAwayClearDisplayData() throws {
        let core = try makeCore()
        let sample = snapshot([track("Deluxe Classic")])
        XCTAssertTrue(core.receiveLogicAX(sample, now: 1))
        XCTAssertFalse(core.expireLogicAX(now: 1 + LogicAccessibility.maxAge))
        XCTAssertTrue(core.expireLogicAX(now: 1 + LogicAccessibility.maxAge + 0.01))
        XCTAssertNil(core.logicAX)
        XCTAssertFalse(core.expireLogicAX(now: 10))
        XCTAssertTrue(core.receiveLogicAX(sample, now: 11))
        core.desktop = DesktopState(apps: [RunningApp(pid: 20, bundleID: "com.apple.finder", name: "Finder")])
        XCTAssertTrue(core.expireLogic())
        XCTAssertNil(core.logicAX)
    }
}
