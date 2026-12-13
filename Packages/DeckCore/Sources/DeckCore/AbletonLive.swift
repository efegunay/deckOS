import Foundation

// Ableton Live Mixer (config.md "Ableton Live Mixer", security.md 5.13): the dynamic page "ableton" with
// Master and up to 64 tracks, eight at a time (protocol.md 7.5), and the deckOS MIDI Remote Script that
// moves Live's mixer with it and sends its state back. Both use the numbers here, so they always match.
// Channels 5-8 are Live's, 12-16 FL Studio's (12 is its detail window): each script ignores the other's
// messages.

/// The transport bar's keys. Each press is one message: controller `firstCC + rawValue`, value 127.
public enum AbletonTransport: Int, CaseIterable, Sendable {
    case play, stop, record, sessionRecord, loop, metronome, tapTempo, tempoDown, tempoUp

    static let channel = 5
    static let firstCC = 102
    /// Value: the track to select, 0 for Master.
    static let selectCC = 111

    /// What VoiceOver and the "More" menu say.
    public var title: String {
        switch self {
        case .play: return "Play/Stop"
        case .stop: return "Stop"
        case .record: return "Arrangement Record"
        case .sessionRecord: return "Session Record"
        case .loop: return "Loop"
        case .metronome: return "Metronome"
        case .tapTempo: return "Tap Tempo"
        case .tempoDown: return "Tempo Down"
        case .tempoUp: return "Tempo Up"
        }
    }

    /// Keys whose state Live reports, as bits of the transport message, lowest first.
    static let stateOrder: [AbletonTransport] = [.play, .record, .sessionRecord, .loop, .metronome]
}

public enum AbletonLive {
    public static let bundleID = "com.ableton.live"
    public static let appName = "Ableton Live"
    public static let pageTitle = "Ableton Live"
    /// Tracks 1-64 as Live's mixer shows them (folded groups hide theirs); track 0 is Master.
    public static let tracks = 64
    /// Track strips shown together, next to Master.
    public static let perGroup = 8
    public static let groups = tracks / perGroup
    /// Track t is controller `firstCC + t` on each of these channels (1-based).
    static let volumeChannel = 8
    static let firstCC = 20
    /// Live's 0 dB on its 0...1 volume; 1 is +6 dB.
    public static let unity = 0.85
    /// The step of 127 that means exactly `unity`.
    static let unityStep = 108

    static func channel(_ flag: FLStudioSwitch) -> Int {
        switch flag {
        case .mute: return 7
        case .solo: return 6
        case .arm: return 5
        }
    }

    static func step(_ value: Double) -> Int {
        value.isFinite ? Int((min(max(value, 0), 1) * 127).rounded()) : 0
    }

    static func value(step: Int) -> Double { step == unityStep ? unity : Double(step) / 127 }

    // MARK: Remote Script

    /// `~/Music/Ableton/User Library/Remote Scripts/deckOS/__init__.py`: Live lists a script by its folder.
    public static let scriptFolder = "deckOS"
    public static let scriptName = "__init__.py"

