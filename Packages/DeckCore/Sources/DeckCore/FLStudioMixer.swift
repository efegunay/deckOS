import Foundation

// FL Studio Mixer (config.md "FL Studio Mixer", security.md 5.13): the dynamic page "flStudio" with
// Master and mixer tracks 1-32, eight at a time (protocol.md 7.5), and the FL Studio MIDI script that
// moves the mixer with it and sends its state back. Both use the numbers here, so they always match.

/// Ready-made pages the Mac page editor adds in one step.
public enum PageTemplate: String, CaseIterable, Sendable {
    case flStudioMixer
    /// Meeting keys for Zoom, Teams and Meet (security.md 5.20).
    case meeting
    /// Ableton Live's mixer (AbletonLive.swift, security.md 5.13).
    case abletonMixer
    /// Logic Pro's mixer through Mackie Control (LogicPro.swift, security.md 5.13).
    case logicMixer
    /// Codex page (CodexPage.swift, security.md 5.15).
    case codex
    /// Antigravity page (AntigravityPage.swift, security.md 5.21).
    case antigravity
    /// Final Cut Pro editor page (FinalCut.swift, security.md 5.22).
    case finalCut

    public var title: String {
        switch self {
        case .flStudioMixer: return "FL Studio Mixer"
        case .meeting: return "Meeting Keys"
        case .abletonMixer: return "Ableton Live Mixer"
        case .logicMixer: return "Logic Pro Mixer"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .finalCut: return FinalCut.appName
        }
    }
}

/// An on/off key of a mixer strip. Each has a channel; track t is controller `firstCC + t`.
public enum FLStudioSwitch: CaseIterable, Sendable {
    case mute, solo, arm

    var channel: Int {
        switch self {
        case .mute: return 15
        case .solo: return 14
        case .arm: return 13
        }
    }

    /// The key's name; mute says what a press does now.
    public func title(on: Bool) -> String {
        switch self {
        case .mute: return on ? DynamicText.unmute : DynamicText.mute
        case .solo: return DynamicText.solo
        case .arm: return DynamicText.arm
        }
    }
}

/// The transport bar's keys. Each press is one message: controller `firstCC + rawValue`, value 127.
public enum FLStudioTransport: Int, CaseIterable, Sendable {
    case play, stop, record, songMode, metronome, countIn, loopRecord

    static let channel = 13
    static let firstCC = 102
    /// Value: the mixer track to select.
    static let selectCC = 110

    /// What VoiceOver and the "More" menu say.
    public var title: String {
        switch self {
        case .play: return "Play/Pause"
        case .stop: return "Stop"
        case .record: return "Record"
        case .songMode: return "Song Mode"
        case .metronome: return "Metronome"
        case .countIn: return "Count-In"
        case .loopRecord: return "Loop Recording"
        }
    }
}

public enum FLStudioMixer {
    public static let bundleID = "com.image-line.flstudio"
    public static let pageTitle = "FL Mixer"
    /// Mixer tracks 1-32; track 0 is Master.
    public static let tracks = 32
    /// Track strips shown together, next to Master.
    public static let perGroup = 8
    public static let groups = tracks / perGroup
    /// Channels of their own, (`FLStudioSwitch.channel` too), so the script never reacts to a
    /// `midi.cc` control the user made for something else. Track t is controller `firstCC + t`.
    static let volumeChannel = 16
    static let firstCC = 20
    /// FL Studio's 100% (0 dB) on its 0...1 fader; 1 is 125%.
    public static let unity = 0.8
    /// The step of 127 that means exactly `unity`.
    static let unityStep = 102

    static func value(step: Int) -> Double { step == unityStep ? unity : Double(step) / 127 }

    /// The track a controller number belongs to.
    static func track(_ cc: Int) -> Int? {
        (firstCC ... firstCC + tracks).contains(cc) ? cc - firstCC : nil
    }

    // MARK: FL Studio script

    /// `<FL Studio user data>/Settings/Hardware/deckOS/device_deckOS.py`: FL Studio lists a script
    /// only from a folder there, and only when its name starts with `device_`.
    public static let scriptFolder = "deckOS"
    public static let scriptName = "device_deckOS.py"

