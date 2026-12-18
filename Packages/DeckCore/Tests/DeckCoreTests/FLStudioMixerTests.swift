import XCTest
@testable import DeckCore

/// The FL Studio Mixer page and script (config.md "FL Studio Mixer", protocol.md 7.5, security.md 5.13).
final class FLStudioMixerTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: []),
                                  PageConfig(pageID: "deck", title: "Deck", controls: [])])

    private func core(apps: Set<Action.Kind> = [.midiCC]) throws -> HostCore {
        HostCore(hostID: "h", registry: DeviceRegistry(), config: try base.applying(.addTemplate(.flStudioMixer), grid: grid),
                 grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: apps)
    }

    func testTemplateAddsOnePage() throws {
        XCTAssertFalse(base.usesMIDI)
        let c = try base.applying(.addTemplate(.flStudioMixer), grid: grid)
        XCTAssertTrue(c.usesMIDI && c.hasFLStudioPage)
        XCTAssertEqual(c.pages.map(\.title), ["Home", "Deck", "FL Mixer"])
        XCTAssertEqual(try HostConfig.decode(c.encoded()), c)
        XCTAssertThrowsError(try c.applying(.addTemplate(.flStudioMixer), grid: grid), "one is enough")
        XCTAssertEqual(try c.applying(.removePage(pageID: c.pages[2].pageID), grid: grid), base)

        let layout = c.layout(grid: grid)
        XCTAssertEqual(layout.pages.count, 3, "no menu page")
        XCTAssertEqual(layout.pages.map(\.app), [nil, nil, true])
        XCTAssertEqual(layout.pages[2].controls.count,
                       5 + 8 * 5 + 4 + 7 + FLStudioDetailSlot.all.count + FLPluginSlot.all.count
                       + FLPadSlot.all.count)
        XCTAssertEqual(Set(layout.pages[2].controls.map(\.controlID)).count, 125 + 33 + 6 + 24 * 11 + 20)
        // Controllers the user's own pages are likely to use stay free.
        XCTAssertTrue([0, 1, 7, 10, 11, 64].allSatisfy { FLStudioMixer.track($0) == nil })
    }

    func testGroupsNamesAndLevels() throws {
        let core = try core()
        var view = DynamicView()
        func s(_ id: String) -> ControlState? { core.controlStates(view: view)["deckos.flStudio." + id] }
        // Before FL Studio answers: 100%, generic names, every group.
        XCTAssertEqual(s("master")?.title, "Master")
        XCTAssertEqual(s("master")?.badge, DynamicText.flStudioSilent)
        XCTAssertEqual(s("0.volume")?.value, 0.8)
        XCTAssertEqual(s("group.3")?.title, "25-32")
        view.flStudioGroup = 1
        XCTAssertEqual(s("0.volume")?.title, "Track 9")
        XCTAssertEqual(s("group.1")?.active, true)

        // Ten tracks: the second group has two, there is no third.
        let levels = Self.ump([0xF0, 0x7D, 0x64, 0x4F, 4] + [UInt8](repeating: 127, count: 44) + [0xF7])
        XCTAssertTrue(core.receiveFLStudio(levels, now: 10))
        XCTAssertFalse(core.receiveFLStudio(levels, now: 11))
        XCTAssertNil(s("master")?.badge)
        XCTAssertEqual(s("1.volume")?.title, "Track 10")
        XCTAssertEqual(s("2.volume")?.hidden, true)
        XCTAssertEqual(s("group.2")?.hidden, true)
        XCTAssertNil(s("1.volume")?.levels, "only while the page is shown")
        view.showsLevels = true
        XCTAssertEqual(s("1.volume")?.levels, [1, 1])
        XCTAssertFalse(core.expireFLStudio(now: 15))
        XCTAssertTrue(core.expireFLStudio(now: 16))
        XCTAssertNil(s("1.volume")?.levels)
    }

    /// Own volume wins over a report that was already on its way.
    func testReportOnItsWayDoesNotMoveTheFaderBack() throws {
        let core = try core()
        XCTAssertEqual(core.setFLStudioVolume(3, 0.8, now: 20), [.midi([0xBF, 23, 102])])
        XCTAssertEqual(core.setFLStudioVolume(3, 0.801, now: 20), [], "same step")
        _ = core.receiveFLStudio([0x20BF_1732], now: 20.1)
        XCTAssertEqual(core.flStudio.volume(3), 0.8)
        _ = core.receiveFLStudio([0x20BF_1732], now: 20.5)
        XCTAssertEqual(core.flStudio.volume(3), 50 / 127.0)
        XCTAssertEqual(core.toggleFLStudio(.mute, 32, now: 21), [.midi([0xBE, 52, 127])])
        XCTAssertEqual(core.toggleFLStudio(.mute, 32, now: 22), [.midi([0xBE, 52, 0])])
    }

    func testAppTab() throws {
        let core = try core()
        let fl = core.config.pages[2].pageID
        func remote(_ current: String) -> [String] {
            RemoteViewState(snapshot: core.snapshot(currentPageID: current)).tabs.map(\.pageID)
        }
        XCTAssertEqual(remote("home"), ["home", "deck"])
        XCTAssertEqual(remote(fl), ["home", "deck", fl], "stays while it is shown")
        core.frontmostBundleID = FLStudioMixer.bundleID
        XCTAssertEqual(core.appTabPageID, fl)
        // The tab has the app's name and, once DeckHost has rendered it, its icon.
        XCTAssertTrue(core.appsMissingIcons.contains(FLStudioMixer.bundleID))
        XCTAssertTrue(core.icons.setAppIcon(bundleID: FLStudioMixer.bundleID, png: Data([1])))
        let remoteState = RemoteViewState(snapshot: core.snapshot(currentPageID: "home"))
        let tab = try XCTUnwrap(remoteState.tabs.last.flatMap(remoteState.appTab))
        XCTAssertEqual(tab.title, "FL Studio")
        XCTAssertEqual(tab.iconHash, core.icons.iconHash(bundleID: FLStudioMixer.bundleID))
        XCTAssertNil(remoteState.appTab(remoteState.tabs[0]))
        XCTAssertEqual(remote("home"), ["home", "deck", fl])
        XCTAssertEqual(core.tabPageIDs(current: "home"), ["home", "deck", fl])
    }

    /// Values of the detail window: their steps, and the track they are for.
    func testDetail() throws {
        let core = try core()
        func s(_ id: String) -> ControlState? { core.controlStates()["deckos.flStudio.detail." + id] }
        func report(_ data: [UInt8], _ now: Double) {
            _ = core.receiveFLStudio(Self.ump([0xF0, 0x7D, 0x64, 0x4F] + data + [0xF7]), now: now)
        }
        XCTAssertEqual(s("pan")?.hidden, true, "nothing known yet")
        XCTAssertEqual(s("volume")?.value, 0.8)
        report([3, 0, 0, 0, 0, 5], 10)
        XCTAssertEqual(s("pan")?.hidden, true)
        report([5, 5, 64, 1, 0, 1, 127, 9, 0, 0], 10)
        report([6, 5, 9] + Array("5278".utf8), 10)
        report([7, 5, 3, 102, 40, 0], 10)
        XCTAssertEqual(s("pan")?.value, 0.5)
        XCTAssertEqual(s("width")?.value, 0)
        XCTAssertEqual(s("effect.0")?.active, true)
        XCTAssertEqual(s("effect.0.mix")?.value, 1)
        XCTAssertNil(s("effect.9")?.active)
        XCTAssertEqual(s("effect.9")?.title, "Rx")
        XCTAssertEqual(s("effect.1")?.hidden, true)
        XCTAssertEqual(s("send.0")?.value, 0.8)
        XCTAssertEqual(s("send.1")?.title, "Track 40")
        XCTAssertEqual(s("send.2")?.hidden, true)

        let track: OutputMessage = .midi([0xBB, 119, 5])
        XCTAssertEqual(core.setFLStudio(.pan, 5, 1, now: 20), [track, .midi([0xBB, 20, 127])])
        XCTAssertEqual(core.setFLStudio(.pan, 5, 1, now: 20), [], "same step")
        XCTAssertEqual(core.setFLStudio(.send(3), 5, 0, now: 20),
                       [track, .midi([0xBB, 118, 3]), .midi([0xBB, 117, 0])])
        XCTAssertEqual(core.toggleFLStudio(.effect(9), 5, now: 20), [track, .midi([0xBB, 69, 127])])
        XCTAssertEqual(core.setFLStudio(.pan, 4, 0, now: 20), [], "another track")
        XCTAssertEqual(core.setFLStudio(.mix(1), 5, 0, now: 20), [], "an empty slot")
        // A report already on its way does not move them back; later ones do.
        for (now, pan, send, on) in [(20.1, 1.0, 0.0, true), (20.5, 0.5, 0.8, nil)] as [(Double, Double, Double, Bool?)] {
            report([5, 5, 64, 1, 0, 1, 127, 9, 0, 0], now)
            report([7, 5, 3, 102], now)
            XCTAssertEqual(s("pan")?.value, pan)
            XCTAssertEqual(s("effect.9")?.active, on)
            XCTAssertEqual(s("send.0")?.value, send)
            XCTAssertEqual(s("send.1")?.hidden, true, "that send is gone")
        }
        // Another track is selected: nothing of the old one is shown.
        _ = core.selectFLStudioTrack(6, now: 30)
        XCTAssertEqual(s("pan")?.hidden, true)
        report([5, 6, 64, 64, 9, 1, 1], 31)
        XCTAssertEqual(s("effect.9")?.title, "")
        XCTAssertEqual(s("send.0")?.hidden, true)
        for p in [FLStudioParameter.pan, .width] {
            XCTAssertEqual([0, 0.5, 1].map { p.value(step: p.step($0)) }, [0, 0.5, 1])
        }
    }

    func testScriptHeader() {
        let lines = FLStudioMixer.script.split(separator: "\n")
        XCTAssertEqual(lines[0], "# name=deckOS")
        XCTAssertEqual(lines[1], "# supportedDevices=deckOS")
        XCTAssertTrue(FLStudioMixer.scriptName.hasPrefix("device_"))
        XCTAssertTrue(FLStudioMixer.script.allSatisfy(\.isASCII))
    }

    /// Runs the script against a fake `mixer` with what the pages send.
    func testScriptMovesTheMixer() throws {
        guard let python = ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
            .first(where: FileManager.default.isExecutableFile) else { throw XCTSkip("no python3") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Messages made by the host: fader 1 to the top, 32 to 0 dB, Master; mute 3 on, on, off.
        let host = try core()
        func bytes(_ m: [OutputMessage]) -> [UInt8] {
            guard case .midi(let b)? = m.first else { return [] }
            return b
        }
        let messages = [
            bytes(host.setFLStudioVolume(1, 1, now: 0)), bytes(host.setFLStudioVolume(32, 0.8, now: 0)),
            bytes(host.setFLStudioVolume(0, 0, now: 0)),
            bytes(host.toggleFLStudio(.mute, 3, now: 0)), [0xBE, 23, 127], bytes(host.toggleFLStudio(.mute, 3, now: 0)),
            bytes(host.toggleFLStudio(.solo, 2, now: 0)), bytes(host.toggleFLStudio(.arm, 0, now: 0)),
            bytes(host.selectFLStudioTrack(1, now: 0)),
            [0xB0, 20, 5],   // another channel
            [0xBF, 53, 5],   // another controller
            [0x9F, 20, 5],   // a note
        ]
        try Data("""
        import mixer
        def processRECEvent(i, v, flags): mixer.calls.append("event %d %d" % (i, v))
        """.utf8).write(to: dir.appendingPathComponent("general.py"))
        try Data("""
        def getPluginName(t, s, user=False): return "Reeverb %d" % s if not user else "Hall" if s == 2 else ""
        """.utf8).write(to: dir.appendingPathComponent("plugins.py"))
        try Data(FLStudioMixer.script.utf8).write(to: dir.appendingPathComponent("device_deckOS.py"))
        try Data("""
        MIDI_CONTROLCHANGE, PEAK_L, PEAK_R = 0xB0, 0, 1
        FPT_Metronome, FPT_LoopRecord, FPT_CountDown = 110, 113, 115
        curfxScrollToMakeVisible = 1
        REC_Plug_Mute, REC_UpdateValue, REC_UpdateControl = 5, 1, 16
        """.utf8).write(to: dir.appendingPathComponent("midi.py"))
        try Data("def ColorToRGB(c): return (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF\n".utf8)
            .write(to: dir.appendingPathComponent("utils.py"))
        try Data("""
        out, assigned = [], True
        def isAssigned(): return assigned
        def midiOutMsg(m): out.append([m & 0xFF, m >> 8 & 0xFF, m >> 16 & 0xFF])
        def midiOutSysex(b): out.append(list(b))
        """.utf8).write(to: dir.appendingPathComponent("device.py"))
        try Data("""
        import mixer
        def note(x): mixer.calls.append(x)
        def start(): note("play")
        def stop(): note("stop")
        def record(): note("record")
        def setLoopMode(): note("mode")
        def globalTransport(c, v): note("global %d" % c)
        def isPlaying(): return True
        def isRecording(): return False
        def getLoopMode(): return 1
        def getSongPosHint(): return "12:03:00"
        """.utf8).write(to: dir.appendingPathComponent("transport.py"))
        try Data("""
        def isMetronomeEnabled(): return 1
        def isPrecountEnabled(): return 0
        def isLoopRecEnabled(): return 0
        """.utf8).write(to: dir.appendingPathComponent("ui.py"))
        try Data("""
        vols = {}
        def getTrackVolume(t): return vols.get(t, 0.8)
        def getTrackName(t): return "Bas \u{130}" if t == 2 else "Insert %d" % t
        def getTrackColor(t): return -0x565149 if t == 1 else 0x3A7BD5
        peaks = {0: (1.0, 2.0)}
        def getTrackPeaks(t, side): return peaks.get(t, (0, 0))[side]
        calls, muted, count, unsafe = [], set(), 127, False
        def trackCount(): return count
        def isTrackMuted(t): return t in muted
        def setTrackVolume(t, v):
            if unsafe: raise TypeError("Operation unsafe at current time")
            calls.append("vol %d %.3f" % (t, v))
        solo, armed = set(), set()
        def isTrackSolo(t): return t in solo
        def isTrackArmed(t): return t in armed
        def soloTrack(t): solo.symmetric_difference_update({t}); calls.append("solo %d" % t)
        def armTrack(t): armed.symmetric_difference_update({t}); calls.append("arm %d" % t)
        selected = 0
        def trackNumber(): return selected
        def setTrackNumber(t, flags):
            global selected
            selected = t; calls.append("select %d %d" % (t, flags))
        def getCurrentTempo(): return 127500
        pans, seps, mixes = {}, {}, {(1, 2): 0.5, (1, 12): 1.0}
        routes, off = {(1, 0): 0.8, (1, 3): 0.8, (1, 11): 0.25}, {(1, 12)}
        def getTrackPan(t): return pans.get(t, 0.0)
        def setTrackPan(t, v): calls.append("pan %d %.3f" % (t, v))
        def getTrackStereoSep(t): return seps.get(t, 0.0)
        def setTrackStereoSep(t, v): calls.append("sep %d %.3f" % (t, v))
        def getSlotCount(t): return 13
        def isTrackPluginValid(t, s): return (t, s) in mixes
        def getTrackPluginId(t, s): return t * 1000 + s * 10
        def getPluginMixLevel(t, s): return mixes[(t, s)]
        def setPluginMixLevel(t, s, v): calls.append("mix %d %d %.3f" % (t, s, v))
        def getPluginMuteState(t, s): return 0 if (t, s) in off else 1
        def getRouteSendActive(t, d): return (t, d) in routes
        def getRouteToLevel(t, d): return routes[(t, d)]
        def setRouteToLevel(t, d, v): calls.append("send %d %d %.3f" % (t, d, v))
        def muteTrack(t):
            muted.symmetric_difference_update({t}); calls.append("mute %d %s" % (t, t in muted))
        """.utf8).write(to: dir.appendingPathComponent("mixer.py"))
        try Data("""
        import device_deckOS as d, mixer
        class E: pass
        def send(b):
            e = E(); e.status = b[0]; e.midiId = b[0] & 0xF0; e.midiChan = b[0] & 0xF
            e.data1, e.data2, e.handled = b[1], b[2], False
            d.OnMidiMsg(e); return e.handled
        print([send(m) for m in \(messages.map { m in m.map { Int($0) } })])
        mixer.count = 6  # Master, 4 inserts, Current
        send([0xBF, 25, 9])
        for m in \(FLStudioTransport.allCases.map { bytes(host.flStudioTransportMessage($0)) }): send(m)
        send([0xBC, 102, 0])  # a release does nothing
        assert not send([0xBB, 7, 1])  # a key of the user's own
        mixer.unsafe = True
        send([0xBF, 20, 9])
        mixer.unsafe, mixer.count = False, 13
        # Slot 3 is empty, track 4 is no send of track 1, 0 is Master and 12 does not exist.
        for c, v in [(119, 1), (20, 64), (20, 1), (21, 127), (32, 127), (33, 127), (62, 0), (118, 3), (117, 102),
                     (118, 4), (117, 0), (118, 0), (117, 0), (119, 12), (20, 64)]: send([0xBB, c, v])
        print(mixer.calls)
        mixer.pans[1] = 0.5
        import device, json, time
        clock = [1000.0]
        time.time = lambda: clock[0]
        mixer.unsafe = False
        def idle():
            device.out.clear(); clock[0] += 0.1; d.OnIdle(); return device.out[:]
        d.OnInit()  # forget what was sent: everything goes out
        first = [m for _ in range(4) for m in idle()]  # names and switches take turns
        device.out.clear(); d.OnIdle(); early = len(device.out)
        second = idle()
        mixer.vols[1] = 1.0; mixer.muted.add(4)
        print(json.dumps([first, [[early, len(second)]], [m for _ in range(4) for m in idle()]]))
        """.utf8).write(to: dir.appendingPathComponent("run.py"))
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = [dir.appendingPathComponent("run.py").path]
        p.standardOutput = out
        try p.run()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        let lines = text.split(separator: "\n").map { String($0) }
        XCTAssertEqual(lines.prefix(2).joined(separator: "\n"), """
        [True, True, True, True, True, True, True, True, True, False, False, False]
        ['vol 1 1.000', 'vol 32 0.800', 'vol 0 0.000', 'mute 3 True', 'mute 3 False', 'solo 2', 'arm 0', 'select 1 1', 'play', 'stop', 'record', 'mode', 'global 110', \
        'global 115', 'global 113', 'pan 1 0.000', 'pan 1 -1.000', 'sep 1 1.000', 'mix 1 2 1.000', 'event 1025 0', 'send 1 3 0.800']
        """)

        // What FL Studio sends back, read by the host.
        let sent = try JSONDecoder().decode([[[UInt8]]].self, from: Data(try XCTUnwrap(lines.last).utf8))
        XCTAssertEqual(sent[1], [[0, 5]], "nothing changed: only one track again")
        let core = try core()
        func receive(_ m: [[UInt8]]) -> Bool {
            core.receiveFLStudio(m.flatMap { Self.ump($0) }, now: 100)
        }
        XCTAssertTrue(receive(sent[0]))
        XCTAssertFalse(receive(sent[0]))
        var view = DynamicView()
        view.showsLevels = true
        var states = core.controlStates(view: view)
        XCTAssertEqual(states["deckos.flStudio.1.volume"]?.value, 0.8)
        XCTAssertEqual(states["deckos.flStudio.1.volume"]?.title, "Bas \u{130}")
        XCTAssertEqual(states["deckos.flStudio.1.volume"]?.color, 0x3A7BD5)
        XCTAssertEqual(states["deckos.flStudio.0.volume"]?.color, 0xA9AEB7, "a negative colour")
        XCTAssertEqual(states["deckos.flStudio.1.volume"]?.levels, [0, 0])
        XCTAssertEqual(states["deckos.flStudio.master"]?.levels, [0.909, 1])
        XCTAssertEqual(states["deckos.flStudio.group.1"]?.title, "9-16")
        XCTAssertEqual(states["deckos.flStudio.group.2"]?.hidden, true)
        XCTAssertEqual(states["deckos.flStudio.0.select"]?.active, true)
        XCTAssertNil(states["deckos.flStudio.master.select"]?.active)
        XCTAssertEqual(states["deckos.flStudio.selected"]?.title, "Insert 1")
        XCTAssertNil(states["deckos.flStudio.3.mute"]?.active)
        XCTAssertEqual(states["deckos.flStudio.1.solo"]?.active, true)
        XCTAssertEqual(states["deckos.flStudio.master.arm"]?.active, true)
        XCTAssertEqual(states["deckos.flStudio.transport.record"]?.subtitle, "Insert 0")
        XCTAssertNil(states["deckos.flStudio.transport.record"]?.active)
        XCTAssertEqual(states["deckos.flStudio.transport.play"],
                       ControlState(title: "Play/Pause", enabled: true, subtitle: "12:03:00", note: "127.5", active: true))
        XCTAssertEqual(FLStudioTransport.allCases.filter { core.flStudio.transport!.on.contains($0) },
                       [.play, .songMode, .metronome])
        func detail(_ id: String) -> ControlState? { states["deckos.flStudio.detail." + id] }
        XCTAssertEqual(try XCTUnwrap(detail("pan")?.value), 0.75, accuracy: 0.01)
        XCTAssertEqual(detail("width")?.value, 0.5)
        XCTAssertEqual(detail("effect.2")?.title, "Hall")
        XCTAssertEqual(detail("effect.2")?.active, true)
        XCTAssertEqual(detail("effect.12.mix")?.title, "Reeverb 12")
        XCTAssertNil(detail("effect.12")?.active)
        XCTAssertEqual(detail("send.0"), ControlState(title: "Insert 3", value: 0.8, enabled: true, color: 0x3A7BD5))
        XCTAssertEqual(detail("send.1")?.title, "Insert 11", "Master is not a send")
        XCTAssertEqual(detail("send.2")?.hidden, true)
        XCTAssertTrue(receive(sent[2]))
        states = core.controlStates(view: view)
        XCTAssertEqual(states["deckos.flStudio.0.volume"]?.value, 1)
        XCTAssertEqual(states["deckos.flStudio.3.mute"]?.active, true)
    }

    /// One MIDI 1.0 message as Universal MIDI Packet words, as CoreMIDI converts it.
    static func ump(_ m: [UInt8]) -> [UInt32] {
        guard m[0] == 0xF0 else {
            return [0x2000_0000 | UInt32(m[0]) << 16 | UInt32(m[1]) << 8 | UInt32(m[2])]
        }
        let data = Array(m.dropFirst().dropLast())
        let chunks = stride(from: 0, to: data.count, by: 6).map { Array(data[$0 ..< min($0 + 6, data.count)]) }
        return chunks.enumerated().flatMap { i, c -> [UInt32] in
            let status: UInt32 = chunks.count == 1 ? 0 : i == 0 ? 1 : i == chunks.count - 1 ? 3 : 2
            let padded: [UInt8] = c + [0, 0, 0, 0, 0, 0]
            let b: [UInt32] = padded.map { UInt32($0) }
            let head: UInt32 = 0x3000_0000 | status << 20 | UInt32(c.count) << 16
            let first: UInt32 = head | b[0] << 8 | b[1]
            let second: UInt32 = b[2] << 24 | b[3] << 16 | b[4] << 8 | b[5]
            return [first, second]
        }
    }

    func testFeedbackDropsWhatIsNotTheMixers() {
        var f = FLStudioFeedback()
        func sysEx(_ data: [UInt8]) -> [UInt32] { Self.ump([0xF0] + data + [0xF7]) }
        let header = FLStudioFeedback.sysExHeader
        func track(_ n: UInt8, _ hex: String) -> [UInt32] { sysEx(header + [1, n] + Array(hex.utf8)) }
        XCTAssertEqual(f.receive([0x20B0_1405, 0x20BF_4A05, 0x209F_1405, 0x20BE_3505]), [])
        XCTAssertEqual(f.receive([0x3016_7D64]), [], "cut packet")
        XCTAssertEqual(f.receive(track(33, "00000041")), [.track(33, name: "A", color: 0)], "a send's target")
        XCTAssertEqual(f.receive(track(1, "000000" + String(repeating: "41", count: 62))),
                       [.track(1, name: String(repeating: "A", count: 48), color: 0)], "a name has 48 bytes")
        // Detail of the selected track: cut, a track or slot the page does not have, too many sends.
        let bad: [[UInt8]] = [[5, 1, 64], [5, 1, 64, 64, 0, 1], [5, 33, 64, 64], [5, 1, 64, 64, 25, 1, 127],
                              [6, 1], [6, 1, 25], [6, 33, 0, 0x34, 0x31], [6, 1, 0, 0x34], [7, 33], [7, 1, 2],
                              [7, 1] + [UInt8](repeating: 1, count: 34), [8, 1, 1]]
        for data in bad { XCTAssertEqual(f.receive(sysEx(header + data)), [], "\(data)") }
        XCTAssertEqual(f.receive(track(1, "0000004")), [])
        XCTAssertEqual(f.receive(track(1, "0000")), [], "no colour")
        XCTAssertEqual(f.receive(track(1, "000000zz")), [])
        XCTAssertEqual(f.receive(sysEx(header + [4, 1, 2, 3])), [], "odd")
        XCTAssertEqual(f.receive(sysEx(header + [4] + [UInt8](repeating: 1, count: 136))), [], "too many tracks")
        XCTAssertEqual(f.receive(track(1, String(repeating: "4", count: 400))), [], "too long")
        XCTAssertEqual(f.receive(sysEx(header + [3, 1, 0, 0, 0])), [], "cut")
        XCTAssertEqual(f.receive(sysEx(header + [3, 1, 0, 0, 0, 0] + [UInt8](repeating: 0x31, count: 17))), [])
        // Bidi override and newline go; a cut character too; then normal messages still work.
        XCTAssertEqual(f.receive(track(1, "ff800041e280ae0a42c4") + [0x20BF_1466, 0x20BE_157F]),
                       [.track(1, name: "AB", color: 0xFF8000), .volume(track: 0, step: 102),
                        .flag(.mute, track: 1, true)])
    }
}