    /// A `_Framework` control surface (Live 11 and 12, Python 3). `build_midi_map` takes only its own
    /// controllers, so Live's MIDI mapping keeps every other one. `update_display` (about ten times a second)
    /// sends back what changed in Live (`AbletonFeedback`) through the "deckOS" output.
    public static let script = """
    # Written by deckOS (Settings > Integrations > Ableton Live). Installing again replaces this file.
    # In Live: Settings > Link, Tempo & MIDI > Control Surface "deckOS", Input and Output "deckOS".

    import math

    import Live
    from _Framework.ControlSurface import ControlSurface

    VOLUME_CHANNEL = \(volumeChannel - 1)  # 0-based
    MUTE_CHANNEL = \(channel(.mute) - 1)
    SOLO_CHANNEL = \(channel(.solo) - 1)
    ARM_CHANNEL = \(channel(.arm) - 1)
    TRANSPORT_CHANNEL = \(AbletonTransport.channel - 1)
    TRANSPORT_CC = \(AbletonTransport.firstCC)
    SELECT_CC = \(AbletonTransport.selectCC)
    CLIP_TRACK_CC = \(AbletonClips.trackCC)  # then FIRE_CC with the scene
    FIRE_CC = \(AbletonClips.fireCC)
    SCENE_CC = \(AbletonClips.sceneCC)
    STOP_TRACK_CC = \(AbletonClips.stopTrackCC)
    STOP_ALL_CC = \(AbletonClips.stopAllCC)
    WINDOW_GROUP_CC = \(AbletonClips.windowGroupCC)
    WINDOW_SCENE_CC = \(AbletonClips.windowSceneCC)
    LAST_CC = \(AbletonClips.lastCC)
    PER_GROUP = \(perGroup)
    SCENES_SHOWN = \(AbletonClips.perPage)
    SCENES = \(AbletonClips.scenes)
    FIRST_CC = \(firstCC)  # track 0 is Master
    TRACKS = \(tracks)
    UNITY_STEP = \(unityStep)
    HEADER = (0xF0, 0x7D, 0x64, 0x41)
    NAME_BYTES = \(AbletonFeedback.maxNameBytes)
    TEXT_BYTES = \(AbletonFeedback.maxText)
    TURNS = 4  # names and colours of a track are read every fourth update
    DETAIL_CHANNEL = \(AbletonParameter.channel - 1)
    DETAIL_TRACK_CC = \(AbletonParameter.trackCC)  # then one of these with the value
    PAN_CC = \(AbletonParameter.panCC)
    SEND_CC = \(AbletonParameter.sendCC)
    DEVICE_CC = \(AbletonParameter.deviceCC)
    SENDS = \(AbletonParameter.sends)
    DEVICES = \(AbletonParameter.devices)


    def play(song):
        if song.is_playing:
            song.stop_playing()
        else:
            song.start_playing()


    def toggle(name):
        def run(song):
            setattr(song, name, not getattr(song, name))
        return run


    def tempo(delta):
        def run(song):
            song.tempo = float(max(20, min(999, round(song.tempo) + delta)))
        return run


    TRANSPORT = (
        play,
        lambda song: song.stop_playing(),
        toggle("record_mode"),
        toggle("session_record"),
        toggle("loop"),
        toggle("metronome"),
        lambda song: song.tap_tempo(),
        tempo(-1),
        tempo(1),
    )


    def create_instance(c_instance):
        return DeckOS(c_instance)


    def volume(step):
        # Live's 0 dB is 0.85, between steps 107 and 108 of 127: land on it exactly.
        return 0.85 if step == UNITY_STEP else step / 127.0


    def text(value, size):
        return value.encode("ascii", "ignore")[:size]


    def level(track):
        # Tenths of a dB above -60, at most +6 dB, in two 7-bit parts, left then right.
        parts = []
        audio = track.has_audio_output
        for peak in (track.output_meter_left, track.output_meter_right):
            tenths = 0
            if audio and peak > 0.001:
                tenths = max(0, min(660, int(round((20 * math.log10(peak) + 60) * 10))))
            parts += [tenths >> 7, tenths & 0x7F]
        return parts


    class DeckOS(ControlSurface):
        def __init__(self, c_instance):
            ControlSurface.__init__(self, c_instance)
            self._sent = {}
            self._resend = 0
            self._turn = 0
            self._clip_track = 0
            self._group = 0  # the window of clips deckOS shows: a group of eight tracks
            self._scene = 0  # and its first scene
            self._detail_track = 0
            self._sent_track = None  # the track whose details were sent
            self._detail_resend = 0

        def disconnect(self):
            self._sent = {}
            ControlSurface.disconnect(self)

        def _tracks(self):
            song = self.song()
            return [song.master_track] + list(song.visible_tracks)[:TRACKS]

        def build_midi_map(self, midi_map_handle):
            ControlSurface.build_midi_map(self, midi_map_handle)
            handle = self._c_instance.handle()
            for channel in (VOLUME_CHANNEL, MUTE_CHANNEL, SOLO_CHANNEL, ARM_CHANNEL):
                for control in range(FIRST_CC, FIRST_CC + TRACKS + 1):
                    Live.MidiMap.forward_midi_cc(handle, midi_map_handle, channel, control)
            for control in range(TRANSPORT_CC, LAST_CC + 1):
                Live.MidiMap.forward_midi_cc(handle, midi_map_handle, TRANSPORT_CHANNEL, control)
            for control in ([DETAIL_TRACK_CC, PAN_CC] + list(range(SEND_CC, SEND_CC + SENDS))
                            + list(range(DEVICE_CC, DEVICE_CC + DEVICES))):
                Live.MidiMap.forward_midi_cc(handle, midi_map_handle, DETAIL_CHANNEL, control)

        def receive_midi(self, midi_bytes):
            if len(midi_bytes) != 3 or midi_bytes[0] & 0xF0 != 0xB0:
                return
            try:
                self._receive(midi_bytes[0] & 0x0F, midi_bytes[1], midi_bytes[2])
            except Exception:
                pass  # the track went away meanwhile, or Live refused the value

        def _receive(self, channel, control, value):
            song = self.song()
            tracks = self._tracks()
            command = control - TRANSPORT_CC
            if channel == TRANSPORT_CHANNEL and 0 <= command < len(TRANSPORT):
                if value >= 64:
                    TRANSPORT[command](song)
                return
            if channel == TRANSPORT_CHANNEL and control == SELECT_CC:
                if value < len(tracks):
                    song.view.selected_track = tracks[value]
                return
            if channel == TRANSPORT_CHANNEL and control > SELECT_CC:
                self._session(song, tracks, control, value)
                return
            if channel == DETAIL_CHANNEL and control > FIRST_CC + TRACKS:
                self._detail(tracks, control, value)
                return
            track = control - FIRST_CC
            if not 0 <= track < len(tracks):
                return
            target = tracks[track]
            if channel == VOLUME_CHANNEL:
                target.mixer_device.volume.value = volume(value)
            elif track == 0:
                return  # Master has no mute, solo or arm
            elif channel == MUTE_CHANNEL:
                target.mute = value >= 64
            elif channel == SOLO_CHANNEL:
                target.solo = value >= 64
            elif channel == ARM_CHANNEL and target.can_be_armed:
                target.arm = value >= 64

        def _session(self, song, tracks, control, value):
            # Only clips and scenes already in Live: fire, stop, or what Live does in an empty slot.
            scenes = list(song.scenes)[:SCENES]
            if control == CLIP_TRACK_CC:
                self._clip_track = value
            elif control == FIRE_CC:
                if 0 < self._clip_track < len(tracks) and value < len(scenes):
                    tracks[self._clip_track].clip_slots[value].fire()
            elif control == SCENE_CC:
                if value < len(scenes):
                    scenes[value].fire()
            elif control == STOP_TRACK_CC:
                if 0 < value < len(tracks):
                    tracks[value].stop_all_clips()
            elif control == STOP_ALL_CC:
                song.stop_all_clips()
            elif control in (WINDOW_GROUP_CC, WINDOW_SCENE_CC):
                if control == WINDOW_GROUP_CC:
                    self._group = value
                else:
                    self._scene = value
                for key in [k for k in self._sent if isinstance(k, tuple) and k[0] in ("clip", "scene")]:
                    del self._sent[key]
                self._sent.pop("scenes", None)  # it carries the window

        def _detail(self, tracks, control, value):
            # Only pan, send levels and a device's own on/off switch.
            if control == DETAIL_TRACK_CC:
                self._detail_track = value
                return
            if not 0 <= self._detail_track < len(tracks):
                return
            mixer = tracks[self._detail_track].mixer_device
            if control == PAN_CC:
                mixer.panning.value = max(-1.0, min(1.0, (max(1, value) - 64) / 63.0))
            elif SEND_CC <= control < SEND_CC + SENDS:
                sends = list(mixer.sends)
                i = control - SEND_CC
                if i < len(sends):
                    p = sends[i]
                    p.value = p.min + (p.max - p.min) * value / 127.0
            elif DEVICE_CC <= control < DEVICE_CC + DEVICES:
                devices = list(tracks[self._detail_track].devices)
                i = control - DEVICE_CC
                if i < len(devices):
                    switch = devices[i].parameters[0]
                    if switch.name == "Device On":
                        switch.value = 1.0 if value >= 64 else 0.0

        def _send(self, key, data):
            if self._sent.get(key) != data:
                self._sent[key] = data
                self._send_midi(HEADER + tuple(data) + (0xF7,))

        def update_display(self):
            ControlSurface.update_display(self)
            try:
                self._update()
            except Exception:
                pass  # a track was removed during the update: the next one sends it right

        def _update(self):
            song = self.song()
            tracks = self._tracks()
            self._turn = (self._turn + 1) % TURNS
            # deckOS may have started after Live: one track is sent again each time.
            self._resend = self._resend + 1 if self._resend < len(tracks) - 1 else 0
            self._sent.pop(("state", self._resend), None)
            self._sent.pop(("name", self._resend), None)
            # The same for the shown clips of that track and one shown scene (a lost message heals).
            for s in range(self._scene, self._scene + SCENES_SHOWN):
                self._sent.pop(("clip", self._resend, s), None)
            self._sent.pop(("scene", self._scene + self._resend % SCENES_SHOWN), None)
            if self._resend == 0:
                self._sent.pop("transport", None)
                self._sent.pop("levels", None)
                self._sent.pop("scenes", None)
                self._sent.pop("detail", None)
            # One send, device and return track again each update, on a round of their own (a set may have
            # fewer tracks than a track has devices).
            self._detail_resend = (self._detail_resend + 1) % max(SENDS, DEVICES)
            self._sent.pop(("send", self._detail_resend % SENDS), None)
            self._sent.pop(("device", self._detail_resend), None)
            self._sent.pop(("return", self._detail_resend % SENDS), None)
            levels = [4]
            for i, track in enumerate(tracks):
                # One track Live cannot read (another kind, another version) leaves the others working.
                try:
                    self._send_state(i, track)
                    if i == self._resend or i % TURNS == self._turn:
                        name = track.name.encode("utf-8")[:NAME_BYTES].hex()
                        color = "%06x" % (track.color & 0xFFFFFF)
                        self._send(("name", i), [1, i] + list((color + name).encode("ascii")))
                    parts = level(track)
                except Exception:
                    parts = [0, 0, 0, 0]
                levels += parts
            self._send("transport", self._transport(song, tracks))
            self._send("levels", levels)
            self._send_session(song, tracks)
            self._send_detail(song, tracks)

        def _send_detail(self, song, tracks):
            selected = None
            for i, track in enumerate(tracks):
                if track == song.view.selected_track:
                    selected = i
                    break
            for r, track in enumerate(list(song.return_tracks)[:SENDS]):
                try:
                    data = "%06x" % (track.color & 0xFFFFFF) + track.name.encode("utf-8")[:NAME_BYTES].hex()
                    self._send(("return", r), [14, r] + list(data.encode("ascii")))
                except Exception:
                    pass
            if selected is None:
                return
            track = tracks[selected]
            if self._sent_track != selected:
                # Another track: everything about it is new.
                self._sent_track = selected
                for key in [k for k in self._sent if isinstance(k, tuple) and k[0] in ("send", "device")]:
                    del self._sent[key]
                self._sent.pop("detail", None)
            mixer = track.mixer_device
            sends = list(mixer.sends)[:SENDS]
            devices = list(track.devices)[:DEVICES]
            pan = mixer.panning
            step = max(1, min(127, int(round(pan.value * 63)) + 64))
            self._send("detail", [12, selected, step, len(sends), len(devices)]
                       + list(text(pan.str_for_value(pan.value), TEXT_BYTES)))
            for i, p in enumerate(sends):
                try:
                    span = (p.max - p.min) or 1.0
                    level = max(0, min(127, int(round((p.value - p.min) / span * 127))))
                    value = text(p.str_for_value(p.value), TEXT_BYTES)
                    self._send(("send", i), [13, selected, i, level] + list(value))
                except Exception:
                    pass
            for i, device in enumerate(devices):
                try:
                    on = 1 if device.parameters[0].value >= 0.5 else 0
                    name = device.name.encode("utf-8")[:NAME_BYTES].hex()
                    self._send(("device", i), [15, selected, i, on] + list(name.encode("ascii")))
                except Exception:
                    pass

        def _send_session(self, song, tracks):
            scenes = list(song.scenes)[:SCENES]
            # With the window Live reports: after a restart Live is back at the first one.
            self._send("scenes", [7, len(scenes), self._group, self._scene])
            shown = range(self._scene, min(len(scenes), self._scene + SCENES_SHOWN))
            for s in shown:
                try:
                    scene = scenes[s]
                    data = "%06x" % (scene.color & 0xFFFFFF) + scene.name.encode("utf-8")[:NAME_BYTES].hex()
                    self._send(("scene", s), [6, s, 1 if scene.is_triggered else 0] + list(data.encode("ascii")))
                except Exception:
                    pass
            first = self._group * PER_GROUP + 1
            for t in range(first, min(len(tracks), first + PER_GROUP)):
                for s in shown:
                    try:
                        slot = tracks[t].clip_slots[s]
                        if not slot.has_clip:
                            self._send(("clip", t, s), [5, t, s, 0])
                            continue
                        clip = slot.clip
                        flags = (1 | (2 if clip.is_playing else 0) | (4 if clip.is_triggered else 0)
                                 | (8 if clip.is_recording else 0))
                        data = "%06x" % (clip.color & 0xFFFFFF) + clip.name.encode("utf-8")[:NAME_BYTES].hex()
                        self._send(("clip", t, s), [5, t, s, flags] + list(data.encode("ascii")))
                    except Exception:
                        pass

        def _send_state(self, i, track):
            parameter = track.mixer_device.volume
            step = max(0, min(127, int(round(parameter.value * 127))))
            flags = 0
            if i > 0:
                flags = ((1 if track.mute else 0) | (2 if track.solo else 0)
                         | (4 if track.can_be_armed and track.arm else 0) | (8 if track.can_be_armed else 0))
            db = text(parameter.str_for_value(parameter.value), TEXT_BYTES)
            self._send(("state", i), [2, i, step, flags] + list(db))

        def _transport(self, song, tracks):
            states = (song.is_playing, song.record_mode, song.session_record, song.loop, song.metronome)
            flags = sum(1 << i for i, on in enumerate(states) if on)
            bpm = max(0, min(0x1FFFFF, int(round(song.tempo * 1000))))
            selected = 127
            for i, track in enumerate(tracks):
                if track == song.view.selected_track:
                    selected = i
                    break
            time = song.get_current_beats_song_time()
            position = text("%d.%d.%d" % (time.bars, time.beats, time.sub_division), TEXT_BYTES)
            return [3, flags, bpm >> 14, bpm >> 7 & 0x7F, bpm & 0x7F, selected] + list(position)

    """
}

