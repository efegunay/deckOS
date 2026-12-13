import XCTest
@testable import DeckCore

/// The Logic Pro Mixer page through Mackie Control (config.md "Logic Pro Mixer", protocol.md 7.5, security.md 5.13).
final class LogicProTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: []),
                                  PageConfig(pageID: "deck", title: "Deck", controls: [])])
    var shown: DynamicView { DynamicView(showingLogic: true) }

    private func core() throws -> HostCore {
        HostCore(hostID: "h", registry: DeviceRegistry(), config: try base.applying(.addTemplate(.logicMixer), grid: grid),
                 grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    private static func words(_ messages: [[UInt8]]) -> [UInt32] {
        messages.flatMap { MIDIPackets.packets($0).flatMap { $0 } }
    }

    private static func mcu(_ body: [UInt8]) -> [UInt8] { [0xF0, 0x00, 0x00, 0x66, 0x14] + body + [0xF7] }

    /// Names on the upper display row, seven characters a strip.
    private static func names(_ names: [String]) -> [UInt8] {
        let row = names.map { ($0 + String(repeating: " ", count: 7)).prefix(7) }.joined()
        return mcu([0x12, 0x00] + Array(row.utf8))
    }

    private func bytes(_ messages: [OutputMessage]) -> [[UInt8]] {
        messages.compactMap { if case .mcu(let b) = $0 { return b } else { return nil } }
    }

    func testTemplateAddsOneAppPage() throws {
        let c = try base.applying(.addTemplate(.logicMixer), grid: grid)
        XCTAssertTrue(c.hasLogicPage && !c.hasAbletonPage && !c.hasFLStudioPage)
        // Logic has a port pair of its own: the "deckOS" source is not needed for it.
        XCTAssertFalse(c.usesMIDI)
        XCTAssertEqual(c.pages.map(\.title), ["Home", "Deck", "Logic Pro"])
        XCTAssertEqual(c.pages[2].dynamic, .logic)
        XCTAssertEqual(try HostConfig.decode(c.encoded()), c)
        XCTAssertThrowsError(try c.applying(.addTemplate(.logicMixer), grid: grid), "one is enough")
        XCTAssertNoThrow(try c.applying(.addTemplate(.abletonMixer), grid: grid))

        let layout = c.layout(grid: grid)
        XCTAssertEqual(layout.pages.map(\.app), [nil, nil, true])
        let ids = layout.pages[2].controls.map(\.controlID)
        XCTAssertEqual(Set(ids).count, ids.count)
        let expected = ["master", "selected"] + (0..<8).flatMap { i in
            ["volume", "pan", "mute", "solo", "arm", "select"].map { "\(i).\($0)" }
        } + LogicTransport.allCases.map { "transport.\($0)" } + (0..<8).map { "group.\($0)" }
        XCTAssertEqual(Set(ids), Set(expected.map { "deckos.logic." + $0 }))
        XCTAssertEqual(DynamicPageKind.logic.appBundleID, "com.apple.logic10")
        XCTAssertEqual(DynamicPageKind.logic.appName, "Logic Pro")
        XCTAssertTrue(DynamicPageKind.logic.isAppPage)
    }

    func testHandshakeIsAnsweredAndSurfaceSetUp() throws {
        let core = try core()
        let (changed, replies) = core.receiveLogic(Self.words([Self.mcu([0x00])]), now: 1)
        XCTAssertTrue(changed)
        // Only the answer while the handshake runs.
        XCTAssertEqual(bytes(replies), [Self.mcu([0x01] + Array("DECKOS1".utf8) + [1, 2, 3, 4])])

        let sent = bytes(core.receiveLogic(Self.words([Self.mcu([0x02] + Array("DECKOS1".utf8) + [9, 9, 9, 9])]),
                                           now: 2).replies)
        XCTAssertEqual(sent.first, Self.mcu([0x03] + Array("DECKOS1".utf8)))
        // Then set up once: pan on the V-Pots, then the first bank (eight presses to the left).
        XCTAssertEqual(Array(sent[1...2]), [[0x90, 0x2A, 0x7F], [0x90, 0x2A, 0x00]])
        XCTAssertEqual(sent.filter { $0 == [0x90, 0x2E, 0x7F] }.count, LogicPro.groups)
        XCTAssertEqual(sent.count, 1 + 2 + 2 * LogicPro.groups)
        XCTAssertEqual(bytes(core.receiveLogic(Self.words([Self.mcu([0x13, 0x00])]), now: 3).replies),
                       [Self.mcu([0x14] + Array("V1.02".utf8))])

        // Offline: nothing stays, and the setup runs again on the next message.
        _ = core.receiveLogic(Self.words([Self.mcu([0x0F, 0x7F])]), now: 4)
        XCTAssertFalse(core.logic.connected)
        XCTAssertEqual(core.logicControl(.logicMaster, view: shown).state.badge, DynamicText.logicSilent)
        XCTAssertEqual(bytes(core.receiveLogic(Self.words([[0xD0, 0x05]]), now: 5).replies), [],
                       "set up at most every 5 s, however often offline comes")
        _ = core.receiveLogic(Self.words([Self.mcu([0x0F, 0x7F])]), now: 6)
        XCTAssertFalse(bytes(core.receiveLogic(Self.words([[0xD0, 0x05]]), now: 8).replies).isEmpty)
        // Offline and a meter in one batch: the meter is measured from the right time (Codex P1: it crashed).
        _ = core.receiveLogic(Self.words([Self.mcu([0x0F, 0x7F]), [0xD0, 0x0C]]), now: 100)
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.levels, [0.909, 0.909])
        XCTAssertFalse(core.advanceLogic(now: 99).changed)
    }

    func testNamesHideEmptyStripsAndOfferTheNextBank() throws {
        let core = try core()
        // Before Logic says anything every strip is shown, under its number.
        XCTAssertEqual(core.logicControl(.logicVolume(7), view: shown).state.title, "8")
        _ = core.receiveLogic(Self.words([Self.names(["Kick", "Snare", "Hi-Hat", "Bass", "", "", "", ""])]), now: 1)
        XCTAssertEqual(core.logicControl(.logicVolume(1), view: shown).state.title, "Snare")
        XCTAssertEqual(core.logicControl(.logicVolume(4), view: shown).state.hidden, true)
        XCTAssertEqual(core.logicControl(.logicSwitch(.mute, 4), view: shown).state.hidden, true)
        XCTAssertEqual(core.logicControl(.logicPan(4), view: shown).state.hidden, true)
        // One bank: no bank keys.
        XCTAssertEqual(core.logicControl(.logicGroup(0), view: shown).state.hidden, true)

        _ = core.receiveLogic(Self.words([Self.names(["Kick", "Snare", "Hi-Hat", "Bass", "Keys", "Vox Ld",
                                                       "Vox Bg", "Gtr"])]), now: 2)
        XCTAssertEqual(core.logicControl(.logicGroup(0), view: shown).state.title, "1-8")
        XCTAssertEqual(core.logicControl(.logicGroup(0), view: shown).state.active, true)
        XCTAssertEqual(core.logicControl(.logicGroup(1), view: shown).state.title, "9-16")
        XCTAssertEqual(core.logicControl(.logicGroup(2), view: shown).state.hidden, true)

        // Bank 2: eight presses of Bank Right would be wrong, one is right; names wait for Logic.
        XCTAssertEqual(bytes(core.showLogicGroup(1)), [[0x90, 0x2F, 0x7F], [0x90, 0x2F, 0x00]])
        XCTAssertEqual(core.logicControl(.logicVolume(0), view: shown).state.title, "9")
        XCTAssertEqual(bytes(core.showLogicGroup(0)), [[0x90, 0x2E, 0x7F], [0x90, 0x2E, 0x00]])
        XCTAssertEqual(core.showLogicGroup(0), [])
    }

    func testFaderTouchesMovesAndKeepsItsValueAgainstAnEcho() throws {
        let core = try core()
        _ = core.receiveLogic(Self.words([[0xE2, 0x00, 0x40]]), now: 0)
        XCTAssertEqual(core.logic.faders[2], 0x2000)
        let begin = bytes(core.setLogicVolume(2, .begin, 0.75, now: 1))
        XCTAssertEqual(begin, [[0x90, 0x6A, 0x7F], [0xE2, 0x7F, 0x5F]])  // 12287
        XCTAssertEqual(bytes(core.setLogicVolume(2, .change, 0.75, now: 1.1)), [], "same value")
        // An echo of an older position does not move it back while it settles.
        _ = core.receiveLogic(Self.words([[0xE2, 0x00, 0x40]]), now: 1.2)
        XCTAssertEqual(core.logic.faders[2], 12287)
        XCTAssertEqual(core.logicControl(.logicVolume(2), view: shown).state.subtitle, "0.0")
        let end = bytes(core.setLogicVolume(2, .end, 1, now: 1.3))
        XCTAssertEqual(end, [[0xE2, 0x7F, 0x7F], [0x90, 0x6A, 0x00]])
        _ = core.receiveLogic(Self.words([[0xE2, 0x00, 0x40]]), now: 2)
        XCTAssertEqual(core.logic.faders[2], 0x2000)

        // Stereo Out is pitch bend channel 9.
        XCTAssertEqual(bytes(core.setLogicVolume(LogicPro.master, .begin, 0, now: 3)),
                       [[0x90, 0x70, 0x7F], [0xE8, 0x00, 0x00]])
        XCTAssertEqual(core.logicControl(.logicMaster, view: shown).state.subtitle, "-\u{221E}")
        // A drag that never ended is released.
        XCTAssertEqual(bytes(core.advanceLogic(now: 3 + LogicState.touchTimeout).messages), [[0x90, 0x70, 0x00]])
        // Changing banks releases a touch first.
        _ = core.setLogicVolume(0, .begin, 0.5, now: 10)
        _ = core.receiveLogic(Self.words([Self.names(Array(repeating: "Trk", count: 8))]), now: 10)
        XCTAssertEqual(bytes(core.showLogicGroup(1)).first, [0x90, 0x68, 0x00])
        // The new bank's channel takes Logic's position at once, not after the old strip's settle time.
        _ = core.receiveLogic(Self.words([[0xE0, 0x00, 0x10]]), now: 10.1)
        XCTAssertEqual(core.logic.faders[0], 0x800)
        XCTAssertEqual(core.releaseLogicTouches(), [])

        // Two connections on one fader: the first to close keeps the touch for the other (K7).
        _ = core.setLogicVolume(3, .begin, 0.5, now: 20, owner: 1)
        _ = core.setLogicVolume(3, .begin, 0.6, now: 20, owner: 2)
        core.releaseLogicTouches(owner: 1)
        XCTAssertEqual(core.takeLogicOutput(), [])
        core.releaseLogicTouches(owner: 2)
        XCTAssertEqual(bytes(core.takeLogicOutput()), [[0x90, 0x6B, 0x00]])
        XCTAssertEqual(core.takeLogicOutput(), [])
    }

    func testCurve() {
        XCTAssertEqual(MackieControl.dbText(MackieControl.decibels(LogicPro.unity)), "0.0")
        XCTAssertEqual(MackieControl.dbText(MackieControl.decibels(1)), "+6.0")
        XCTAssertEqual(MackieControl.dbText(MackieControl.decibels(0.596)), "-6.0")
        XCTAssertEqual(MackieControl.dbText(MackieControl.decibels(0)), "-\u{221E}")
        XCTAssertEqual(MackieControl.dbText(MackieControl.decibels(.nan.magnitude)), "-\u{221E}")
        var last = -1000.0
        for p in stride(from: 0.01, through: 1, by: 0.01) {
            let db = MackieControl.decibels(p)!
            XCTAssertGreaterThan(db, last)
            last = db
        }
    }

    func testSwitchesSelectAndTransportFollowLogicsLights() throws {
        let core = try core()
        XCTAssertEqual(bytes(core.toggleLogic(.mute, 2)), [[0x90, 0x12, 0x7F], [0x90, 0x12, 0x00]])
        XCTAssertEqual(core.logicControl(.logicSwitch(.mute, 2), view: shown).state.active, true)
        XCTAssertEqual(bytes(core.toggleLogic(.solo, 3)), [[0x90, 0x0B, 0x7F], [0x90, 0x0B, 0x00]])
        XCTAssertEqual(bytes(core.toggleLogic(.arm, 5)), [[0x90, 0x05, 0x7F], [0x90, 0x05, 0x00]])
        // Logic says mute is off after all; solo blinks (still on).
        _ = core.receiveLogic(Self.words([[0x90, 0x12, 0x00], [0x90, 0x0B, 0x01]]), now: 1)
        XCTAssertNil(core.logicControl(.logicSwitch(.mute, 2), view: shown).state.active)
        XCTAssertEqual(core.logicControl(.logicSwitch(.solo, 3), view: shown).state.active, true)

        XCTAssertEqual(bytes(core.selectLogic(6)), [[0x90, 0x1E, 0x7F], [0x90, 0x1E, 0x00]])
        _ = core.receiveLogic(Self.words([Self.names(["A", "B", "C", "D", "E", "F", "Vox Ld", "H"])]), now: 2)
        XCTAssertEqual(core.logicControl(.logicSelect(6), view: shown).state.active, true)
        XCTAssertEqual(core.logicControl(.logicSelected, view: shown).state.title, "Vox Ld")
        _ = core.receiveLogic(Self.words([[0x80, 0x1E, 0x00], [0x90, 0x19, 0x7F]]), now: 3)
        XCTAssertEqual(core.logicControl(.logicSelected, view: shown).state.title, "B")

        XCTAssertEqual(bytes(core.logicTransportMessage(.play)), [[0x90, 0x5E, 0x7F], [0x90, 0x5E, 0x00]])
        XCTAssertEqual(bytes(core.logicTransportMessage(.click)), [[0x90, 0x59, 0x7F], [0x90, 0x59, 0x00]])
        XCTAssertEqual(bytes(core.logicTransportMessage(.start)).count, 2, "stopped: Stop goes to the start")
        _ = core.receiveLogic(Self.words([[0x90, 0x5E, 0x7F], [0x90, 0x56, 0x7F]]), now: 4)
        XCTAssertEqual(core.logicControl(.logicTransport(.play), view: shown).state.active, true)
        XCTAssertEqual(core.logicControl(.logicTransport(.cycle), view: shown).state.active, true)
        XCTAssertNil(core.logicControl(.logicTransport(.record), view: shown).state.active)
        XCTAssertEqual(bytes(core.logicTransportMessage(.start)),
                       [[0x90, 0x5D, 0x7F], [0x90, 0x5D, 0x00], [0x90, 0x5D, 0x7F], [0x90, 0x5D, 0x00]],
                       "playing: stop, then Stop again")
    }

    func testPanFromDisplayOrRingAndTurnsTheVPot() throws {
        let core = try core()
        // The lower row: the V-Pot's value under each strip.
        var lower = Array(String(repeating: " ", count: 56).utf8)
        lower.replaceSubrange(0..<7, with: Array("  -20  ".utf8))
        lower.replaceSubrange(7..<14, with: Array("   0   ".utf8))
        _ = core.receiveLogic(Self.words([Self.mcu([0x12, 56] + lower)]), now: 1)
        XCTAssertEqual(core.logicControl(.logicPan(0), view: shown).state.subtitle, "L20")
        XCTAssertEqual(core.logicControl(.logicPan(1), view: shown).state.subtitle, "C")
        // No number: the ring, position 9 of 11 (6 is the middle).
        _ = core.receiveLogic(Self.words([[0xB0, 0x32, 0x09]]), now: 2)
        XCTAssertEqual(core.logicControl(.logicPan(2), view: shown).state.subtitle, "R38")

        // From L20 to R10: 30 steps clockwise, at most 15 a message.
        XCTAssertEqual(bytes(core.setLogicPan(0, Double(10 + 64) / 127, now: 3)),
                       [[0xB0, 0x10, 0x0F], [0xB0, 0x10, 0x0F]])
        XCTAssertEqual(core.logicControl(.logicPan(0), view: shown).state.subtitle, "R10")
        // From there, counter-clockwise.
        XCTAssertEqual(bytes(core.setLogicPan(0, Double(5 + 64) / 127, now: 3.1)), [[0xB0, 0x10, 0x45]])
        XCTAssertEqual(core.setLogicPan(0, .infinity, now: 3.2), [])
        // A fader move does not keep the pan's sent value, nor the other way round.
        _ = core.setLogicVolume(1, .begin, 0.5, now: 3)
        _ = core.setLogicPan(1, 1, now: 3)
        _ = core.receiveLogic(Self.words([[0xE1, 0x00, 0x00]]), now: 3.1)
        XCTAssertEqual(core.logic.faders[1], 8192, "the fader's own move still settles")
        _ = core.setLogicVolume(2, .begin, 0.5, now: 4)
        XCTAssertEqual(core.logic.pan(2, now: 4.1), 38, "the ring, not a sent value")
    }

    func testMetersFallAndHoldAPeakAndPositionReads() throws {
        let core = try core()
        _ = core.receiveLogic(Self.words([[0xD0, 0x3C]]), now: 1)  // strip 3, step 12 (0 dB)
        XCTAssertEqual(core.logicControl(.logicVolume(3), view: shown).state.levels, [0.909, 0.909])
        XCTAssertEqual(core.logicControl(.logicVolume(3), view: shown).state.note, "0.0")
        // Not sent while the page is hidden.
        XCTAssertNil(core.logicControl(.logicVolume(3), view: DynamicView()).state.levels)
        XCTAssertTrue(core.advanceLogic(now: 1.65).changed)  // two steps lower: -4 dB
        XCTAssertEqual(core.logicControl(.logicVolume(3), view: shown).state.levels, [0.848, 0.848])
        XCTAssertEqual(core.logicControl(.logicVolume(3), view: shown).state.note, "0.0", "held")
        _ = core.advanceLogic(now: 10)
        XCTAssertEqual(core.logicControl(.logicVolume(3), view: shown).state.levels, [0, 0])
        XCTAssertNil(core.logicControl(.logicVolume(3), view: shown).state.note)
        // Overload lights (14, 15) and strips past eight are not meters.
        XCTAssertNil(LogicFeedback.voice(0x20D0_3E00))
        XCTAssertNil(LogicFeedback.voice(0x20D0_0D00))
        XCTAssertEqual(LogicFeedback.voice(0x20D0_7500), .meter(strip: 7, level: 5))
        XCTAssertNil(LogicFeedback.voice(0x21D0_7500), "group 1")

        // "  25. 3. 1.  1" on the ten digits, the rightmost first, dots in bit 6.
        let digits: [(Int, Int)] = [(9, 0x20), (8, 0x32), (7, 0x35 | 0x40), (6, 0x20), (5, 0x33 | 0x40),
                                    (4, 0x20), (3, 0x31 | 0x40), (2, 0x20), (1, 0x20), (0, 0x31)]
        _ = core.receiveLogic(Self.words(digits.map { [0xB0, UInt8(0x40 + $0.0), UInt8($0.1)] }), now: 11)
        XCTAssertEqual(core.logicControl(.logicTransport(.play), view: shown).state.subtitle, "25.3.1.1")
        XCTAssertNil(core.logicControl(.logicTransport(.play), view: DynamicView()).state.subtitle)
    }

    func testUntrustedInputIsDropped() throws {
        let core = try core()
        _ = core.receiveLogic(Self.words([Self.names(["Kick"])]), now: 1)
        // Another header (Ableton's script, another surface type), too long, or cut short: nothing changes.
        let before = core.logic
        let replies = core.receiveLogic(Self.words([
            [0xF0, 0x7D, 0x64, 0x41, 0x01, 0x00, 0xF7],
            [0xF0, 0x00, 0x00, 0x66, 0x15, 0x00, 0xF7],
            Self.mcu([0x12, 0x00] + [UInt8](repeating: 0x41, count: 200)),
            Self.mcu([0x12, 0x7F, 0x41]),
            [0xB5, 0x20, 0x7F], [0x95, 0x10, 0x7F], [0xE9, 0x00, 0x40],
        ]) + [0x3010_1234], now: 2).replies
        XCTAssertEqual(core.logic.faders, before.faders)
        XCTAssertEqual(core.logic.lcd, before.lcd)
        XCTAssertEqual(core.logic.lights, before.lights)
        XCTAssertEqual(replies, [])
        // A long display update past the end is cut at the end; control characters show as spaces.
        _ = core.receiveLogic(Self.words([Self.mcu([0x12, 0x6E, 0x41, 0x42, 0x43]), Self.mcu([0x12, 0x00, 0x4B, 0x01, 0x4B])]),
                              now: 3)
        XCTAssertEqual(core.logic.lcd.suffix(2), [0x41, 0x42])
        XCTAssertEqual(core.logic.name(0), "K Kk")
    }

    func testPacketsRoundTrip() {
        var f = LogicFeedback()
        let long = Self.names(["Kick", "Snare", "Hi-Hat", "Bass", "Keys", "Vox Ld", "Vox Bg", "Gtr"])
        let words = MIDIPackets.packets(long).flatMap { $0 }
        XCTAssertEqual(words, FLStudioMixerTests.ump(long))
        guard case .lcd(0, let text)? = f.receive(words).first else { return XCTFail() }
        XCTAssertEqual(text.count, 56)
        XCTAssertEqual(MIDIPackets.packets([0x90, 0x10, 0x7F]), [[0x2090_107F]])
        XCTAssertEqual(MIDIPackets.packets([0xD0, 0x31]), [[0x20D0_3100]])
        XCTAssertEqual(MIDIPackets.packets([0xF0, 0xF7]), [[0x3000_0000, 0]])
        XCTAssertEqual(MIDIPackets.packets([0xF0, 0x80, 0xF7]), [], "data bytes are 7-bit")
        XCTAssertEqual(MIDIPackets.packets([0xF0, 0x01]), [], "unterminated")
        XCTAssertEqual(MIDIPackets.packets([0x90, 0x80, 0x00]), [])
        XCTAssertEqual(MIDIPackets.packets([0x10, 0x00]), [])
        XCTAssertEqual(MIDIPackets.packets([]), [])
    }

    func testExpiresWhenLogicQuits() throws {
        let core = try core()
        _ = core.receiveLogic(Self.words([[0xD0, 0x05]]), now: 1)
        XCTAssertFalse(core.expireLogic(), "the app list is not known yet")
        core.desktop = DesktopState(apps: [RunningApp(pid: 1, bundleID: LogicPro.bundleID, name: "Logic Pro")])
        XCTAssertFalse(core.expireLogic())
        core.desktop = DesktopState(apps: [RunningApp(pid: 2, bundleID: "com.apple.finder", name: "Finder")])
        XCTAssertTrue(core.expireLogic())
        XCTAssertFalse(core.logic.connected)
    }
}