/// The page over a real connection (protocol.md 7.3 "App tab", 7.5).
extension AutoPagesTests {
    private func flCore() throws -> HostCore {
        let c = core(rules: [], idle: 1)
        let config = try c.config.applying(.addTemplate(.flStudioMixer), grid: c.grid)
        return HostCore(hostID: c.hostID, registry: c.registry, config: config, grid: c.grid, app: c.app,
                        supportedActions: [.midiCC])
    }

    private func outputs(_ outs: [HostOutput]) -> [[OutputMessage]] {
        outs.compactMap { if case .runDynamic(.output(let m), _) = $0 { return m } else { return nil } }
    }

    private func input(_ link: Link, _ outs: [RemoteOutput], now: Double) -> [HostOutput] {
        outs.flatMap { out -> [HostOutput] in
            guard case .send(let d) = out else { return [] }
            return link.host.receive(d, now: now)
        }
    }

    func testFLStudioMixer_AppTabKeepsThePageWhileTheAppIsInFront() throws {
        let c = try flCore()
        let fl = try XCTUnwrap(c.config.pages.last?.pageID)
        let link = Link(c, app: app)
        c.frontmostBundleID = FLStudioMixer.bundleID
        link.advance(to: 30)
        XCTAssertEqual(link.shown, [String](), "the tab appears, the page does not change by itself")
        link.deliver(link.remote.requestPage(PageRequestBody(pageID: fl)))
        XCTAssertEqual(link.host.shownPageID, fl)
        link.advance(to: 200)
        XCTAssertEqual(link.host.shownPageID, fl, "no idle return while FL Studio is in front")
        c.frontmostBundleID = "com.apple.Safari"
        link.advance(to: 400)
        XCTAssertNotEqual(link.host.shownPageID, fl)
    }