extension HostConfig {
    /// The Ableton Live Mixer page: DeckHost also opens the way back.
    public var hasAbletonPage: Bool { pages.contains { $0.dynamic == .ableton } }
}

// MARK: - What Live's script sends back

/// What Ableton Live's deckOS script sends back (security.md 5.13 "From Ableton Live"), all as short SysEx
/// messages: `7D` (non-commercial), "dA", then 1, the track, its RGB colour and UTF-8 name as hex digits;
/// 2, the track, its volume step, flags (mute, solo, arm, can arm) and Live's dB text; 3, flags, tempo
/// (three 7-bit parts), the selected track and the position as text; 4 and the levels (two 7-bit parts
/// each, tenths of a dB above -60). Any app on the Mac can write to the MIDI destination, so this is
/// untrusted: it only changes what the page shows, never runs an action.
public struct AbletonFeedback: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case track(Int, name: String, color: UInt32)
        case state(track: Int, step: Int, flags: Set<FLStudioSwitch>, canArm: Bool, volume: String)
        case transport(AbletonTransportState)
        /// Left and right, 0-660, of Master and every track Live has (at most 64).
        case levels([Int])
        /// A clip slot of the window Live reports; nil when it is empty (AbletonClips.swift).
        case clip(AbletonSession.Slot, AbletonClip?)
        case scene(Int, name: String, color: UInt32, queued: Bool)
        case sceneCount(Int, window: AbletonWindow)
        /// The selected track's details (AbletonDetail.swift).
        case detail(track: Int, pan: Int, sends: Int, devices: Int, panText: String)
        case send(track: Int, Int, step: Int, text: String)
        case returnTrack(Int, name: String, color: UInt32)
        case device(track: Int, Int, on: Bool, name: String)
    }

    static let sysExHeader: [UInt8] = [0x7D, 0x64, 0x41]
    static let maxNameBytes = 48
    /// Live's dB text and the position.
    static let maxText = 16
    static let maxSysEx = 3 + 1 + 4 * (AbletonLive.tracks + 1)
    /// +6 dB, the top of the meters.
    static let maxLevel = 660

    /// A SysEx being received; nil between messages or after one that was too long.
    private var sysEx: [UInt8]?

    public init() {}

    /// MIDI 1.0 messages in Universal MIDI Packet words, as CoreMIDI delivers them; only SysEx counts.
    public mutating func receive(_ words: [UInt32]) -> [Event] {
        var events: [Event] = []
        var i = 0
        while i < words.count {
            switch words[i] >> 28 {
            case 0x3:
                guard i + 1 < words.count else { return events }
                if let e = sysEx7(words[i], words[i + 1]) { events.append(e) }
                i += 2
            // Sizes of the other packet types, skipped whole.
            case 0x0, 0x1, 0x2, 0x6, 0x7: i += 1
            case 0x4, 0x8, 0x9, 0xA: i += 2
            case 0xB, 0xC: i += 3
            default: i += 4
            }
        }
        return events
    }

    private mutating func sysEx7(_ a: UInt32, _ b: UInt32) -> Event? {
        let status = a >> 20 & 0xF, count = min(Int(a >> 16 & 0xF), 6)
        let all = [a >> 8, a, b >> 24, b >> 16, b >> 8, b].map { UInt8($0 & 0x7F) }
        // 0 whole message, 1 start, 2 continue, 3 end.
        if status <= 1 { sysEx = [] }
        guard status <= 3, var data = sysEx else { return nil }
        data += all.prefix(count)
        guard data.count <= Self.maxSysEx else {
            sysEx = nil
            return nil
        }
        sysEx = status == 0 || status == 3 ? nil : data
        return sysEx == nil ? Self.message(data) : nil
    }

    static func message(_ data: [UInt8]) -> Event? {
        guard data.count >= 5, Array(data.prefix(3)) == sysExHeader else { return nil }
        let body = Array(data.dropFirst(4))
        switch data[3] {
        case 1:
            guard Int(body[0]) <= AbletonLive.tracks, let bytes = hex(body.dropFirst()), bytes.count >= 3 else { return nil }
            return .track(Int(body[0]), name: name(bytes.dropFirst(3)),
                          color: bytes.prefix(3).reduce(0) { $0 << 8 | UInt32($1) })
        case 2:
            guard body.count >= 3, Int(body[0]) <= AbletonLive.tracks, body.count <= 3 + maxText else { return nil }
            let bits = body[2]
            var flags = Set<FLStudioSwitch>()
            if bits & 1 != 0 { flags.insert(.mute) }
            if bits & 2 != 0 { flags.insert(.solo) }
            if bits & 4 != 0 { flags.insert(.arm) }
            return .state(track: Int(body[0]), step: Int(body[1]), flags: flags, canArm: bits & 8 != 0,
                          volume: text(body.dropFirst(3)))
        case 3:
            guard body.count >= 5, body.count <= 5 + maxText else { return nil }
            let on = AbletonTransport.stateOrder.enumerated().filter { body[0] >> $0.offset & 1 == 1 }.map(\.element)
            return .transport(AbletonTransportState(
                on: Set(on), tempo: Int(body[1]) << 14 | Int(body[2]) << 7 | Int(body[3]),
                selected: Int(body[4]), position: text(body.dropFirst(5))))
        case 4:
            let parts = body.map(Int.init)
            guard parts.count % 4 == 0, !parts.isEmpty, parts.count <= 4 * (AbletonLive.tracks + 1) else { return nil }
            return .levels(stride(from: 0, to: parts.count, by: 2).map { min(maxLevel, parts[$0] << 7 | parts[$0 + 1]) })
        default:
            return sessionMessage(data[3], body)
        }
    }

    /// Printable ASCII only.
    static func text(_ bytes: ArraySlice<UInt8>) -> String {
        String(decoding: bytes.filter { (0x20...0x7E).contains($0) }, as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
    }

    static func hex(_ data: ArraySlice<UInt8>) -> [UInt8]? {
        let digits = data.map { Character(UnicodeScalar($0)).hexDigitValue }
        guard digits.count % 2 == 0, !digits.contains(nil) else { return nil }
        return stride(from: 0, to: digits.count, by: 2).map { UInt8(digits[$0]! << 4 | digits[$0 + 1]!) }
    }

    static func name(_ bytes: ArraySlice<UInt8>) -> String {
        // A name cut in the middle of a character ends with a replacement character: drop it.
        var text = String(decoding: bytes.prefix(maxNameBytes), as: UTF8.self)
        while text.last == "\u{FFFD}" { text.removeLast() }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter {
            ![.control, .format, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory)
        })).trimmingCharacters(in: .whitespaces)
    }
}

