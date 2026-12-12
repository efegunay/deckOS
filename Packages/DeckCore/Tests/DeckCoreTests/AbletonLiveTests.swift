import XCTest
@testable import DeckCore

/// The Ableton Live Mixer page and script (config.md "Ableton Live Mixer", protocol.md 7.5, security.md 5.13).
final class AbletonLiveTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: []),
                                  PageConfig(pageID: "deck", title: "Deck", controls: [])])

    private func core() throws -> HostCore {
        HostCore(hostID: "h", registry: DeviceRegistry(), config: try base.applying(.addTemplate(.abletonMixer), grid: grid),
                 grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    private static func sysEx(_ data: [UInt8]) -> [UInt32] {
        FLStudioMixerTests.ump([0xF0, 0x7D, 0x64, 0x41] + data + [0xF7])
    }

    func testTemplateAddsOneAppPage() throws {
        let c = try base.applying(.addTemplate(.abletonMixer), grid: grid)
        XCTAssertTrue(c.usesMIDI && c.hasAbletonPage && !c.hasFLStudioPage)
        XCTAssertEqual(c.pages.map(\.title), ["Home", "Deck", "Ableton Live"])
        XCTAssertEqual(c.pages[2].dynamic, .ableton)
        XCTAssertEqual(try HostConfig.decode(c.encoded()), c)
        XCTAssertThrowsError(try c.applying(.addTemplate(.abletonMixer), grid: grid), "one is enough")
        // Both mixers fit in one config: they listen on other channels.
        XCTAssertNoThrow(try c.applying(.addTemplate(.flStudioMixer), grid: grid))

        let layout = c.layout(grid: grid)
        XCTAssertEqual(layout.pages.map(\.app), [nil, nil, true])
        let ids = layout.pages[2].controls.map(\.controlID)
        XCTAssertEqual(Set(ids).count, ids.count)
        // The mixer's controls; later areas of the page add their own.
        let mixer = ["master", "master.select", "selected"] + (0..<8).flatMap { i in
            ["volume", "mute", "solo", "arm", "select"].map { "\(i).\($0)" }
        } + AbletonTransport.allCases.map { "transport.\($0)" } + (0..<8).map { "group.\($0)" }
        XCTAssertTrue(Set(mixer.map { "deckos.ableton." + $0 }).isSubset(of: ids))
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("deckos.ableton.") })
        XCTAssertTrue(ids.contains("deckos.ableton.7.arm"))
        XCTAssertTrue(ids.contains("deckos.ableton.transport.sessionRecord"))
        XCTAssertEqual(DynamicPageKind.ableton.appBundleID, "com.ableton.live")
        XCTAssertEqual(DynamicPageKind.ableton.appName, "Ableton Live")
    }

    /// FL Studio's detail window: pan, width, effect mix and on/off, a send (its own channel 12).
    static let flDetail: [OutputMessage] = [FLStudioParameter.pan, .width, .mix(0), .mix(24), .effect(0),
                                            .effect(24), .send(3)].flatMap { $0.messages(track: 1, 0) }

    /// deckOS's controllers for Live never meet FL Studio's, its detail window included.
    func testChannelsApartFromFLStudio() throws {
        let core = try core()
        let live = [core.setAbletonVolume(1, 0.5, now: 0), core.toggleAbleton(.mute, 1, now: 0),
                    core.toggleAbleton(.solo, 1, now: 0), core.toggleAbleton(.arm, 1, now: 0),
                    core.selectAbletonTrack(1, now: 0), core.abletonTransportMessage(.tempoUp)].flatMap { $0 }
        let fl = [core.setFLStudioVolume(1, 0.5, now: 0), core.toggleFLStudio(.mute, 1, now: 0),
                  core.selectFLStudioTrack(1, now: 0)].flatMap { $0 } + Self.flDetail
        func channels(_ m: [OutputMessage]) -> Set<UInt8> {
            Set(m.compactMap { if case .midi(let b) = $0 { return b[0] & 0x0F } else { return nil } })
        }
        XCTAssertEqual(channels(live), [4, 5, 6, 7])
        XCTAssertTrue(channels(live).isDisjoint(with: channels(fl)))
        XCTAssertEqual(AbletonLive.firstCC + AbletonLive.tracks, 84, "below the transport controllers")
        XCTAssertLessThan(AbletonLive.firstCC + AbletonLive.tracks, AbletonTransport.firstCC)
        XCTAssertEqual(AbletonTransport.firstCC + AbletonTransport.allCases.count, AbletonTransport.selectCC)
    }

    func testMessagesFromTheHost() throws {
        let core = try core()
        XCTAssertEqual(core.setAbletonVolume(3, 0.85, now: 20), [.midi([0xB7, 23, 108])])
        XCTAssertEqual(core.setAbletonVolume(3, 0.851, now: 20), [], "same step")
        XCTAssertEqual(core.ableton.volume(3), 0.85)
        XCTAssertEqual(core.toggleAbleton(.mute, 64, now: 21), [.midi([0xB6, 84, 127])])
        XCTAssertEqual(core.toggleAbleton(.mute, 64, now: 22), [.midi([0xB6, 84, 0])])
        XCTAssertEqual(core.toggleAbleton(.solo, 2, now: 22), [.midi([0xB5, 22, 127])])
        XCTAssertEqual(core.toggleAbleton(.arm, 2, now: 22), [.midi([0xB4, 22, 127])])
        XCTAssertEqual(core.selectAbletonTrack(0, now: 22), [.midi([0xB4, 111, 0])])
        XCTAssertEqual(core.abletonTransportMessage(.play), [.midi([0xB4, 102, 127])])
        XCTAssertEqual(core.abletonTransportMessage(.tempoUp), [.midi([0xB4, 110, 127])])

        // A report already on its way does not move the fader back; a later one does.
        _ = core.receiveAbleton(Self.sysEx([2, 3, 50, 0] + Array("-12 dB".utf8)), now: 20.1)
        XCTAssertEqual(core.ableton.volume(3), 0.85)
        XCTAssertEqual(core.ableton.volumeText[3], "-12 dB", "the text is Live's own")
        _ = core.receiveAbleton(Self.sysEx([2, 3, 50, 0] + Array("-12 dB".utf8)), now: 20.5)
        XCTAssertEqual(core.ableton.volume(3), 50 / 127.0)
    }

    func testGroupsNamesLevelsAndExpiry() throws {
        let core = try core()
        var view = DynamicView()
        func s(_ id: String) -> ControlState? { core.controlStates(view: view)["deckos.ableton." + id] }
        // Before Live answers: 0 dB, generic names, every group.
        XCTAssertEqual(s("master")?.title, "Main")
        XCTAssertEqual(s("master")?.badge, DynamicText.abletonSilent)
        XCTAssertEqual(s("0.volume")?.value, 0.85)
        XCTAssertEqual(s("0.volume")?.title, "1")
        XCTAssertEqual(s("0.arm")?.hidden, nil)
        XCTAssertEqual(s("group.7")?.title, "57-64")
        view.abletonGroup = 1
        XCTAssertEqual(s("0.volume")?.title, "9")

        // Ten tracks: the second group has two, there is no third.
        let levels = Self.sysEx([4] + [UInt8](repeating: 127, count: 44))
        XCTAssertTrue(core.receiveAbleton(levels, now: 10))
        XCTAssertFalse(core.receiveAbleton(levels, now: 11))
        XCTAssertNil(s("master")?.badge)
        XCTAssertEqual(s("1.volume")?.title, "10")
        XCTAssertEqual(s("2.volume")?.hidden, true)
        XCTAssertEqual(s("group.2")?.hidden, true)
        XCTAssertNil(s("1.volume")?.levels, "only while the page is shown")
        view.showsLevels = true
        XCTAssertNil(s("1.volume")?.levels, "not while FL Studio's page is shown")
        view.showsAbletonLevels = true
        XCTAssertEqual(s("1.volume")?.levels, [1, 1])
        // Once Live has answered, a track that cannot be armed (a group, a return) has no arm key.
        XCTAssertEqual(s("1.arm")?.hidden, true)
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([2, 10, 100, 0x0C]), now: 11))
        XCTAssertEqual(s("1.arm")?.active, true)
        XCTAssertEqual(s("transport.record")?.subtitle, "10")

        XCTAssertFalse(core.expireAbleton(now: 15))
        XCTAssertTrue(core.expireAbleton(now: 16))
        XCTAssertNil(s("1.volume")?.levels)
        XCTAssertEqual(s("master")?.badge, DynamicText.abletonSilent)
    }

    /// Bad and foreign SysEx change nothing (security.md 5.13).
    func testUntrustedInput() throws {
        let core = try core()
        let bad: [[UInt8]] = [
            [1, 3] + Array("zz".utf8),           // not hex
            [1, 65] + Array("ff0000".utf8),      // no such track
            [2, 1],                              // too short
            [2, 1, 2, 0] + [UInt8](repeating: 0x41, count: 17),  // text too long
            [3, 0, 0, 0],                        // too short
            [4, 1, 2],                           // not left and right
            [4] + [UInt8](repeating: 1, count: 4 * 66),  // more tracks than there are
            [9, 1, 2, 3],                        // unknown
        ]
        for data in bad { XCTAssertFalse(core.receiveAbleton(Self.sysEx(data), now: 1), "\(data)") }
        // FL Studio's header, and CCs (Live answers only in SysEx).
        XCTAssertFalse(core.receiveAbleton(FLStudioMixerTests.ump([0xF0, 0x7D, 0x64, 0x4F, 4, 0, 0, 0, 0, 0xF7]), now: 1))
        XCTAssertFalse(core.receiveAbleton([0x20BB_1732], now: 1))
        XCTAssertFalse(core.ableton.connected)
        // A SysEx longer than any Live sends is dropped as a whole, also its end.
        let long = FLStudioMixerTests.ump([0xF0, 0x7D, 0x64, 0x41, 4] + [UInt8](repeating: 0, count: 300) + [0xF7])
        XCTAssertFalse(core.receiveAbleton(long, now: 1))
        // Names lose control characters; levels stop at +6 dB.
        let name = Array("ff8000".utf8) + Array("4c6561640a".utf8)  // "Lead\n"
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([1, 2] + name), now: 2))
        XCTAssertEqual(core.ableton.names[2], "Lead")
        XCTAssertEqual(core.ableton.colors[2], 0xFF8000)
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([4, 127, 127, 0, 0]), now: 2))
        XCTAssertEqual(core.ableton.levels, [660, 0])
    }

    func testTransportState() throws {
        let core = try core()
        var view = DynamicView()
        view.showsAbletonLevels = true
        // Playing, loop and metronome; 124.5 BPM; track 2 selected; position 25.3.1.
        let tempo = 124_500
        let data: [UInt8] = [3, 0b11001, UInt8(tempo >> 14), UInt8(tempo >> 7 & 0x7F), UInt8(tempo & 0x7F), 2]
        XCTAssertTrue(core.receiveAbleton(Self.sysEx(data + Array("25.3.1".utf8)), now: 1))
        let states = core.controlStates(view: view)
        XCTAssertEqual(states["deckos.ableton.transport.play"],
                       ControlState(title: "Play/Stop", enabled: true, subtitle: "25.3.1", note: "124.5", active: true))
        XCTAssertEqual(AbletonTransport.allCases.filter { core.ableton.transport!.on.contains($0) },
                       [.play, .loop, .metronome])
        XCTAssertEqual(states["deckos.ableton.1.select"]?.active, true)
        XCTAssertEqual(states["deckos.ableton.selected"]?.title, "2")
        XCTAssertNil(states["deckos.ableton.transport.tapTempo"]?.active)
        // Selected here wins over the report on its way.
        _ = core.selectAbletonTrack(5, now: 2)
        _ = core.receiveAbleton(Self.sysEx(data + Array("25.3.2".utf8)), now: 2.1)
        XCTAssertEqual(core.ableton.selected, 5)
        XCTAssertEqual(AbletonTransportState(tempo: 120_000).bpm, "120")
        XCTAssertEqual(AbletonTransportState(tempo: 98_250).bpm, "98.25")
    }

    func testAppTab() throws {
        let core = try core()
        let page = core.config.pages[2].pageID
        XCTAssertNil(core.appTabPageID)
        core.frontmostBundleID = AbletonLive.bundleID
        XCTAssertEqual(core.appTabPageID, page)
        XCTAssertTrue(core.appsMissingIcons.contains(AbletonLive.bundleID))
        XCTAssertEqual(core.tabPageIDs(current: "home"), ["home", "deck", page])
    }

    func testScriptText() {
        let script = AbletonLive.script
        XCTAssertTrue(script.allSatisfy(\.isASCII))
        XCTAssertTrue(script.contains("def create_instance(c_instance):"))
        XCTAssertTrue(script.contains("VOLUME_CHANNEL = 7  # 0-based"))
        XCTAssertTrue(script.contains("TRANSPORT_CC = 102"))
        XCTAssertTrue(script.contains("SELECT_CC = 111"))
        XCTAssertTrue(script.contains("HEADER = (0xF0, 0x7D, 0x64, 0x41)"))
    }

    /// Runs the script against a fake `Live` with what the page sends, and reads what it answers.
    func testScriptMovesLive() throws {
        guard let python = ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
            .first(where: FileManager.default.isExecutableFile) else { throw XCTSkip("no python3") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("_Framework"),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let host = try core()
        func bytes(_ m: [OutputMessage]) -> [Int] {
            guard case .midi(let b)? = m.first else { return [] }
            return b.map(Int.init)
        }
        let messages = [
            bytes(host.setAbletonVolume(1, 1, now: 0)), bytes(host.setAbletonVolume(2, 0.85, now: 0)),
            bytes(host.setAbletonVolume(0, 0, now: 0)),
            bytes(host.toggleAbleton(.mute, 2, now: 0)), bytes(host.toggleAbleton(.solo, 1, now: 0)),
            bytes(host.toggleAbleton(.arm, 1, now: 0)), bytes(host.toggleAbleton(.arm, 3, now: 0)),
            bytes(host.toggleAbleton(.mute, 0, now: 0)), bytes(host.selectAbletonTrack(2, now: 0)),
            bytes(host.setAbletonVolume(9, 1, now: 0)),  // no such track
            [0xB0, 20, 5],  // another channel
            [0x9B, 21, 5],  // a note
        ] + Self.flDetail.map { m -> [Int] in if case .midi(let b) = m { return b.map(Int.init) } else { return [] } }
          + AbletonTransport.allCases.map { bytes(host.abletonTransportMessage($0)) } + [[0xB4, 102, 0]]
        try Data("""
        class MidiMap:
            forwarded = []
            @staticmethod
            def forward_midi_cc(handle, map, channel, control): MidiMap.forwarded.append((channel, control))
        """.utf8).write(to: dir.appendingPathComponent("Live.py"))
        try Data().write(to: dir.appendingPathComponent("_Framework/__init__.py"))
        try Data("""
        class ControlSurface(object):
            def __init__(self, c_instance): self._c_instance = c_instance; self.out = []
            def song(self): return self._c_instance.song
            def build_midi_map(self, handle): pass
            def update_display(self): pass
            def disconnect(self): pass
            def _send_midi(self, m): self.out.append(list(m))
        """.utf8).write(to: dir.appendingPathComponent("_Framework/ControlSurface.py"))
        try Data(AbletonLive.script.utf8).write(to: dir.appendingPathComponent("deckOS.py"))
        try Data("""
        import json, Live, deckOS
        calls = []
        class Parameter:
            def __init__(self, v): self._v = v
            @property
            def value(self): return self._v
            @value.setter
            def value(self, v): self._v = v; calls.append("vol %.3f" % v)
            def str_for_value(self, v): return "%.1f dB" % (v * 10 - 8.5)
        class Mixer:
            def __init__(self): self.volume = Parameter(0.85)
        class Track:
            def __init__(self, name, color, armable=True, audio=True):
                self.name, self.color, self.can_be_armed, self.has_audio_output = name, color, armable, audio
                self.mixer_device = Mixer()
                for k in ("mute", "solo", "arm"): object.__setattr__(self, k, False)
                self.output_meter_left = self.output_meter_right = 0.0
            def __setattr__(self, k, v):
                if k in ("mute", "solo", "arm"): calls.append("%s %s %s" % (k, self.name, v))
                object.__setattr__(self, k, v)
        class View: pass
        class Time: bars, beats, sub_division = 25, 3, 1
        class Song:
            is_playing = record_mode = session_record = loop = False
            metronome = True
            tempo = 124.5
            def __init__(self):
                self.master_track = Track("Main", 0x112233, False)
                self.master_track.output_meter_left = self.master_track.output_meter_right = 1.0
                self.visible_tracks = [Track("Drums", 0xFF7A45), Track("B\u{e2}ss", 0x30D158),
                                       Track("Group", 0x5E5CE6, False, True)]
                self.view = View(); self.view.selected_track = self.master_track
            def start_playing(self): calls.append("play"); self.is_playing = True
            def stop_playing(self): calls.append("stop"); self.is_playing = False
            def tap_tempo(self): calls.append("tap")
            def get_current_beats_song_time(self): return Time()
            def __setattr__(self, k, v):
                if k in ("record_mode", "session_record", "loop", "metronome", "tempo"):
                    calls.append("%s %s" % (k, v))
                object.__setattr__(self, k, v)
        class Instance:
            def __init__(self): self.song = Song()
            def handle(self): return 1
        c = Instance()
        s = deckOS.create_instance(c)
        s.build_midi_map(0)
        assert (7, 20) in Live.MidiMap.forwarded and (4, 111) in Live.MidiMap.forwarded
        assert all(ch < 11 for ch, _ in Live.MidiMap.forwarded)  # never FL Studio's 12-16
        assert len(Live.MidiMap.forwarded) >= 4 * 65 + 10
        for m in \(messages): s.receive_midi(tuple(m))
        print(json.dumps(calls))
        calls.clear()
        print(c.song.view.selected_track.name)
        first = []
        for _ in range(4): s.out.clear(); s.update_display(); first += s.out
        s.out.clear(); s.update_display(); quiet = s.out[:]
        c.song.visible_tracks[0].mixer_device.volume._v = 0.5
        s.out.clear(); s.update_display()
        print(json.dumps([first, quiet, s.out]))
        """.utf8).write(to: dir.appendingPathComponent("run.py"))
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = [dir.appendingPathComponent("run.py").path]
        p.currentDirectoryURL = dir
        p.standardOutput = out
        try p.run()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        let lines = text.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines.first, """
        ["vol 1.000", "vol 0.850", "vol 0.000", "mute B\\u00e2ss True", "solo Drums True", "arm Drums True", \
        "play", "stop", "record_mode True", "session_record True", "loop True", "metronome False", "tap", \
        "tempo 123.0", "tempo 124.0"]
        """)
        XCTAssertEqual(lines.dropFirst().first, "B\u{e2}ss")

        // What Live sends back, read by the host.
        let sent = try JSONDecoder().decode([[[UInt8]]].self, from: Data(try XCTUnwrap(lines.last).utf8))
        XCTAssertTrue(sent[1].allSatisfy { $0[4] == 2 || $0[4] == 1 }, "nothing changed: one track again")
        XCTAssertTrue(sent.joined().allSatisfy { $0.first == 0xF0 && $0.last == 0xF7 && $0.dropFirst().dropLast().allSatisfy { $0 < 0x80 } })
        let core = try core()
        var view = DynamicView()
        view.showsAbletonLevels = true
        XCTAssertTrue(core.receiveAbleton(sent[0].flatMap { FLStudioMixerTests.ump($0) }, now: 100))
        var states = core.controlStates(view: view)
        XCTAssertEqual(states["deckos.ableton.master"]?.title, "Main")
        XCTAssertEqual(states["deckos.ableton.master"]?.value, 0)
        XCTAssertEqual(states["deckos.ableton.master"]?.subtitle, "-8.5 dB")
        XCTAssertEqual(states["deckos.ableton.master"]?.levels, [0.909, 0.909])
        XCTAssertEqual(states["deckos.ableton.0.volume"]?.title, "Drums")
        XCTAssertEqual(states["deckos.ableton.0.volume"]?.color, 0xFF7A45)
        XCTAssertEqual(states["deckos.ableton.0.volume"]?.value, 1)
        XCTAssertEqual(states["deckos.ableton.0.solo"]?.active, true)
        XCTAssertEqual(states["deckos.ableton.0.arm"]?.active, true)
        XCTAssertEqual(states["deckos.ableton.1.volume"]?.title, "B\u{e2}ss")
        XCTAssertEqual(states["deckos.ableton.1.volume"]?.value, 0.85)
        XCTAssertEqual(states["deckos.ableton.1.mute"]?.active, true)
        XCTAssertEqual(states["deckos.ableton.2.arm"]?.hidden, true, "a group cannot be armed")
        XCTAssertEqual(states["deckos.ableton.3.volume"]?.hidden, true)
        XCTAssertEqual(states["deckos.ableton.group.1"]?.hidden, true)
        XCTAssertEqual(states["deckos.ableton.1.select"]?.active, true)
        XCTAssertEqual(states["deckos.ableton.selected"]?.title, "B\u{e2}ss")
        XCTAssertEqual(states["deckos.ableton.transport.play"],
                       ControlState(title: "Play/Stop", enabled: true, subtitle: "25.3.1", note: "124", active: nil))
        XCTAssertEqual(states["deckos.ableton.transport.record"]?.active, true)
        XCTAssertEqual(states["deckos.ableton.transport.sessionRecord"]?.active, true)
        XCTAssertNil(states["deckos.ableton.transport.metronome"]?.active)
        XCTAssertTrue(core.receiveAbleton(sent[2].flatMap { FLStudioMixerTests.ump($0) }, now: 101))
        states = core.controlStates(view: view)
        XCTAssertEqual(states["deckos.ableton.0.volume"]?.value, 64 / 127.0)
    }
}
