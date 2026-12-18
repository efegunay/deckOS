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
    try:
        import channels
    except ImportError:
        channels = None  # without it (a stand-in for FL Studio) the Plugin area stays off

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
    # The Plugin area (FLStudioPlugin.swift): knobs of one plug-in on a channel of their own.
    PLUGIN_CHANNEL = \(FLStudioPlugin.channel - 1)
    KNOBS = \(FLStudioPlugin.knobs)
    LAST = \(FLStudioPlugin.lastTouched)  # the last moved parameter, after the knobs
    VALUE_CC = \(FLStudioPlugin.valueCC)  # high 7 bits of knob i; the low ones on VALUE_LOW_CC + i
    VALUE_LOW_CC = \(FLStudioPlugin.valueLowCC)
    ASSIGN_CC = \(FLStudioPlugin.assignCC)  # which parameter knob i is, in the same two parts
    ASSIGN_LOW_CC = \(FLStudioPlugin.assignLowCC)
    PLUGIN_CC = \(FLStudioPlugin.targetCC)  # the plug-in first: channel or track, then slot
    PLUGIN_SLOT_CC = \(FLStudioPlugin.targetSlotCC)
    PRESET_CC = \(FLStudioPlugin.presetCC)
    LAST_PARAM_CC = \(FLStudioPlugin.lastParamCC)  # which parameter a "last moved" value is for
    LAST_PARAM_LOW_CC = \(FLStudioPlugin.lastParamLowCC)
    RACK = \(FLStudioPlugin.channelRack)  # the slot of a channel rack instrument
    MAX_PARAM = \(FLStudioPlugin.maxParam)
    MAX_CHIPS = \(FLStudioPlugin.maxChips)
    PARAM_BYTES = \(FLStudioPlugin.maxNameBytes)
    TEXT_BYTES = \(FLStudioPlugin.maxTextBytes)
    # The EQ page (FLStudioEQ.swift): band and field, then the value in two parts; templates by plug-in name.
    EQ_BAND_CC = \(FLStudioEQ.bandCC)
    EQ_FIELD_CC = \(FLStudioEQ.fieldCC)
    EQ_VALUE_CC = \(FLStudioEQ.valueCC)
    EQ_VALUE_LOW_CC = \(FLStudioEQ.valueLowCC)
    EQ_GLOBAL_CC = \(FLStudioEQ.globalCC)  # 1 bypass, 2 gain scale, 3 output, 4 auto gain (FLEQGlobal)
    EQ_VALUED = \(FLStudioEQ.pythonValued)  # fields reported as values, in order
    EQ_TEMPLATES = \(FLStudioEQ.pythonTemplates)
    PLUGIN_CONTROLS = {PLUGIN_CC, PLUGIN_SLOT_CC, PRESET_CC, LAST_PARAM_CC, LAST_PARAM_LOW_CC, EQ_BAND_CC, EQ_FIELD_CC,
                       EQ_GLOBAL_CC, EQ_VALUE_CC, EQ_VALUE_LOW_CC, *range(VALUE_CC, VALUE_CC + LAST + 1),
                       *range(VALUE_LOW_CC, VALUE_LOW_CC + LAST + 1), *range(ASSIGN_CC, ASSIGN_CC + KNOBS),
                       *range(ASSIGN_LOW_CC, ASSIGN_LOW_CC + KNOBS)}
    # The Pads area (FLStudioPads.swift): the channel first, then a note on or off, all on a channel of their own.
    PAD_CHANNEL = \(FLStudioPads.channel - 1)
    PAD_TARGET_CC = \(FLStudioPads.targetCC)
    PAD_LEASE_CC = \(FLStudioPads.leaseCC)  # DeckHost renews it every 2 s while an iPad shows the FL Studio page
    PAD_LEASE = \(FLStudioPads.leaseSeconds)
    PAD_NOTE = \(FLStudioPads.rackNote)
    PAD_BYTES = \(FLStudioPads.maxNameBytes)
    PADS = \(FLStudioPads.perBank * FLStudioPads.banks)
    HAS_PADS = channels is not None and hasattr(channels, "midiNoteOn") and hasattr(plugins, "getPadInfo")
    HAS_PLUGINS = channels is not None and hasattr(plugins, "setParamValue") and hasattr(plugins, "getParamName")
    WID_EFFECT = getattr(midi, "widPluginEffect", 6)
    WID_GENERATOR = getattr(midi, "widPluginGenerator", 7)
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
    plugin = None  # (channel or track, slot); slot -1 is the channel rack
    plugin_name = ""
    named = []  # parameters with a name
    knobs = [None] * KNOBS
    saved = {}  # knobs deckOS put on a plug-in, by its name, while FL Studio runs
    values = {}  # last value seen of every named parameter: a change there was made in FL Studio
    touched = None  # the parameter moved last in FL Studio
    focus = None  # the plug-in whose window was in front at the last update
    high = {}  # high 7 bits waiting for their low part
    plugin_index = 0  # the channel or track the next plug-in message from deckOS is for
    target_ok = True  # the last plug-in deckOS named is there
    last_set = [0.0]  # when "last moved" was last turned from deckOS
    eq = None  # (bands, {(band, field): (parameter, low, high)}, globals, bypass, auto gain) of an EQ
    # plug-in with a template
    eq_band = 0  # the band and field the next EQ value from deckOS is for
    eq_field = 0
    eq_global = 0  # a setting of the whole plug-in instead of a band, until the next band
    pad_target = [0]  # the channel the next pad note from deckOS is for
    pad_lease = [0.0]  # when DeckHost last asked for the pads' names and colours
    pad_notes = set()  # (channel, note) sounding from deckOS, ended if the script stops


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


    def eq_map(name, by_name):
        # The template's parameters found by name, never by number: (parameter, low, high).
        for names, bands, form, fields, scale, output, bypass, auto_gain in EQ_TEMPLATES:
            if name not in names:
                continue
            params = {}
            for band in range(bands):
                for f, field in enumerate(fields):
                    p = by_name.get(form.replace("{n}", str(band + 1)).replace("{name}", field[0]))
                    if p is not None:
                        params[(band, f)] = (p, field[1], field[2])
            if (0, 0) not in params or (0, 2) not in params:
                return None  # the same name, other parameters: not the plug-in the template knows
            found = [(by_name.get(g[0]), g[1], g[2]) for g in (scale, output)]
            return bands, params, found, by_name.get(bypass), by_name.get(auto_gain) if auto_gain else None
        return None


    def choose(target):
        global plugin, plugin_name, named, knobs, values, touched, eq
        plugin = target
        eq = None
        # Another plug-in, or the same one again: its bands are reported anew.
        for key in [k for k in sent if k == "eq globals" or isinstance(k, tuple) and k[0] == "eq"]:
            del sent[key]
        if target is None:
            return
        plugin_name = plugins.getPluginName(*target)
        count = min(plugins.getParamCount(*target), MAX_PARAM + 1)
        named = []
        by_name = {}
        for p in range(count):
            name = plugins.getParamName(p, *target)
            if name:
                named.append(p)
                by_name.setdefault(name, p)
        eq = eq_map(plugin_name, by_name)
        knobs = list(saved.get(plugin_name) or (named[:KNOBS] + [None] * KNOBS)[:KNOBS])
        values = dict((p, plugins.getParamValue(p, *target)) for p in named)
        touched = None
        high.clear()


    def set_plugin(control, value):
        global plugin_index, target_ok, touched, eq_band, eq_field, eq_global
        if control == PLUGIN_CC:
            plugin_index = value
            return
        if control == PLUGIN_SLOT_CC:
            chosen = (plugin_index, -1 if value == RACK else value)
            # A plug-in that has gone: what follows is not for the one shown now.
            target_ok = plugins.isValid(*chosen)
            if chosen != plugin and target_ok:
                choose(chosen)
            return
        if plugin is None or not target_ok:
            return
        if plugins.getPluginName(*plugin) != plugin_name:
            choose(plugin)  # another plug-in in the same place: its own parameters
        if control == EQ_BAND_CC:
            eq_band = value
            eq_global = 0
        elif control == EQ_FIELD_CC:
            eq_field = value
        elif control == EQ_GLOBAL_CC:
            eq_global = value
        elif control == EQ_VALUE_LOW_CC and eq_global:
            top = high.pop(EQ_VALUE_CC, None)
            # Only the template's own settings: bypass, gain scale, output level, auto gain.
            found = None
            if eq is not None:
                found = {1: eq[3], 2: eq[2][0][0], 3: eq[2][1][0], 4: eq[4]}.get(eq_global)
            if top is not None and found is not None:
                plugins.setParamValue(((top << 7) | value) / 16383.0, found, plugin[0], plugin[1], 0)
                values[found] = plugins.getParamValue(found, *plugin)
        elif control == EQ_VALUE_LOW_CC:
            top = high.pop(EQ_VALUE_CC, None)
            # Only a parameter of the template, never "Used": deckOS does not add bands.
            found = None if eq is None or eq_field == 0 else eq[1].get((eq_band, eq_field))
            used = None if eq is None else eq[1].get((eq_band, 0))
            if top is not None and found is not None and on(used[0] if used else None):
                plugins.setParamValue(((top << 7) | value) / 16383.0, found[0], plugin[0], plugin[1], 0)
                values[found[0]] = plugins.getParamValue(found[0], *plugin)
        elif control == PRESET_CC:
            (plugins.nextPreset if value >= 64 else plugins.prevPreset)(*plugin)
        elif control == LAST_PARAM_LOW_CC:
            top = high.pop(LAST_PARAM_CC, None)
            param = None if top is None else (top << 7) | value
            # The parameter deckOS shows: a later move in FL Studio does not take the drag over.
            touched = param if param in values else None
            last_set[0] = time.time()
        elif (control == LAST_PARAM_CC or control == EQ_VALUE_CC or VALUE_CC <= control <= VALUE_CC + LAST
              or ASSIGN_CC <= control < ASSIGN_CC + KNOBS):
            high[control] = value
        elif VALUE_LOW_CC <= control <= VALUE_LOW_CC + LAST:
            i = control - VALUE_LOW_CC
            param = touched if i == LAST else knobs[i]
            top = high.pop(VALUE_CC + i, None)
            if param is not None and top is not None:
                if i == LAST:
                    last_set[0] = time.time()  # the drag keeps its parameter (send_plugin)
                plugins.setParamValue(((top << 7) | value) / 16383.0, param, plugin[0], plugin[1], 0)
                # Moved from deckOS, not in FL Studio: not the "last moved" parameter.
                values[param] = plugins.getParamValue(param, *plugin)
        elif ASSIGN_LOW_CC <= control < ASSIGN_LOW_CC + KNOBS:
            i = control - ASSIGN_LOW_CC
            top = high.pop(ASSIGN_CC + i, None)
            if top is not None:
                param = (top << 7) | value
                # Only a parameter the plug-in has and names.
                knobs[i] = param if param in values else None
                saved[plugin_name] = list(knobs)


    def OnInit():
        sent.clear()


    def OnDeInit():
        # Notes deckOS started end with the script (security.md K7).
        for channel, note in list(pad_notes):
            try:
                channels.midiNoteOn(channel, note, 0)
            except Exception:
                pass
        pad_notes.clear()


    def play_pad(event):
        # Only the channel CC and notes; anything else on the channel is a key of the user's own.
        if event.midiId == midi.MIDI_CONTROLCHANGE and event.data1 == PAD_TARGET_CC:
            event.handled = True
            pad_target[0] = event.data2
            return
        if event.midiId == midi.MIDI_CONTROLCHANGE and event.data1 == PAD_LEASE_CC:
            event.handled = True
            if time.time() - pad_lease[0] > PAD_LEASE:
                # Asked again after a pause: everything is reported anew.
                for key in [k for k in sent if k == "pads" or isinstance(k, tuple) and k[0] == "pad"]:
                    del sent[key]
            pad_lease[0] = time.time()
            return
        if event.midiId not in (midi.MIDI_NOTEON, midi.MIDI_NOTEOFF):
            return
        event.handled = True
        channel = pad_target[0]
        velocity = event.data2 if event.midiId == midi.MIDI_NOTEON else 0
        try:
            if channel < channels.channelCount(True):
                channels.midiNoteOn(channel, event.data1, velocity)
                if velocity:
                    pad_notes.add((channel, event.data1))
                else:
                    pad_notes.discard((channel, event.data1))
        except Exception:
            pass  # FL Studio busy, or the channel just went away


    def OnMidiMsg(event):
        if event.midiChan == PAD_CHANNEL and HAS_PADS:
            play_pad(event)
            return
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
        if event.midiChan == PLUGIN_CHANNEL and HAS_PLUGINS:
            if event.data1 not in PLUGIN_CONTROLS:
                return  # a key of the user's own
            event.handled = True
            try:
                set_plugin(event.data1, event.data2)
            except Exception:
                pass  # FL Studio busy, or the plug-in just went away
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


    def plugin_bytes(target):
        return bytes([target[0], RACK if target[1] < 0 else target[1]])


    def hex_text(text, size):
        return text.strip().encode("utf-8")[:size].hex().encode("ascii")


    def focused():
        # The plug-in whose window is in front, if any.
        effect = mixer.getActiveEffectIndex() if hasattr(mixer, "getActiveEffectIndex") else None
        if effect:
            return (effect[0], effect[1])
        if ui.getFocused(WID_GENERATOR):
            channel = ui.getFocusedFormID()
            if 0 <= channel <= 127 and plugins.isValid(channel, -1):
                return (channel, -1)
        return None


    def send_knob(i, param):
        head = bytes([9]) + plugin_bytes(plugin) + bytes([i])
        if param is None:
            send_sysex(("knob", i), head + bytes([127, 127, 0, 0, 0]))
            return
        value = plugins.getParamValue(param, *plugin)
        # VST parameters not moved since the project opened come in the plug-in's own units.
        known = 0.0 <= value <= 1.0
        step = int(round(value * 16383)) if known else 0
        send_sysex(("knob", i), head + bytes([param >> 7, param & 0x7F, 1 if known else 0, step >> 7, step & 0x7F])
                   + hex_text(plugins.getParamName(param, *plugin), PARAM_BYTES) + b" "
                   + hex_text(plugins.getParamValueString(param, *plugin), TEXT_BYTES))


    def eq_value(param, low, high):
        # 0...1, or None. FL Studio gives a VST parameter not moved since the project opened in the plug-in's own
        # units (security.md 5.13); Pro-Q's value text is in them too, which tells the two apart.
        value = plugins.getParamValue(param, *plugin)
        plain = not 0 <= value <= 1
        if not plain and (low, high) != (0, 1):
            try:
                text = float(plugins.getParamValueString(param, *plugin).split()[0])
            except (ValueError, IndexError):
                text = None
            plain = (text is not None and abs(text - value) < 0.006
                     and abs((text - low) / (high - low) - value) > 0.006)
        if plain:
            value = (value - low) / (high - low)
        return value if 0 <= value <= 1 else None


    def eq_part(value):
        if value is None:
            return [0, 0, 0]
        step = int(round(value * 16383))
        return [1, step >> 7, step & 0x7F]


    def on(param):
        return param is not None and plugins.getParamValue(param, *plugin) >= 0.5


    def send_eq():
        bands, params, found, bypass, auto_gain = eq
        head = [13] + list(plugin_bytes(plugin))
        for band in range(bands):
            used = params.get((band, 0))
            if not on(used[0] if used else None):
                send_sysex(("eq", band), bytes(head + [band, 0]))
                continue
            enabled = params.get((band, 1))
            solo = params.get((band, 8))
            dynamics = params.get((band, 9))
            data = head + [band, 1 | (2 if enabled is None or on(enabled[0]) else 0)
                           | (4 if solo is not None and on(solo[0]) else 0)
                           | (8 if dynamics is not None and on(dynamics[0]) else 0)]
            for f in EQ_VALUED:
                p = params.get((band, f))
                if p is None and f == EQ_VALUED[-1]:
                    break  # no Dynamic Range in this plug-in: the six-value report (FLStudioEQ.band)
                data += eq_part(None if p is None else eq_value(*p))
            send_sysex(("eq", band), bytes(data))
        data = [14] + list(plugin_bytes(plugin)) + [(1 if on(bypass) else 0) | (2 if on(auto_gain) else 0)]
        for g in found:
            data += eq_part(None if g[0] is None else eq_value(*g))
        send_sysex("eq globals", bytes(data))


    def send_chips():
        # The selected channel's instrument and the effects of the selected mixer track.
        chips = []
        channel = channels.selectedChannel()
        if 0 <= channel <= 127 and plugins.isValid(channel, -1):
            chips.append((channel, -1))
        track = mixer.trackNumber()
        if 0 <= track <= 127:
            chips += [(track, s) for s in range(slot_count(track)) if plugins.isValid(track, s)]
        chips = chips[:MAX_CHIPS]
        if not chips:
            send_sysex("chips", bytes([12, 0]))
            return
        sent.pop("chips", None)
        for i, chip in enumerate(chips):
            name = plugins.getPluginName(chip[0], chip[1], True) or plugins.getPluginName(*chip)
            send_sysex(("chip", i), bytes([12, len(chips), i]) + plugin_bytes(chip) + hex_text(name, PARAM_BYTES))


    def send_plugin():
        global focus, touched
        front = focused()
        if front != focus:
            focus = front
            if front is not None and front != plugin:
                choose(front)
        if plugin is not None and not plugins.isValid(*plugin):
            choose(None)
        elif plugin is not None and plugins.getPluginName(*plugin) != plugin_name:
            choose(plugin)  # replaced in the same place
        if plugin is None:
            channel = channels.selectedChannel()
            if 0 <= channel <= 127 and plugins.isValid(channel, -1):
                choose((channel, -1))
        send_chips()
        if plugin is None or plugin[0] > 127:
            send_sysex("plugin", bytes([8, 127, 127, 0, 0, 0]))
            return
        moved, most = None, 0.0
        # Looking for the last moved parameter reads every named one: only every fourth update.
        for p in (named if turn == 0 else ()):
            value = plugins.getParamValue(p, *plugin)
            old = values.get(p)
            if old is not None and value != old:
                change = abs(value - old) if 0 <= value <= 1 and 0 <= old <= 1 else 1.0
                if change > most:
                    moved, most = p, change
            values[p] = value
        # Not while "last moved" is turned from deckOS: its values would go to another parameter.
        if moved is not None and time.time() - last_set[0] > 1.0:
            touched = moved
        flags = (1 if plugins.getPresetCount(*plugin) > 0 else 0) | (2 if focus == plugin else 0)
        count = len(named)
        send_sysex("plugin", bytes([8]) + plugin_bytes(plugin) + bytes([count >> 7, count & 0x7F, flags])
                   + hex_text(plugin_name, PARAM_BYTES))
        for i in range(KNOBS):
            send_knob(i, knobs[i])
        send_knob(LAST, touched)
        if eq is not None and turn == 0:
            send_eq()


    def send_pads():
        # The selected channel's FPC pads, else one pad per channel of the rack (global indexes).
        channel = channels.selectedChannel(False, 0, True)
        fpc = 0
        try:
            if 0 <= channel <= 126 and plugins.isValid(channel, -1, True):
                fpc = min(PADS, max(0, plugins.getPadInfo(channel, -1, 0, -1, True)))
        except Exception:
            fpc = 0  # not a drum plug-in, or an older FL Studio: the rack's pads
        header = bytes([15, 1, channel, fpc]) if fpc else bytes([15, 0, 127, min(PADS, channels.channelCount(True), 127)])
        if sent.get("pads") != header:
            # Another source or count: every pad is reported anew.
            for key in [k for k in sent if isinstance(k, tuple) and k[0] == "pad"]:
                del sent[key]
        if fpc:
            send_sysex("pads", header)
            for p in range(fpc):
                note = plugins.getPadInfo(channel, -1, 1, p, True)
                rgb = plugins.getPadInfo(channel, -1, 2, p, True) & 0xFFFFFF  # RGB, as FPC shows it
                if 0 <= note <= 127:
                    send_sysex(("pad", p), bytes([16, 1, p, channel, note])
                               + bytes([rgb >> 16, rgb >> 8 & 0xFF, rgb & 0xFF]).hex().encode("ascii"))
            return
        count = header[3]
        send_sysex("pads", header)
        for i in range(count):
            color = bytes(int(c) & 0xFF for c in utils.ColorToRGB(channels.getChannelColor(i, True)))
            send_sysex(("pad", i), bytes([16, 0, i, i, PAD_NOTE]) + color.hex().encode("ascii")
                       + hex_text(channels.getChannelName(i, True), PAD_BYTES))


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
            for key in [k for k in sent if k in ("detail", "sends", "plugin", "chips", "eq globals", "pads")
                        or isinstance(k, tuple) and k[0] in ("effect", "knob", "chip", "eq", "pad")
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
        if HAS_PLUGINS:
            try:
                send_plugin()
            except Exception:
                pass  # FL Studio busy, or the plug-in just went away
        # Names and colours of up to 64 channels: every fourth update, and only while an iPad shows the page.
        if HAS_PADS and turn == 1 and time.time() - pad_lease[0] <= PAD_LEASE:
            try:
                send_pads()
            except Exception:
                pass  # FL Studio busy, or a channel just went away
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