/// What Live's transport does now.
public struct AbletonTransportState: Equatable, Sendable {
    var on: Set<AbletonTransport> = []
    /// Thousandths of a BPM.
    var tempo = 0
    /// Live's selected track (0 Master); 127 for one the page does not have, such as a return track.
    var selected = 0
    /// Bars, beats and sixteenths, such as `25.3.1`.
    var position = ""

    /// `124`, or `127.5`.
    var bpm: String {
        let hundredths = (tempo + 5) / 10
        if hundredths % 100 == 0 { return "\(hundredths / 100)" }
        return hundredths % 10 == 0 ? "\(hundredths / 100).\(hundredths / 10 % 10)"
            : String(format: "%d.%02d", hundredths / 100, hundredths % 100)
    }
}

/// Live's mixer as deckOS knows it: what the script reported, or what was sent from here.
public struct AbletonState: Equatable, Sendable {
    /// Seconds without a message after which Live counts as gone; the script sends at least a level
    /// message about ten times a second.
    static let timeout: Double = 5
    /// When a track was last moved from here: a report already on its way must not move it back.
    static let settle: Double = 0.3

    var steps: [Int: Int] = [:]
    var flags: [FLStudioSwitch: Set<Int>] = [:]
    var armable: Set<Int> = []
    /// Live's own text for a volume, such as `-3.2 dB`.
    var volumeText: [Int: String] = [:]
    var names: [Int: String] = [:]
    var colors: [Int: UInt32] = [:]
    var levels: [Int] = []
    var transport: AbletonTransportState?
    var selectedHere: Double?
    var lastHeard: Double?
    var moved: [Int: Double] = [:]
    /// The selected track's pan, sends and devices, and the names of Live's return tracks.
    var detail: AbletonDetail?
    var returnNames: [Int: String] = [:]
    var returnColors: [Int: UInt32] = [:]