    /// `# name=` is the entry in FL Studio's Controller type list; `# supportedDevices=` lets FL
    /// Studio pick the script by itself for the "deckOS" MIDI source. `OnIdle` sends back what changed
    /// in FL Studio (`FLStudioFeedback`), if the "deckOS" output has the same port number.
    public static let script = """
    # name=deckOS
    # supportedDevices=deckOS
    # Written by deckOS (Settings > Integrations > FL Studio). Installing again replaces this file.

    import math
    import time

    import device
    import general
    import midi
    import mixer
    import plugins
    import transport
    import ui
    import utils

    VOLUME_CHANNEL = \(volumeChannel - 1)  # 0-based
    MUTE_CHANNEL = \(FLStudioSwitch.mute.channel - 1)
    SOLO_CHANNEL = \(FLStudioSwitch.solo.channel - 1)
    ARM_CHANNEL = \(FLStudioSwitch.arm.channel - 1)
    TRANSPORT_CHANNEL = \(FLStudioTransport.channel - 1)
    TRANSPORT_CC = \(FLStudioTransport.firstCC)
    SELECT_CC = \(FLStudioTransport.selectCC)
    FIRST_CC = \(firstCC)  # track 0 is Master
    TRACKS = \(tracks)
    DETAIL_CHANNEL = \(FLStudioParameter.channel - 1)
    DETAIL_TRACK_CC = \(FLStudioParameter.trackCC)
    TARGET_CC = \(FLStudioParameter.targetCC)
    LEVEL_CC = \(FLStudioParameter.levelCC)
    PAN_CC = \(FLStudioParameter.panCC)
    WIDTH_CC = \(FLStudioParameter.widthCC)
    MIX_CC = \(FLStudioParameter.mixCC)  # effect slot 0
    EFFECT_CC = \(FLStudioParameter.effectCC)
    SLOTS = \(FLStudioParameter.slots)
    DETAIL_CONTROLS = {DETAIL_TRACK_CC, TARGET_CC, LEVEL_CC, PAN_CC, WIDTH_CC,
                       *range(MIX_CC, MIX_CC + SLOTS), *range(EFFECT_CC, EFFECT_CC + SLOTS)}
    SENDS = \(FLStudioParameter.sends)
    MAX_TRACK = \(FLStudioParameter.maxTrack)
    # Older versions of FL Studio have no commands for these.
    HAS_EFFECTS = hasattr(mixer, "getPluginMixLevel") and hasattr(mixer, "getPluginMuteState")
    HAS_SENDS = hasattr(mixer, "getRouteToLevel")
    NAME_BYTES = \(FLStudioFeedback.maxNameBytes)
    INTERVAL = 0.045  # seconds between updates
    TURNS = 4  # names, colours and switches of a track are read every fourth update

    # Switches of a mixer track: is it on, and what toggles it.
    SWITCHES = {
        MUTE_CHANNEL: (mixer.isTrackMuted, mixer.muteTrack),
        SOLO_CHANNEL: (mixer.isTrackSolo, mixer.soloTrack),
        ARM_CHANNEL: (mixer.isTrackArmed, mixer.armTrack),
    }
    TRANSPORT = (
        transport.start,  # play or pause
        transport.stop,
        transport.record,
        transport.setLoopMode,  # pattern or song
        lambda: transport.globalTransport(midi.FPT_Metronome, 1),
        lambda: transport.globalTransport(midi.FPT_CountDown, 1),
        lambda: transport.globalTransport(midi.FPT_LoopRecord, 1),
    )

    sent = {}
    last_update = 0
    resend = 0
    turn = 0
    detail_track = 0  # the track and send target the next detail value is for
    target = 0


    def volume(value):
        # FL Studio's 100% (0 dB) is 0.8, between steps 101 and 102 of 127: land on it exactly.
        return 0.8 if value == \(unityStep) else value / 127.0


    def last_track():
        # trackCount() also counts Master and Current.
        return min(TRACKS, mixer.trackCount() - 2)


    def slot_count(track):
        return min(SLOTS, mixer.getSlotCount(track)) if hasattr(mixer, "getSlotCount") else 10


    def centred(step):
        # Pan and stereo separation: 64 is exactly the middle, 1 and 127 the ends.
        return max(-1.0, min(1.0, (step - 64) / 63.0))


    def set_detail(control, value):
        global detail_track, target
        if control == DETAIL_TRACK_CC:
            detail_track = value
            return
        if control == TARGET_CC:
            target = value
            return
        track = detail_track
        if track > last_track():
            return
        if control == PAN_CC:
            mixer.setTrackPan(track, centred(value))
        elif control == WIDTH_CC:
            mixer.setTrackStereoSep(track, centred(value))
        elif control == LEVEL_CC:
            # Never makes a send, only sets the level of one the track has.
            if HAS_SENDS and 0 < target <= mixer.trackCount() - 2 and mixer.getRouteSendActive(track, target):
                mixer.setRouteToLevel(track, target, volume(value))
        elif HAS_EFFECTS and MIX_CC <= control < MIX_CC + SLOTS:
            slot = control - MIX_CC
            if slot < slot_count(track) and mixer.isTrackPluginValid(track, slot):
                mixer.setPluginMixLevel(track, slot, value / 127.0)
        elif HAS_EFFECTS and EFFECT_CC <= control < EFFECT_CC + SLOTS:
            slot = control - EFFECT_CC
            if slot < slot_count(track) and mixer.isTrackPluginValid(track, slot):
                # setPluginMuteState only turns effects off; this event does both (1 is on).
                general.processRECEvent(mixer.getTrackPluginId(track, slot) + midi.REC_Plug_Mute,
                                        1 if value >= 64 else 0, midi.REC_UpdateValue | midi.REC_UpdateControl)


    def OnInit():
        sent.clear()


    def OnMidiMsg(event):
        if event.midiId != midi.MIDI_CONTROLCHANGE:
            return
        command = event.data1 - TRANSPORT_CC
        if event.midiChan == TRANSPORT_CHANNEL and 0 <= command < len(TRANSPORT):
            event.handled = True
            if event.data2 >= 64:
                try:
                    TRANSPORT[command]()
                except TypeError:
                    pass  # see below
            return
        if event.midiChan == TRANSPORT_CHANNEL and event.data1 == SELECT_CC:
            event.handled = True
            if event.data2 <= last_track():
                try:
                    mixer.setTrackNumber(event.data2, midi.curfxScrollToMakeVisible)
                except TypeError:
                    pass
            return
        if event.midiChan == DETAIL_CHANNEL:
            if event.data1 not in DETAIL_CONTROLS:
                return  # a key of the user's own
            event.handled = True
            try:
                set_detail(event.data1, event.data2)
            except TypeError:
                pass
            return
        if event.midiChan != VOLUME_CHANNEL and event.midiChan not in SWITCHES:
            return
        track = event.data1 - FIRST_CC
        if not 0 <= track <= TRACKS:
            return
        event.handled = True
        if track > last_track():
            return
        try:
            if event.midiChan == VOLUME_CHANNEL:
                mixer.setTrackVolume(track, volume(event.data2))
            else:
                is_on, toggle = SWITCHES[event.midiChan]
                if bool(is_on(track)) != (event.data2 >= 64):
                    toggle(track)
        except TypeError:
            return  # "Operation unsafe at current time": FL Studio is busy, for example with a dialog
        # deckOS already shows this value; OnIdle answers only if FL Studio has another one.
        sent[(event.midiChan, track)] = event.data2


    def send_cc(channel, track, value):
        if sent.get((channel, track)) != value:
            sent[(channel, track)] = value
            device.midiOutMsg((midi.MIDI_CONTROLCHANGE | channel) + ((FIRST_CC + track) << 8) + (value << 16))


    def send_sysex(kind, data):
        if sent.get(kind) != data:
            sent[kind] = data
            device.midiOutSysex(bytes([0xF0, 0x7D, 0x64, 0x4F]) + data + bytes([0xF7]))


    def level(track, side):
        # Tenths of a dB above -60, at most +6 dB, in two 7-bit parts.
        peak = mixer.getTrackPeaks(track, side)
        if peak <= 0.001:
            return 0, 0
        tenths = max(0, min(660, int(round((20 * math.log10(peak) + 60) * 10))))
        return tenths >> 7, tenths & 0x7F


    def transport_state():
        states = (transport.isPlaying(), transport.isRecording(), transport.getLoopMode() == 1,
                  ui.isMetronomeEnabled(), ui.isPrecountEnabled(), ui.isLoopRecEnabled())
        flags = sum(1 << i for i, on in enumerate(states) if on)
        tempo = mixer.getCurrentTempo()
        if tempo < 1000:
            tempo *= 1000  # some versions answer in BPM, others in thousandths
        tempo = max(0, min(0x1FFFFF, int(round(tempo))))
        hint = transport.getSongPosHint().encode("ascii", "ignore")[:\(FLStudioFeedback.maxPosition)]
        return bytes([3, flags, tempo >> 14, tempo >> 7 & 0x7F, tempo & 0x7F,
                      min(127, mixer.trackNumber())]) + hint


    def hex_name(text):
        return text.encode("utf-8")[:NAME_BYTES].hex().encode("ascii")


    def send_name(track):
        color = bytes(int(c) & 0xFF for c in utils.ColorToRGB(mixer.getTrackColor(track)))
        send_sysex(("name", track), bytes([1, track]) + color.hex().encode("ascii") + hex_name(mixer.getTrackName(track)))


    def send_detail(last):
        # Pan, width, effects and sends of the selected track, or of Master.
        track = mixer.trackNumber()
        if not 0 <= track <= last:
            track = 0
        changed = sent.get("detail track") != track
        # Every fourth update, and at once for another track.
        if turn and not changed:
            return
        if changed:
            sent["detail track"] = track
            for slot in range(SLOTS):
                sent.pop(("effect", slot), None)

        def step(value, scale, low=0):
            return max(low, min(127, int(round(value * scale))))

        state = [5, track, step(mixer.getTrackPan(track) * 63 + 64, 1, 1),
                 step(mixer.getTrackStereoSep(track) * 63 + 64, 1, 1)]
        effects = []
        if HAS_EFFECTS:
            effects = [s for s in range(slot_count(track)) if mixer.isTrackPluginValid(track, s)]
        for slot in effects:
            state += [slot, 1 if mixer.getPluginMuteState(track, slot) else 0,  # 1 is on
                      step(mixer.getPluginMixLevel(track, slot), 127)]
        send_sysex("detail", bytes(state))
        for slot in effects:
            name = plugins.getPluginName(track, slot, True) or plugins.getPluginName(track, slot)
            send_sysex(("effect", slot), bytes([6, track, slot]) + hex_name(name))
        if not HAS_SENDS:
            return
        state = [7, track]
        # The route to Master, which almost every track has, is not a send.
        targets = [t for t in range(1, min(MAX_TRACK, mixer.trackCount() - 2) + 1)
                   if t != track and mixer.getRouteSendActive(track, t)][:SENDS]
        for t in targets:
            state += [t, step(mixer.getRouteToLevel(track, t), 127)]
            if t > last:
                send_name(t)
        send_sysex("sends", bytes(state))


    def OnIdle():
        global last_update, resend, turn
        if not device.isAssigned():
            return
        now = time.time()
        if abs(now - last_update) < INTERVAL:
            return
        last_update = now
        last = last_track()
        turn = (turn + 1) % TURNS
        # deckOS may have started after FL Studio: one track is sent again each time, all in 2 seconds.
        resend = resend + 1 if resend < last else 0
        for key in (VOLUME_CHANNEL, "name", *SWITCHES):
            sent.pop((key, resend), None)
        if resend == 0:
            sent.pop("levels", None)
            sent.pop("transport", None)
            for key in [k for k in sent if k in ("detail", "sends") or isinstance(k, tuple) and k[0] == "effect"
                        or isinstance(k, tuple) and k[0] == "name" and k[1] > last]:
                del sent[key]
        for track in range(last + 1):
            send_cc(VOLUME_CHANNEL, track, max(0, min(127, int(round(mixer.getTrackVolume(track) * 127)))))
            if track != resend and track % TURNS != turn:
                continue
            for channel, (is_on, _) in SWITCHES.items():
                send_cc(channel, track, 127 if is_on(track) else 0)
            send_name(track)
        send_sysex("transport", transport_state())
        send_detail(last)  # after the transport, which says which track is selected
        send_sysex("levels", bytes([4]) + bytes(
            part for track in range(last + 1) for side in (midi.PEAK_L, midi.PEAK_R) for part in level(track, side)))

    """
}

extension Action {
    /// A `midi.*` action: DeckHost opens its "deckOS" MIDI source (security.md 5.13).
    public var isMIDI: Bool {
        if case .midi = self { return true }
        return false
    }
}

extension HostConfig {
    /// The FL Studio Mixer page: DeckHost also opens the way back.
    public var hasFLStudioPage: Bool { pages.contains { $0.dynamic == .flStudio } }

    /// DeckHost needs its MIDI source.
    public var usesMIDI: Bool {
        hasFLStudioPage || hasAbletonPage || pages.contains { $0.controls.contains { $0.action?.isMIDI == true } }
    }
}