    func testFLStudioMixer_FirstInTheFileIsNotTheFirstPage() throws {
        let c = try flCore()
        var config = c.config
        let page = config.pages.removeLast()
        config.pages.insert(page, at: 0)
        let core = HostCore(hostID: c.hostID, registry: c.registry, config: config, grid: c.grid, app: c.app,
                            supportedActions: [.midiCC])
        let home = config.pages[1].pageID
        XCTAssertEqual(core.snapshot().layout.currentPageID, home)
        let link = Link(core, app: app)
        XCTAssertEqual(link.host.shownPageID, home)
        link.deliver(link.remote.requestPage(PageRequestBody(pageID: page.pageID)))
        XCTAssertEqual(link.host.shownPageID, page.pageID)
        core.frontmostBundleID = "com.apple.Safari"
        link.advance(to: 400)
        XCTAssertEqual(link.host.shownPageID, home)
    }

    func testFLStudioMixer_DragStaysOnItsTrackAndLevelsOnlyGoToTheMixer() throws {
        let c = try flCore()
        let fl = try XCTUnwrap(c.config.pages.last?.pageID)
        let link = Link(c, app: app)
        let levels = FLStudioMixerTests.ump([0xF0, 0x7D, 0x64, 0x4F, 4] + (0..<132).map { $0 % 2 == 0 ? 2 : 74 } + [0xF7])
        XCTAssertTrue(c.receiveFLStudio(levels, now: 1))
        XCTAssertEqual(link.host.flStudioChanged(), [], "another page is shown")
        link.deliver(link.remote.requestPage(PageRequestBody(pageID: fl)))
        let id = DynamicSlot.flStudioVolume(0).controlID
        XCTAssertEqual(link.remote.view?.states[id]?.levels, [0.5, 0.5])

        let begin = input(link, link.remote.fader(controlID: id, phase: .begin, value: 1, t: 2), now: 2)
        XCTAssertEqual(outputs(begin), [[.midi([0xBF, 21, 127])]])
        _ = input(link, link.remote.press(controlID: DynamicSlot.flStudioGroup(1).controlID, event: .down, t: 2.1),
                  now: 2.1)
        let late = input(link, link.remote.fader(controlID: id, phase: .end, value: 0, t: 2.2), now: 2.2)
        XCTAssertEqual(outputs(late), [], "track 9 is in the slot now")
        let mute = input(link, link.remote.press(controlID: DynamicSlot.flStudioSwitch(.mute, 0).controlID, event: .down, t: 3),
                         now: 3)
        XCTAssertEqual(outputs(mute), [[.midi([0xBE, 29, 127])]])
    }
}