    var connected: Bool { lastHeard != nil }
    /// Tracks without Master; all of them until Live says how many it has.
    var trackCount: Int { levels.isEmpty ? AbletonLive.tracks : max(0, levels.count / 2 - 1) }
    var groupCount: Int { max(1, (trackCount + AbletonLive.perGroup - 1) / AbletonLive.perGroup) }

    func volume(_ track: Int) -> Double { steps[track].map(AbletonLive.value(step:)) ?? AbletonLive.unity }

    func title(_ track: Int) -> String {
        if let name = names[track], !name.isEmpty { return name }
        return track == 0 ? "Main" : "\(track)"
    }

    func isOn(_ flag: FLStudioSwitch, _ track: Int) -> Bool { flags[flag]?.contains(track) == true }

    mutating func set(_ flag: FLStudioSwitch, _ track: Int, _ on: Bool) {
        if on { flags[flag, default: []].insert(track) } else { flags[flag]?.remove(track) }
    }

    /// Tracks armed for recording, in order: "Lead, Vocal" or "Lead, Vocal, Bass +2".
    var armedNames: String? {
        let armed = (flags[.arm] ?? []).filter { $0 <= trackCount }.sorted()
        guard !armed.isEmpty else { return nil }
        let names = armed.prefix(3).map(title).joined(separator: ", ")
        return armed.count > 3 ? "\(names) +\(armed.count - 3)" : names
    }

