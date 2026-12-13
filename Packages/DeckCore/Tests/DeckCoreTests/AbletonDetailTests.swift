import XCTest
@testable import DeckCore

/// The detail window of the Ableton Live page (AbletonDetail.swift, protocol.md 7.5, security.md 5.13).
final class AbletonDetailTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    private func core() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        return HostCore(hostID: "h", registry: DeviceRegistry(),
                        config: try base.applying(.addTemplate(.abletonMixer), grid: grid),
                        grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    private static func sysEx(_ data: [UInt8]) -> [UInt32] {
        FLStudioMixerTests.ump([0xF0, 0x7D, 0x64, 0x41] + data + [0xF7])
    }

    private static func hex(_ bytes: String) -> [UInt8] {
        Array(bytes.utf8.map { String(format: "%02x", $0) }.joined().utf8)
    }

    /// Ten tracks, track 3 selected.
    private func selected(_ core: HostCore, _ track: UInt8 = 3) {
        _ = core.receiveAbleton(Self.sysEx([4] + [UInt8](repeating: 0, count: 44)), now: 1)
        _ = core.receiveAbleton(Self.sysEx([3, 0, 0, 0, 0, track] + Array("1.1.1".utf8)), now: 1)
    }

    func testLayout() throws {
        let c = try core()
        let ids = c.config.layout(grid: grid).pages[1].controls.map(\.controlID)
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in ["detail.volume", "detail.pan", "detail.send.11", "detail.device.15"] {
            XCTAssertTrue(ids.contains("deckos.ableton." + id), id)
        }
        XCTAssertFalse(ids.contains("deckos.ableton.detail.send.12"))
    }

    func testDetailOfTheSelectedTrack() throws {
        let core = try core()
        let view = DynamicView()
        func s(_ id: String) -> ControlState? { core.controlStates(view: view)["deckos.ableton.detail." + id] }
        selected(core)
        XCTAssertEqual(s("pan")?.hidden, true, "nothing from Live yet")
        XCTAssertEqual(s("volume")?.hidden, nil)

        XCTAssertTrue(core.receiveAbleton(Self.sysEx([12, 3, 64, 2, 3] + Array("C".utf8)), now: 1))
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([13, 3, 0, 127] + Array("0.0 dB".utf8)), now: 1))
        _ = core.receiveAbleton(Self.sysEx([13, 3, 1, 0] + Array("-inf dB".utf8)), now: 1)
        _ = core.receiveAbleton(Self.sysEx([14, 0] + Self.hex("\u{ff}\u{20}\u{20}Reverb")), now: 1)
        _ = core.receiveAbleton(Self.sysEx([15, 3, 0, 1] + Self.hex("EQ Eight")), now: 1)
        _ = core.receiveAbleton(Self.sysEx([15, 3, 2, 0] + Self.hex("Echo")), now: 1)

        XCTAssertEqual(s("pan")?.value, 0.5)
        XCTAssertEqual(s("pan")?.subtitle, "C")
        XCTAssertEqual(s("send.0")?.title, "Reverb")
        XCTAssertEqual(s("send.0")?.value, 1)
        XCTAssertEqual(s("send.0")?.subtitle, "0.0 dB")
        XCTAssertEqual(s("send.1")?.title, "B", "a return track without a name")
        XCTAssertEqual(s("send.1")?.value, 0)
        XCTAssertEqual(s("send.2")?.hidden, true, "two sends")
        XCTAssertEqual(s("device.0")?.title, "EQ Eight")
        XCTAssertEqual(s("device.0")?.active, true)
        XCTAssertEqual(s("device.1")?.hidden, true, "not reported yet")
        XCTAssertNil(s("device.2")?.active)
        XCTAssertEqual(s("device.3")?.hidden, true, "three devices")

        // A value for another track, or past the counts, changes nothing.
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([13, 4, 0, 5]), now: 1))
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([13, 3, 2, 5]), now: 1))
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([15, 3, 3, 1] + Self.hex("X")), now: 1))

        // Another track selected in Live: its details are not shown until Live sends them.
        selected(core, 4)
        XCTAssertEqual(s("pan")?.hidden, true)
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([12, 4, 1, 0, 0] + Array("50L".utf8)), now: 2))
        XCTAssertEqual(s("pan")?.value, 0)
        XCTAssertEqual(s("send.0")?.hidden, true)

        XCTAssertTrue(core.expireAbleton(now: 20))
        XCTAssertEqual(s("pan")?.hidden, true)
    }

    func testDetailOfAnotherTrackIsDropped() throws {
        let core = try core()
        selected(core)
        _ = core.receiveAbleton(Self.sysEx([12, 3, 64, 2, 1] + Array("C".utf8)), now: 1)
        _ = core.receiveAbleton(Self.sysEx([13, 3, 0, 100]), now: 1)
        _ = core.receiveAbleton(Self.sysEx([15, 3, 0, 1] + Self.hex("EQ Eight")), now: 1)
        // A header for a track that is not selected leaves the selected track's detail as it was.
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([12, 4, 64, 0, 0]), now: 1))
        let detail = try XCTUnwrap(core.abletonSelectedDetail)
        XCTAssertEqual(detail.track, 3)
        XCTAssertEqual(detail.sendCount, 2)
        XCTAssertEqual(detail.sendSteps[0], 100)
        XCTAssertEqual(detail.deviceNames[0], "EQ Eight")
    }

    func testMovesAndPresses() throws {
        let core = try core()
        selected(core)
        _ = core.receiveAbleton(Self.sysEx([12, 3, 64, 2, 2]), now: 1)
        _ = core.receiveAbleton(Self.sysEx([13, 3, 1, 0]), now: 1)
        _ = core.receiveAbleton(Self.sysEx([15, 3, 1, 1] + Self.hex("Compressor")), now: 1)

        XCTAssertEqual(core.setAbleton(.pan, 3, 1, now: 2), [.midi([0xB5, 119, 3]), .midi([0xB5, 85, 127])])
        XCTAssertEqual(core.setAbleton(.pan, 3, 1, now: 2), [], "the same step")
        XCTAssertEqual(core.setAbleton(.send(1), 3, 0.5, now: 2), [.midi([0xB5, 119, 3]), .midi([0xB5, 87, 64])])
        XCTAssertEqual(core.setAbleton(.send(0), 3, 0.5, now: 2), [], "not reported yet")
        XCTAssertEqual(core.setAbleton(.pan, 4, 0, now: 2), [], "not the track the details are for")
        XCTAssertEqual(core.toggleAbleton(.device(1), 3, now: 2), [.midi([0xB5, 119, 3]), .midi([0xB5, 101, 0])])
        XCTAssertEqual(core.toggleAbleton(.device(1), 3, now: 2), [.midi([0xB5, 119, 3]), .midi([0xB5, 101, 127])])

        // A report already on its way does not move the knob back; a later one does.
        _ = core.receiveAbleton(Self.sysEx([12, 3, 64, 2, 2]), now: 2.1)
        XCTAssertEqual(core.ableton.detail?.pan, 127)
        _ = core.receiveAbleton(Self.sysEx([12, 3, 70, 2, 2]), now: 3)
        XCTAssertEqual(core.ableton.detail?.pan, 70)

        // The page's behaviors carry the track the window showed.
        XCTAssertEqual(core.abletonDetailControl(.device(1)).behavior, .abletonParameter(.device(1), 3))
        XCTAssertEqual(core.abletonDetailControl(.volume).behavior, .abletonVolume(3))
        XCTAssertEqual(AbletonParameter.pan.step(0.5), 64)
        XCTAssertEqual(AbletonParameter.pan.step(.nan), 64)
        XCTAssertEqual(AbletonParameter.pan.step(0), 1)
    }

    func testUntrustedDetailMessages() throws {
        let core = try core()
        selected(core)
        let before = core.ableton
        let bad: [[UInt8]] = [
            [12, 65, 64, 0, 0],                          // no such track
            [12, 3, 64, 13, 0],                          // too many sends
            [12, 3, 64, 0, 17],                          // too many devices
            [12, 3, 64, 0, 0] + Array(repeating: 65, count: 17),  // text too long
            [13, 3, 12, 5],                              // no such send
            [14, 12] + Self.hex("\u{0}\u{0}\u{0}x"),    // no such return track
            [14, 0] + Array("zz".utf8),                 // not hex
            [15, 3, 16, 1] + Self.hex("x"),             // no such device
            [12, 3],                                     // too short
        ]
        for data in bad { XCTAssertFalse(core.receiveAbleton(Self.sysEx(data), now: 1), "\(data)") }
        XCTAssertEqual(core.ableton.detail, before.detail)
        XCTAssertTrue(core.ableton.returnNames.isEmpty)
    }

    /// Runs the script's detail part against a fake `Live`.
    func testScriptMovesAndReports() throws {
        guard let python = ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
            .first(where: FileManager.default.isExecutableFile) else { throw XCTSkip("no python3") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("_Framework"),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let host = try core()
        selected(host, 1)
        _ = host.receiveAbleton(Self.sysEx([12, 1, 64, 2, 2]), now: 1)
        _ = host.receiveAbleton(Self.sysEx([13, 1, 1, 0]), now: 1)
        _ = host.receiveAbleton(Self.sysEx([15, 1, 1, 1] + Self.hex("Echo")), now: 1)
        func bytes(_ m: [OutputMessage]) -> [[Int]] {
            m.compactMap { if case .midi(let b) = $0 { return b.map(Int.init) } else { return nil } }
        }
        let messages = bytes(host.setAbleton(.pan, 1, 0, now: 2)) + bytes(host.setAbleton(.send(1), 1, 1, now: 2))
            + bytes(host.toggleAbleton(.device(1), 1, now: 2))
            + [[0xB5, 119, 9], [0xB5, 85, 1], [0xB5, 87, 127], [0xB5, 101, 127]]  // no track 9: nothing
            + [[0xB5, 119, 1], [0xB5, 98, 127], [0xB5, 116, 0]]  // no send 13, no device 17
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
        class Parameter:
            def __init__(self, name, value, lo=0.0, hi=1.0): self.name, self.value, self.min, self.max = name, value, lo, hi
            def str_for_value(self, v): return "%.2f" % v
        class Mixer:
            def __init__(self):
                self.volume = Parameter("Volume", 0.85)
                self.panning = Parameter("Pan", 0.0, -1.0, 1.0)
                self.sends = [Parameter("A", 0.5), Parameter("B", 0.0)]
        class Device:
            def __init__(self, name, on): self.name, self.parameters = name, [Parameter("Device On", on)]
        class Track:
            color, can_be_armed, has_audio_output = 0, True, True
            mute = solo = arm = False
            output_meter_left = output_meter_right = 0.0
            def __init__(self, name):
                self.name, self.mixer_device, self.clip_slots = name, Mixer(), []
                self.devices = [Device("EQ Eight", 1.0), Device("Echo", 1.0)]
        class Return:
            def __init__(self, name): self.name, self.color = name, 0xFF0000
        class View: pass
        class Time: bars, beats, sub_division = 1, 1, 1
        class Song:
            is_playing = record_mode = session_record = loop = metronome = False
            tempo = 120.0
            def __init__(self):
                self.master_track = Track("Main")
                self.visible_tracks = [Track("Lead"), Track("Bass")]
                self.return_tracks = [Return("Reverb"), Return("Delay")]
                self.scenes = []
                self.view = View(); self.view.selected_track = self.visible_tracks[0]
            def get_current_beats_song_time(self): return Time()
        class Instance:
            def __init__(self): self.song = Song()
            def handle(self): return 1
        c = Instance()
        s = deckOS.create_instance(c)
        s.build_midi_map(0)
        assert (5, 119) in Live.MidiMap.forwarded and (5, 85) in Live.MidiMap.forwarded
        assert (5, 115) in Live.MidiMap.forwarded and (5, 116) not in Live.MidiMap.forwarded
        assert (5, 98) not in Live.MidiMap.forwarded and (5, 118) not in Live.MidiMap.forwarded
        for m in \(messages): s.receive_midi(tuple(m))
        lead = c.song.visible_tracks[0]
        print(json.dumps([lead.mixer_device.panning.value, [p.value for p in lead.mixer_device.sends],
                          [d.parameters[0].value for d in lead.devices], c.song.master_track.mixer_device.panning.value]))
        s.update_display()
        print(json.dumps([m for m in s.out if m[4] in (12, 13, 14, 15)]))
        # deckOS restarts: with only three tracks, all 16 devices and 12 sends still come again within a round.
        for i in range(14): lead.devices.append(Device("Extra %d" % i, 1.0))
        for i in range(10): lead.mixer_device.sends.append(Parameter("S", 0.0))
        s.update_display(); s.out.clear()
        again = []
        for _ in range(16): s.out.clear(); s.update_display(); again += s.out
        print(json.dumps([sorted(set(m[6] for m in again if m[4] == 15)), sorted(set(m[6] for m in again if m[4] == 13))]))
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
        XCTAssertEqual(lines.last, "[[\(Array(0..<16).map(String.init).joined(separator: ", "))], "
                       + "[\(Array(0..<12).map(String.init).joined(separator: ", "))]]")
        XCTAssertEqual(lines.first, "[-1.0, [0.5, 1.0], [1.0, 0.0], 0.0]",
                       "pan left, send B full, Echo off; nothing for a missing track, send or device")
        let sent = try JSONDecoder().decode([[UInt8]].self, from: Data(lines[1].utf8))
        let fresh = try core()
        selected(fresh, 1)
        _ = fresh.receiveAbleton(sent.flatMap { FLStudioMixerTests.ump($0) }, now: 3)
        let states = fresh.controlStates(view: DynamicView())
        XCTAssertEqual(states["deckos.ableton.detail.pan"]?.value, 0)
        XCTAssertEqual(states["deckos.ableton.detail.send.0"]?.title, "Reverb")
        XCTAssertEqual(states["deckos.ableton.detail.send.1"]?.value, 1)
        XCTAssertEqual(states["deckos.ableton.detail.device.1"]?.title, "Echo")
        XCTAssertNil(states["deckos.ableton.detail.device.1"]?.active)
        XCTAssertEqual(states["deckos.ableton.detail.device.0"]?.active, true)
    }
}
