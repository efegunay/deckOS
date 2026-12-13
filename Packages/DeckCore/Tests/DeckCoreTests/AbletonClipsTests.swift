import XCTest
@testable import DeckCore

/// Clips and scenes of the Ableton Live page (AbletonClips.swift, protocol.md 7.5, security.md 5.13).
final class AbletonClipsTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    private func core() throws -> HostCore {
        let base = HostConfig(pages: [PageConfig(pageID: "home", title: "Home", controls: [])])
        return HostCore(hostID: "h", registry: DeviceRegistry(), config: try base.applying(.addTemplate(.abletonMixer), grid: grid),
                        grid: grid, app: AppInfo(name: "t", version: "1", build: "1"), supportedActions: [.midiCC])
    }

    private static func sysEx(_ data: [UInt8]) -> [UInt32] {
        FLStudioMixerTests.ump([0xF0, 0x7D, 0x64, 0x41] + data + [0xF7])
    }

    private static func hex(_ color: String, _ name: String) -> [UInt8] {
        Array((color + name.utf8.map { String(format: "%02x", $0) }.joined()).utf8)
    }

    func testLayout() throws {
        let c = try core()
        let ids = c.config.layout(grid: grid).pages[1].controls.map(\.controlID)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(ids.contains("deckos.ableton.clip.7.4"))
        XCTAssertTrue(ids.contains("deckos.ableton.scene.4"))
        XCTAssertTrue(ids.contains("deckos.ableton.7.stop"))
        XCTAssertTrue(ids.contains("deckos.ableton.stopAll"))
        XCTAssertTrue(ids.contains("deckos.ableton.scenes.up"))
        XCTAssertFalse(ids.contains("deckos.ableton.clip.8.0"))
        XCTAssertFalse(ids.contains("deckos.ableton.clip.0.5"))
    }

    func testClipsAndScenes() throws {
        let core = try core()
        var view = DynamicView()
        func s(_ id: String) -> ControlState? { core.controlStates(view: view)["deckos.ableton." + id] }
        // Ten tracks and twelve scenes.
        _ = core.receiveAbleton(Self.sysEx([4] + [UInt8](repeating: 0, count: 44)), now: 1)
        _ = core.receiveAbleton(Self.sysEx([7, 12, 0, 0]), now: 1)
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([5, 1, 0, 0b0011] + Self.hex("ff7a45", "Beat A")), now: 1))
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([5, 2, 1, 0b0101] + Self.hex("30d158", "Bass 2")), now: 1))
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([5, 3, 2, 0b1001] + Self.hex("000000", "Rec")), now: 1))
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([6, 0, 1] + Self.hex("123456", "Intro")), now: 1))

        XCTAssertEqual(s("clip.0.0"), ControlState(title: "Beat A", enabled: true, active: true, color: 0xFF7A45))
        XCTAssertEqual(s("clip.1.1")?.subtitle, "queued")
        XCTAssertNil(s("clip.1.1")?.active)
        XCTAssertEqual(s("clip.2.2")?.subtitle, "recording")
        XCTAssertEqual(s("clip.2.2")?.active, true)
        XCTAssertEqual(s("clip.4.0"), ControlState(enabled: true), "an empty slot")
        XCTAssertEqual(s("scene.0"), ControlState(title: "Intro", enabled: true, subtitle: "queued", color: 0x123456))
        XCTAssertEqual(s("scene.1")?.title, "2", "a scene without a name")
        XCTAssertEqual(s("0.stop")?.active, true, "a clip plays on track 1")
        XCTAssertNil(s("1.stop")?.active)
        XCTAssertEqual(s("scenes.up")?.enabled, false)
        XCTAssertEqual(s("scenes.down")?.enabled, true)
        XCTAssertEqual(s("scenes.down")?.title, "1-5")

        // An armed track: its empty slots record.
        _ = core.receiveAbleton(Self.sysEx([2, 5, 100, 0b1100]), now: 2)
        XCTAssertEqual(s("clip.4.0")?.subtitle, "armed")
        // A clip deleted in Live.
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([5, 1, 0, 0]), now: 2))
        XCTAssertNil(s("clip.0.0")?.title)

        // The second group has two tracks; scenes 11-12 of twelve on the third page.
        view.abletonGroup = 1
        view.abletonScene = 10
        XCTAssertEqual(s("clip.1.1")?.hidden, nil)
        XCTAssertEqual(s("clip.2.0")?.hidden, true, "no track 11")
        XCTAssertEqual(s("clip.0.2")?.hidden, true, "no scene 13")
        XCTAssertEqual(s("scene.2")?.hidden, true)
        XCTAssertEqual(s("scenes.down")?.title, "11-12")
        XCTAssertEqual(s("scenes.down")?.enabled, false)
        view.abletonScene = 60
        XCTAssertEqual(core.abletonSceneOffset(view), 10, "kept inside Live's scenes")

        XCTAssertTrue(core.expireAbleton(now: 10))
        XCTAssertEqual(core.abletonSession, AbletonSession())
    }

    /// Live restarts its script (another set) without a silence, or still reports an older window.
    func testOtherWindowFromLive() throws {
        let core = try core()
        var view = DynamicView()
        func s(_ id: String) -> ControlState? { core.controlStates(view: view)["deckos.ableton." + id] }
        _ = core.receiveAbleton(Self.sysEx([4] + [UInt8](repeating: 0, count: 44)), now: 1)
        view.abletonScene = 5
        _ = core.showAbletonWindow(view)
        _ = core.takeAbletonWindowRequest()
        _ = core.receiveAbleton(Self.sysEx([7, 12, 0, 5]), now: 1)
        XCTAssertFalse(core.takeAbletonWindowRequest(), "Live reports this window")
        _ = core.receiveAbleton(Self.sysEx([5, 1, 5, 1] + Self.hex("ff7a45", "Beat A")), now: 1)
        XCTAssertEqual(s("clip.0.0")?.title, "Beat A")

        // A new set: Live is back at its first window and sends that one's clips.
        _ = core.receiveAbleton(Self.sysEx([7, 12, 0, 0]), now: 2)
        XCTAssertTrue(core.takeAbletonWindowRequest(), "asks for this window again")
        XCTAssertNil(s("clip.0.0")?.title, "the old clips are gone")
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([5, 1, 0, 1] + Self.hex("30d158", "Other")), now: 2),
                       "a clip of the other window is dropped")
        XCTAssertNil(core.abletonSession.clips[AbletonSession.Slot(track: 1, scene: 0)])

        // Another window shown here: Live's clips for the old one are dropped until it reports the new one.
        _ = core.receiveAbleton(Self.sysEx([7, 12, 0, 5]), now: 3)
        view.abletonScene = 10
        XCTAssertFalse(core.showAbletonWindow(view).isEmpty)
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([5, 1, 6, 1] + Self.hex("30d158", "Old")), now: 3))
        _ = core.receiveAbleton(Self.sysEx([7, 12, 0, 10]), now: 3)
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([5, 1, 10, 1] + Self.hex("30d158", "New")), now: 3))
        XCTAssertEqual(s("clip.0.0")?.title, "New")
        // Only the eight tracks by five scenes asked for: nothing outside the window is kept.
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([5, 9, 10, 1] + Self.hex("30d158", "Track 9")), now: 3))
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([5, 1, 15, 1] + Self.hex("30d158", "Scene 16")), now: 3))
        XCTAssertFalse(core.receiveAbleton(Self.sysEx([6, 20, 0] + Self.hex("123456", "Far")), now: 3))
        XCTAssertEqual(core.abletonSession.clips.count, 1)
        XCTAssertTrue(core.abletonSession.sceneNames.isEmpty)
        // Another remote shows another window: here the slots are unknown, not empty, and a press only asks
        // for this window again.
        var other = view
        other.abletonScene = 0
        XCTAssertEqual(core.controlStates(view: other)["deckos.ableton.clip.0.0"]?.subtitle, "unknown")
        XCTAssertNil(core.controlStates(view: other)["deckos.ableton.clip.0.0"]?.title)
        XCTAssertEqual(core.controlStates(view: other)["deckos.ableton.scene.0"]?.subtitle, "unknown")
        XCTAssertEqual(core.dynamicControl(.abletonClip(0, 0), view: other).behavior, .abletonRefresh)
        XCTAssertNil(s("clip.0.0")?.subtitle, "the window Live reports")
        // A smaller set (seven scenes): scenes 11-15 are gone, so the last page (6-7) is asked for.
        _ = core.takeAbletonWindowRequest()
        _ = core.receiveAbleton(Self.sysEx([7, 7, 0, 10]), now: 3)
        XCTAssertEqual(core.abletonWindow, AbletonWindow(group: 0, scene: 5))
        XCTAssertTrue(core.takeAbletonWindowRequest())
        XCTAssertTrue(core.abletonSession.clips.isEmpty)
        _ = core.receiveAbleton(Self.sysEx([7, 7, 0, 5]), now: 3)
        XCTAssertFalse(core.takeAbletonWindowRequest(), "Live reports it now")
        XCTAssertTrue(core.receiveAbleton(Self.sysEx([5, 1, 6, 1] + Self.hex("30d158", "Six")), now: 3))
        // Fewer tracks (four): the second group is gone, so the first is asked for.
        _ = core.receiveAbleton(Self.sysEx([4] + [UInt8](repeating: 0, count: 44)), now: 3)
        view.abletonGroup = 1
        _ = core.showAbletonWindow(view)
        XCTAssertEqual(core.abletonWindow.group, 1)
        _ = core.takeAbletonWindowRequest()
        _ = core.receiveAbleton(Self.sysEx([4] + [UInt8](repeating: 0, count: 20)), now: 3)
        XCTAssertEqual(core.abletonWindow.group, 0)
        XCTAssertTrue(core.takeAbletonWindowRequest())
        view.abletonGroup = 0
        // No scenes at all.
        _ = core.receiveAbleton(Self.sysEx([7, 0, 0, 5]), now: 4)
        XCTAssertEqual(s("scenes.up")?.title, "-")
        XCTAssertEqual(core.abletonWindow.scene, 0)
    }

    func testMessages() throws {
        let core = try core()
        XCTAssertEqual(core.fireAbletonClip(track: 9, scene: 3), [.midi([0xB4, 112, 9]), .midi([0xB4, 113, 3])])
        XCTAssertEqual(core.abletonSessionMessage(AbletonClips.sceneCC, 4), [.midi([0xB4, 114, 4])])
        var view = DynamicView()
        view.abletonGroup = 1
        view.abletonScene = 5
        XCTAssertEqual(core.showAbletonWindow(view), [.midi([0xB4, 117, 1]), .midi([0xB4, 118, 5])])
        XCTAssertEqual(core.showAbletonWindow(view), [], "already that window")
        XCTAssertFalse(core.takeAbletonWindowRequest())
        _ = core.receiveAbleton(Self.sysEx([7, 12, 1, 5]), now: 1)
        XCTAssertTrue(core.takeAbletonWindowRequest(), "Live started answering")
        XCTAssertFalse(core.takeAbletonWindowRequest())
        XCTAssertEqual(core.abletonWindowMessages(), [.midi([0xB4, 117, 1]), .midi([0xB4, 118, 5])])
    }

    func testUntrustedSessionMessages() throws {
        let core = try core()
        let bad: [[UInt8]] = [
            [5, 0, 0, 1] + Self.hex("ff0000", "x"),    // Master has no clips
            [5, 65, 0, 1] + Self.hex("ff0000", "x"),   // no such track
            [5, 1, 64, 1] + Self.hex("ff0000", "x"),   // no such scene
            [5, 1, 0, 1] + Array("zz".utf8),           // not hex
            [5, 1],                                    // too short
            [6, 64, 0] + Self.hex("ff0000", "x"),
            [7, 1, 2],                                 // no window
            [7, 1, 8, 0],                              // no such group
            [7, 1, 0, 64],                             // no such scene
        ]
        for data in bad { XCTAssertFalse(core.receiveAbleton(Self.sysEx(data), now: 1), "\(data)") }
        XCTAssertEqual(core.abletonSession, AbletonSession())
    }

    /// Runs the script's clip part against a fake `Live`.
    func testScriptFiresAndReports() throws {
        guard let python = ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
            .first(where: FileManager.default.isExecutableFile) else { throw XCTSkip("no python3") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("_Framework"),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let host = try core()
        var view = DynamicView()
        view.abletonScene = 5
        func bytes(_ m: [OutputMessage]) -> [[Int]] {
            m.compactMap { if case .midi(let b) = $0 { return b.map(Int.init) } else { return nil } }
        }
        let messages = bytes(host.fireAbletonClip(track: 2, scene: 1)) + bytes(host.fireAbletonClip(track: 9, scene: 0))
            + bytes(host.fireAbletonClip(track: 1, scene: 50))
            + bytes(host.abletonSessionMessage(AbletonClips.sceneCC, 6))
            + bytes(host.abletonSessionMessage(AbletonClips.stopTrackCC, 1))
            + bytes(host.abletonSessionMessage(AbletonClips.stopAllCC, 127))
            + bytes(host.showAbletonWindow(view))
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
            value = 0.85
            def str_for_value(self, v): return "0.0 dB"
        class Mixer: volume = Parameter()
        class Clip:
            def __init__(self, name): self.name, self.color = name, 0xFF0000
            is_playing, is_triggered, is_recording = True, False, False
        class Slot:
            def __init__(self, t, s, clip): self.t, self.s, self.clip, self.has_clip = t, s, clip, clip is not None
            def fire(self): calls.append("fire %d %d" % (self.t, self.s))
        class Scene:
            def __init__(self, s): self.s, self.name, self.color, self.is_triggered = s, "S%d" % s, 0x00FF00, s == 6
            def fire(self): calls.append("scene %d" % self.s)
        class Track:
            name, color, can_be_armed, has_audio_output = "T", 0, True, True
            mute = solo = arm = False
            output_meter_left = output_meter_right = 0.0
            mixer_device = Mixer()
            def __init__(self, t):
                self.t = t
                self.clip_slots = [Slot(t, s, Clip("C%d.%d" % (t, s)) if s == 6 else None) for s in range(8)]
            def stop_all_clips(self): calls.append("stop %d" % self.t)
        class View: pass
        class Time: bars, beats, sub_division = 1, 1, 1
        class Song:
            is_playing = record_mode = session_record = loop = metronome = False
            tempo = 120.0
            def __init__(self):
                self.master_track = Track(0)
                self.visible_tracks = [Track(1), Track(2)]
                self.scenes = [Scene(s) for s in range(8)]
                self.view = View(); self.view.selected_track = self.master_track
            def stop_all_clips(self): calls.append("stop all")
            def get_current_beats_song_time(self): return Time()
        class Instance:
            def __init__(self): self.song = Song()
            def handle(self): return 1
        c = Instance()
        s = deckOS.create_instance(c)
        s.build_midi_map(0)
        assert (4, 118) in Live.MidiMap.forwarded and (4, 119) not in Live.MidiMap.forwarded
        for m in \(messages): s.receive_midi(tuple(m))
        print(json.dumps(calls))
        s.update_display()
        print(json.dumps([m for m in s.out if m[4] in (5, 6, 7)]))
        again = []
        for _ in range(3): s.out.clear(); s.update_display(); again += [m for m in s.out if m[4] in (5, 6)]
        print(json.dumps(again))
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
        XCTAssertEqual(lines.first, #"["fire 2 1", "scene 6", "stop 1", "stop all"]"#,
                       "no track 9 and no scene 50: nothing")
        // Scenes 6-8 (the window asked for) of tracks 1 and 2, the scene count and the three scenes.
        XCTAssertEqual(lines.count, 3)
        let sent = try JSONDecoder().decode([[UInt8]].self, from: Data(lines[1].utf8))
        // Unchanged, every shown clip and scene is still sent again within a round (a lost message heals).
        let again = try JSONDecoder().decode([[UInt8]].self, from: Data(lines[2].utf8))
        func clips(_ m: [[UInt8]]) -> Set<[UInt8]> { Set(m.filter { $0[4] == 5 }.map { [$0[5], $0[6]] }) }
        XCTAssertEqual(clips(again), clips(sent))
        XCTAssertFalse(again.filter { $0[4] == 6 }.isEmpty)
        XCTAssertEqual(sent.filter { $0[4] == 5 }.count, 6)
        XCTAssertEqual(sent.filter { $0[4] == 6 }.map { $0[5] }, [5, 6, 7])
        XCTAssertTrue(sent.contains([0xF0, 0x7D, 0x64, 0x41, 7, 8, 0, 5, 0xF7]))
        _ = host.receiveAbleton(Self.sysEx([4] + [UInt8](repeating: 0, count: 12)), now: 1)
        XCTAssertTrue(host.receiveAbleton(sent.flatMap { FLStudioMixerTests.ump($0) }, now: 1))
        let states = host.controlStates(view: view)
        XCTAssertEqual(states["deckos.ableton.clip.1.1"]?.title, "C2.6")
        XCTAssertEqual(states["deckos.ableton.clip.1.1"]?.active, true)
        XCTAssertEqual(states["deckos.ableton.clip.1.0"], ControlState(enabled: true))
        XCTAssertEqual(states["deckos.ableton.scene.1"]?.subtitle, "queued")
        XCTAssertEqual(states["deckos.ableton.scene.2"]?.title, "S7")
    }
}