    /// The track whose large meter is shown: Live's selected one, or Master.
    var selected: Int {
        guard let track = transport?.selected, track <= trackCount else { return 0 }
        return track
    }

    func level(_ track: Int) -> [Double]? {
        guard connected, levels.indices.contains(2 * track + 1) else { return nil }
        return [levels[2 * track], levels[2 * track + 1]].map {
            (Double($0) / Double(AbletonFeedback.maxLevel) * 1000).rounded() / 1000
        }
    }
}

extension HostCore {
    /// Applies what Live sent; true if the page now shows something else.
    public func receiveAbleton(_ words: [UInt32], now: Double) -> Bool {
        var new = ableton
        var session = abletonSession
        let wasConnected = ableton.connected
        func settled(_ track: Int) -> Bool { new.moved[track].map { now - $0 >= AbletonState.settle } ?? true }
        var lastSceneCount: AbletonFeedback.Event?
        for event in abletonFeedback.receive(words) {
            new.lastHeard = now
            if case .sceneCount = event { lastSceneCount = event }
            switch event {
            case .track(let track, let name, let color):
                new.names[track] = name
                new.colors[track] = color
            case .state(let track, let step, let flags, let canArm, let volume):
                new.volumeText[track] = volume
                if canArm { new.armable.insert(track) } else { new.armable.remove(track) }
                guard settled(track) else { break }
                new.steps[track] = step
                for flag in FLStudioSwitch.allCases { new.set(flag, track, flags.contains(flag)) }
            case .transport(var state):
                // A track just selected here wins over a report that was already on its way.
                if let at = new.selectedHere, now - at < AbletonState.settle { state.selected = new.selected }
                new.transport = state
            case .levels(let levels):
                new.levels = levels
            case .clip, .scene, .sceneCount:
                applyAbleton(event, to: &session)
            case .detail, .send, .returnTrack, .device:
                applyAbletonDetail(event, to: &new, now: now)
            }
        }
        var before = ableton
        before.lastHeard = before.lastHeard == nil ? nil : new.lastHeard
        ableton = new
        // Live (again) after a silence: it reports its first window until asked for this one.
        if !wasConnected, new.connected { abletonWantsWindow = true }
        // Live restarted its script (a set loaded) without a silence, or is still on a window from before:
        // ask again for this one.
        if case .sceneCount(_, let window)? = lastSceneCount, window != abletonWindow { abletonWantsWindow = true }
        // Fewer tracks: the group asked for may be gone. Ask for the one the remotes now show instead.
        if abletonWindow.group >= new.groupCount {
            abletonWindow.group %= new.groupCount
            abletonWantsWindow = true
            session.clearWindow()
        }
        let sessionChanged = session != abletonSession
        abletonSession = session
        return before != new || sessionChanged
    }

    /// Live was closed, or its script or output turned off: no levels, no names. True if it just happened.
    public func expireAbleton(now: Double) -> Bool {
        guard let heard = ableton.lastHeard, now - heard >= AbletonState.timeout else { return false }
        ableton = AbletonState()
        abletonSession = AbletonSession()
        return true
    }

    /// The track a strip shows; nil for an empty one.
    private func abletonTrack(_ strip: Int, _ view: DynamicView) -> Int? {
        let track = (view.abletonGroup % ableton.groupCount) * AbletonLive.perGroup + strip + 1
        return track <= ableton.trackCount ? track : nil
    }

    /// State and behavior of one control of the Ableton Live Mixer page (protocol.md 7.5).
    func abletonControl(_ slot: DynamicSlot, view: DynamicView) -> DynamicControl {
        let hidden = DynamicControl(state: ControlState(enabled: false, hidden: true), behavior: .none)
        let enabled = supportedActions.contains(.midiCC)
        func volume(_ track: Int) -> DynamicControl {
            let badge = track == 0 && !ableton.connected ? DynamicText.abletonSilent : nil
            return DynamicControl(
                state: ControlState(title: ableton.title(track), value: ableton.volume(track), badge: badge,
                                    enabled: enabled, subtitle: ableton.volumeText[track],
                                    levels: view.showsAbletonLevels ? ableton.level(track) : nil,
                                    color: ableton.colors[track]),
                behavior: .abletonVolume(track))
        }
        func flag(_ flag: FLStudioSwitch, _ track: Int) -> DynamicControl {
            // Before Live answers every track may be armed; then only those that can.
            if flag == .arm, ableton.connected, !ableton.armable.contains(track) { return hidden }
            let on = ableton.isOn(flag, track)
            let title: String
            switch flag {
            case .mute: title = on ? DynamicText.unmute : DynamicText.mute
            case .solo: title = DynamicText.solo
            case .arm: title = DynamicText.arm
            }
            return DynamicControl(state: ControlState(title: title, enabled: enabled, active: on ? true : nil),
                                  behavior: .abletonSwitch(flag, track))
        }
        func select(_ track: Int) -> DynamicControl {
            let on = ableton.connected && ableton.transport?.selected == track
            return DynamicControl(state: ControlState(title: DynamicText.select, enabled: enabled, active: on ? true : nil),
                                  behavior: .abletonSelect(track))
        }
        switch slot {
        case .abletonMaster: return volume(0)
        case .abletonMasterSelect: return select(0)
        case .abletonVolume(let i): return abletonTrack(i, view).map(volume) ?? hidden
        case .abletonSwitch(let f, let i): return abletonTrack(i, view).map { flag(f, $0) } ?? hidden
        case .abletonSelect(let i): return abletonTrack(i, view).map(select) ?? hidden
        case .abletonSelected:
            let track = ableton.selected
            return DynamicControl(
                state: ControlState(title: ableton.title(track), enabled: false,
                                    levels: view.showsAbletonLevels ? ableton.level(track) : nil, color: ableton.colors[track]),
                behavior: .none)
        case .abletonTransport(let key):
            let now = ableton.transport
            var state = ControlState(title: key.title, enabled: enabled,
                                     active: now?.on.contains(key) == true ? true : nil)
            // Position and tempo travel on the play key, like `levels` only while the page is shown.
            if key == .play, view.showsAbletonLevels, let now {
                state.subtitle = now.position
                state.note = now.bpm
            }
            if key == .record { state.subtitle = ableton.armedNames }
            return DynamicControl(state: state, behavior: .abletonTransport(key))
        case .abletonGroup(let g):
            guard g < ableton.groupCount, ableton.groupCount > 1 else { return hidden }
            let first = g * AbletonLive.perGroup + 1
            let shown = view.abletonGroup % ableton.groupCount == g
            return DynamicControl(state: ControlState(title: "\(first)-\(first + AbletonLive.perGroup - 1)",
                                                      enabled: true, active: shown ? true : nil),
                                  behavior: .abletonGroup(g))
        case .abletonDetail(let d): return abletonDetailControl(d)
        default: return abletonSessionControl(slot, view: view)
        }
    }

    /// States of the Ableton Live Mixer alone, for its frequent updates.
    func abletonStates(view: DynamicView) -> [String: ControlState] {
        guard config.hasAbletonPage else { return [:] }
        return Dictionary(uniqueKeysWithValues: DynamicLayout.slots(.ableton, menu: false, grid: grid).map {
            ($0.0.controlID, abletonControl($0.0, view: view).state)
        })
    }

    /// A fader input: the new volume is shown at once and sent if it is another step.
    func setAbletonVolume(_ track: Int, _ value: Double, now: Double) -> [OutputMessage] {
        let step = AbletonLive.step(value)
        guard ableton.steps[track] != step else { return [] }
        ableton.steps[track] = step
        ableton.moved[track] = now
        return Self.abletonMessage(AbletonLive.volumeChannel, track, step)
    }

    func toggleAbleton(_ flag: FLStudioSwitch, _ track: Int, now: Double) -> [OutputMessage] {
        let on = !ableton.isOn(flag, track)
        ableton.moved[track] = now
        ableton.set(flag, track, on)
        return Self.abletonMessage(AbletonLive.channel(flag), track, on ? 127 : 0)
    }

    /// Selects the track in Live too.
    func selectAbletonTrack(_ track: Int, now: Double) -> [OutputMessage] {
        // Before Live's first transport report too, so the override below has a track to keep.
        if ableton.transport == nil { ableton.transport = AbletonTransportState() }
        ableton.transport?.selected = track
        ableton.selectedHere = now
        return [.midi([0xB0 | UInt8(AbletonTransport.channel - 1), UInt8(AbletonTransport.selectCC), UInt8(track)])]
    }

    /// True once after Live starts answering, or reports another window: DeckHost then sends
    /// `abletonWindowMessages`.
    public func takeAbletonWindowRequest() -> Bool {
        defer { abletonWantsWindow = false }
        return abletonWantsWindow
    }

    /// One press; what it did comes back from Live.
    func abletonTransportMessage(_ key: AbletonTransport) -> [OutputMessage] {
        [.midi([0xB0 | UInt8(AbletonTransport.channel - 1), UInt8(AbletonTransport.firstCC + key.rawValue), 127])]
    }

    private static func abletonMessage(_ channel: Int, _ track: Int, _ value: Int) -> [OutputMessage] {
        [.midi([0xB0 | UInt8(channel - 1), UInt8(AbletonLive.firstCC + track), UInt8(value)])]
    }
}
