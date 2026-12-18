import Foundation

// What FL Studio's deckOS script sends back (security.md 5.13 "From FL Studio"): volume, mute, solo
// and arm as the same CCs the page sends; names with colours, the levels and the transport as short SysEx
// messages. Any app on the
// Mac can write to the MIDI destination, so this is untrusted: it only changes what the FL Mixer page
// shows, never runs an action.

/// Reads MIDI 1.0 messages in Universal MIDI Packet words, as CoreMIDI delivers them.
public struct FLStudioFeedback: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case volume(track: Int, step: Int)
        case flag(FLStudioSwitch, track: Int, Bool)
        case track(Int, name: String, color: UInt32)
        /// Left and right, 0-127, of Master and every track FL Studio has (at most 32).
        case levels([Int])
        case transport(FLStudioTransportState)
        /// Pan, width and effects of a track, without its sends.
        case detail(FLStudioDetail)
        case sends(track: Int, [Int: Int])
        case effect(track: Int, slot: Int, name: String)
        /// The Plugin area (FLStudioPlugin.swift): the plug-in shown, one of its knobs, the plug-ins offered.
        case pluginHeader(FLPluginHeader?)
        case pluginKnob(FLPluginTarget, Int, FLPluginKnob?)
        case pluginChips(count: Int, place: Int, FLPluginChip?)
        /// The EQ page (FLStudioEQ.swift): one band, and the plug-in's global values.
        case eqBand(FLPluginTarget, Int, FLEQBand)
        case eqGlobals(FLPluginTarget, FLEQGlobals)
        /// The Pads area (FLStudioPads.swift): where the pads come from and how many, then one pad.
        case padHeader(FLPadSource, fpcChannel: Int?, count: Int)
        case pad(FLPadSource, place: Int, FLPad)
    }

    /// `7D` (non-commercial), "dO", then 1, the track, and its RGB colour and UTF-8 name as hex
    /// digits; or 3, flags, tempo (three 7-bit parts), selected track and the position as text; or 4 and the
    /// levels (two 7-bit parts each, tenths of a dB above -60). For the selected track also 5 and 7
    /// (`detail`, `sends`), and 6, the track, an effect slot and its name as hex digits.
    static let sysExHeader: [UInt8] = [0x7D, 0x64, 0x4F]
    static let maxNameBytes = 48
    static let maxPosition = 16
    /// The levels are the longest; a plug-in knob (kind 9) is at most 3 + 9 + 64 + 1 + 32.
    static let maxSysEx = 3 + 1 + 4 * (FLStudioMixer.tracks + 1)
    /// +6 dB, the top of the meters.
    static let maxLevel = 660

    /// A SysEx being received; nil between messages or after one that was too long.
    private var sysEx: [UInt8]?

    public init() {}

    public mutating func receive(_ words: [UInt32]) -> [Event] {
        var events: [Event] = []
        var i = 0
        while i < words.count {
            let word = words[i]
            switch word >> 28 {
            case 0x2:
                if let e = Self.controlChange(word) { events.append(e) }
                i += 1
            case 0x3:
                guard i + 1 < words.count else { return events }
                if let e = sysEx7(word, words[i + 1]) { events.append(e) }
                i += 2
            // Sizes of the other packet types, skipped whole.
            case 0x0, 0x1, 0x6, 0x7: i += 1
            case 0x4, 0x8, 0x9, 0xA: i += 2
            case 0xB, 0xC: i += 3
            default: i += 4
            }
        }
        return events
    }

    private static func controlChange(_ word: UInt32) -> Event? {
        let status = word >> 16 & 0xFF, controller = Int(word >> 8 & 0x7F), value = Int(word & 0x7F)
        guard let track = FLStudioMixer.track(controller) else { return nil }
        guard status & 0xF0 == 0xB0 else { return nil }
        let channel = Int(status & 0xF) + 1
        if channel == FLStudioMixer.volumeChannel { return .volume(track: track, step: value) }
        return FLStudioSwitch.allCases.first { $0.channel == channel }.map { .flag($0, track: track, value >= 64) }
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

    private static func message(_ data: [UInt8]) -> Event? {
        guard data.count >= 5, Array(data.prefix(3)) == sysExHeader else { return nil }
        if data[3] == 4 {
            let parts = data.dropFirst(4).map(Int.init)
            guard parts.count % 4 == 0, parts.count <= 4 * (FLStudioMixer.tracks + 1) else { return nil }
            return .levels(stride(from: 0, to: parts.count, by: 2).map { min(maxLevel, parts[$0] << 7 | parts[$0 + 1]) })
        }
        if data[3] == 3 {
            guard data.count >= 9, data.count <= 9 + maxPosition else { return nil }
            let on = FLStudioTransport.stateOrder.enumerated().filter { data[4] >> $0.offset & 1 == 1 }.map(\.element)
            let text = data.dropFirst(9).filter { (0x20...0x7E).contains($0) }
            return .transport(FLStudioTransportState(
                on: Set(on), tempo: Int(data[5]) << 14 | Int(data[6]) << 7 | Int(data[7]),
                selected: Int(data[8]),
                position: String(decoding: text, as: UTF8.self).trimmingCharacters(in: .whitespaces)))
        }
        switch data[3] {
        case 5: return detail(data.dropFirst(4))
        case 6:
            guard data.count >= 6, Int(data[4]) <= FLStudioMixer.tracks, Int(data[5]) < FLStudioParameter.slots,
                  let name = hexDecoded(data.dropFirst(6)) else { return nil }
            return .effect(track: Int(data[4]), slot: Int(data[5]), name: Self.name(name[...]))
        case 7: return sends(data.dropFirst(4))
        case 8: return FLStudioPlugin.header(data.dropFirst(4).map(Int.init))
        case 9: return FLStudioPlugin.knob(data.dropFirst(4).map(Int.init))
        case 12: return FLStudioPlugin.chip(data.dropFirst(4).map(Int.init))
        case 13: return FLStudioEQ.band(data.dropFirst(4).map(Int.init))
        case 14: return FLStudioEQ.globals(data.dropFirst(4).map(Int.init))
        case 15: return FLStudioPads.header(data.dropFirst(4).map(Int.init))
        case 16: return FLStudioPads.pad(data.dropFirst(4).map(Int.init))
        // Tracks above 32 only as the target of a send.
        case 1:
            guard let bytes = hexDecoded(data.dropFirst(5)), bytes.count >= 3 else { return nil }
            return .track(Int(data[4]), name: name(bytes.dropFirst(3)),
                          color: bytes.prefix(3).reduce(0) { $0 << 8 | UInt32($1) })
        default: return nil
        }
    }

    private static func name(_ bytes: ArraySlice<UInt8>) -> String { midiName(bytes, maxBytes: maxNameBytes) }
}

/// What FL Studio's transport does now.
public struct FLStudioTransportState: Equatable, Sendable {
    var on: Set<FLStudioTransport> = []
    /// Thousandths of a BPM.
    var tempo = 0
    /// FL Studio's selected mixer track; may be one the page does not have.
    var selected = 0
    /// FL Studio's own text, such as `12:03:00`.
    var position = ""

    /// `128`, or `127.5`.
    var bpm: String {
        let tenths = (tempo + 50) / 100
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }
}

extension FLStudioTransport {
    /// The bits of the script's flags, lowest first.
    static let stateOrder: [FLStudioTransport] = [.play, .record, .songMode, .metronome, .countIn, .loopRecord]
}

/// FL Studio's mixer as deckOS knows it: what the script reported, or what was sent from here.
public struct FLStudioState: Equatable, Sendable {
    /// Seconds without a message after which FL Studio counts as gone; the script sends at least
    /// every 2 seconds.
    static let timeout: Double = 5

    var steps: [Int: Int] = [:]
    var flags: [FLStudioSwitch: Set<Int>] = [:]
    var transport: FLStudioTransportState?
    /// When a track was last selected from here.
    var selectedHere: Double?
    var names: [Int: String] = [:]
    var colors: [Int: UInt32] = [:]
    var levels: [Int] = []
    var lastHeard: Double?
    /// When a track was last moved from here: a report already on its way must not move it back.
    var moved: [Int: Double] = [:]
    static let settle: Double = 0.3
    /// The selected track's pan, width, effects and sends, and when one was last moved from here.
    var detail: FLStudioDetail?
    var movedDetail: [FLStudioParameter: Double] = [:]
    var effectNames: [Int: String] = [:]
    /// The Plugin area.
    var plugin = FLPluginState()
    /// The Pads area.
    var pads = FLPadState()
    /// FL Studio's output spectrum from Mixr while an iPad shows it (protocol.md 9.2 `spectrum.*`):
    /// 0...1 per band, and when it last came.
    var spectrum: [Double]?
    var spectrumAt: Double?

    var connected: Bool { lastHeard != nil }
    /// Tracks without Master; all of them until FL Studio says how many it has.
    var trackCount: Int { levels.isEmpty ? FLStudioMixer.tracks : levels.count / 2 - 1 }
    var groupCount: Int {
        max(1, (trackCount + FLStudioMixer.perGroup - 1) / FLStudioMixer.perGroup)
    }

    func volume(_ track: Int) -> Double {
        steps[track].map(FLStudioMixer.value(step:)) ?? FLStudioMixer.unity
    }

    func title(_ track: Int) -> String {
        if let name = names[track], !name.isEmpty { return name }
        return track == 0 ? "Master" : "Track \(track)"
    }

    func isOn(_ flag: FLStudioSwitch, _ track: Int) -> Bool { flags[flag]?.contains(track) == true }

    mutating func set(_ flag: FLStudioSwitch, _ track: Int, _ on: Bool) {
        if on { flags[flag, default: []].insert(track) } else { flags[flag]?.remove(track) }
    }

    /// Tracks FL Studio records audio from, in order: "Lead, Vocal" or "Lead, Vocal, Bass +2".
    var armedNames: String? {
        let armed = (flags[.arm] ?? []).filter { $0 <= trackCount }.sorted()
        guard !armed.isEmpty else { return nil }
        let names = armed.prefix(3).map(title).joined(separator: ", ")
        return armed.count > 3 ? "\(names) +\(armed.count - 3)" : names
    }

    /// The track whose large meter is shown: FL Studio's selected one, or Master.
    var selected: Int {
        guard let track = transport?.selected, track <= trackCount else { return 0 }
        return track
    }

    func level(_ track: Int) -> [Double]? {
        guard connected, levels.indices.contains(2 * track + 1) else { return nil }
        // Three decimals: a tenth of a dB.
        return [levels[2 * track], levels[2 * track + 1]].map {
            (Double($0) / Double(FLStudioFeedback.maxLevel) * 1000).rounded() / 1000
        }
    }
}

extension HostCore {
    /// Applies what FL Studio sent; true if the page now shows something else.
    public func receiveFLStudio(_ words: [UInt32], now: Double) -> Bool {
        var new = flStudio
        func settled(_ track: Int) -> Bool { new.moved[track].map { now - $0 >= FLStudioState.settle } ?? true }
        for event in flStudioFeedback.receive(words) {
            new.lastHeard = now
            switch event {
            case .volume(let track, let step) where settled(track): new.steps[track] = step
            case .flag(let flag, let track, let on) where settled(track): new.set(flag, track, on)
            case .track(let track, let name, let color):
                new.names[track] = name
                new.colors[track] = color
            case .levels(let levels): new.levels = levels
            case .transport(var state):
                // A track just selected here wins over a report that was already on its way.
                if let at = new.selectedHere, now - at < FLStudioState.settle { state.selected = new.selected }
                new.transport = state
            case .detail(let detail): new.receive(detail, now: now)
            case .sends(let track, let levels): new.receive(sends: levels, track: track, now: now)
            case .effect(let track, let slot, let name) where new.detail?.track == track: new.effectNames[slot] = name
            case .pluginHeader(let header):
                applyFLPluginKnobs(header, previous: new.plugin.header)
                new.plugin.receive(header)
            case .pluginKnob(let target, let i, let knob): new.plugin.receive(target, i, knob, now: now)
            case .pluginChips(let count, let place, let chip): new.plugin.receive(chips: count, place, chip)
            case .eqBand(let target, let i, let band): new.plugin.receive(target, band: i, band, now: now)
            case .eqGlobals(let target, let globals): new.plugin.receive(target, globals: globals, now: now)
            case .padHeader(let source, let fpc, let count): new.pads.receive(source: source, fpcChannel: fpc, count: count)
            case .pad(let source, let place, let pad): new.pads.receive(source: source, place: place, pad)
            case .volume, .flag, .effect: break
            }
        }
        var before = flStudio
        before.lastHeard = before.lastHeard == nil ? nil : new.lastHeard
        flStudio = new
        return before != new
    }

    /// FL Studio was closed, or its output to deckOS turned off: no levels, no names. True if it
    /// just happened.
    public func expireFLStudio(now: Double) -> Bool {
        guard let heard = flStudio.lastHeard, now - heard >= FLStudioState.timeout else { return false }
        flStudio = FLStudioState()
        return true
    }

    /// The track a strip shows; nil for an empty one.
    private func flStudioTrack(_ strip: Int, _ view: DynamicView) -> Int? {
        let track = (view.flStudioGroup % flStudio.groupCount) * FLStudioMixer.perGroup + strip + 1
        return track <= flStudio.trackCount ? track : nil
    }

    /// State and behavior of one control of the FL Studio Mixer page (protocol.md 7.5).
    func flStudioControl(_ slot: DynamicSlot, view: DynamicView) -> DynamicControl {
        let hidden = DynamicControl.hidden
        let enabled = supportedActions.contains(.midiCC)
        func volume(_ track: Int) -> DynamicControl {
            let badge = track == 0 && !flStudio.connected ? DynamicText.flStudioSilent : nil
            return DynamicControl(
                state: ControlState(title: flStudio.title(track), value: flStudio.volume(track), badge: badge,
                                    enabled: enabled, levels: view.showsLevels ? flStudio.level(track) : nil,
                                    color: flStudio.colors[track]),
                behavior: .flStudioVolume(track))
        }
        func flag(_ flag: FLStudioSwitch, _ track: Int) -> DynamicControl {
            let on = flStudio.isOn(flag, track)
            let title = flag.title(on: on)
            return DynamicControl(state: ControlState(title: title, enabled: enabled, active: on ? true : nil),
                                  behavior: .flStudioSwitch(flag, track))
        }
        func select(_ track: Int) -> DynamicControl {
            let on = flStudio.connected && flStudio.selected == track
            return DynamicControl(state: ControlState(title: DynamicText.select, enabled: enabled, active: on ? true : nil),
                                  behavior: .flStudioSelect(track))
        }
        switch slot {
        case .flStudioMaster: return volume(0)
        case .flStudioMasterSelect: return select(0)
        case .flStudioSelect(let i): return flStudioTrack(i, view).map(select) ?? hidden
        case .flStudioSelected:
            let track = flStudio.selected
            return DynamicControl(
                state: ControlState(title: flStudio.title(track), enabled: false,
                                    levels: view.showsLevels ? flStudio.level(track) : nil, color: flStudio.colors[track]),
                behavior: .none)
        case .flStudioDetail(let part): return flStudioDetailControl(part)
        case .flStudioPlugin(let part): return flStudioPluginControl(part, view: view)
        case .flStudioPad(let part): return flStudioPadControl(part, view: view)
        case .flStudioMasterSwitch(let f): return flag(f, 0)
        case .flStudioVolume(let i): return flStudioTrack(i, view).map(volume) ?? hidden
        case .flStudioSwitch(let f, let i): return flStudioTrack(i, view).map { flag(f, $0) } ?? hidden
        case .flStudioTransport(let key):
            let now = flStudio.transport
            var state = ControlState(title: key.title, enabled: enabled, active: now?.on.contains(key) == true ? true : nil)
            // Position and tempo travel on the play key, like `levels` only while the page is shown.
            if key == .play, view.showsLevels, let now {
                state.subtitle = now.position
                state.note = now.bpm
            }
            if key == .record { state.subtitle = flStudio.armedNames }
            return DynamicControl(state: state, behavior: .flStudioTransport(key))
        case .flStudioGroup(let g):
            guard g < flStudio.groupCount, flStudio.groupCount > 1 else { return hidden }
            let first = g * FLStudioMixer.perGroup + 1
            let shown = view.flStudioGroup % flStudio.groupCount == g
            return DynamicControl(state: ControlState(title: "\(first)-\(first + FLStudioMixer.perGroup - 1)",
                                                      enabled: true, active: shown ? true : nil),
                                  behavior: .flStudioGroup(g))
        default: return hidden
        }
    }

    /// A fader input: the new volume is shown at once and sent if it is another step.
    func setFLStudioVolume(_ track: Int, _ value: Double, now: Double) -> [OutputMessage] {
        let step = midiStep(value)
        guard flStudio.steps[track] != step else { return [] }
        flStudio.steps[track] = step
        flStudio.moved[track] = now
        return Self.flStudioMessage(FLStudioMixer.volumeChannel, track, step)
    }

    func toggleFLStudio(_ flag: FLStudioSwitch, _ track: Int, now: Double) -> [OutputMessage] {
        let on = !flStudio.isOn(flag, track)
        flStudio.moved[track] = now
        flStudio.set(flag, track, on)
        return Self.flStudioMessage(flag.channel, track, on ? 127 : 0)
    }

    /// Selects the track in FL Studio too.
    func selectFLStudioTrack(_ track: Int, now: Double) -> [OutputMessage] {
        flStudio.transport?.selected = track
        flStudio.selectedHere = now
        return [midiControlChange(channel: FLStudioTransport.channel, FLStudioTransport.selectCC, track)]
    }

    /// One press; what it did comes back from FL Studio.
    func flStudioTransportMessage(_ key: FLStudioTransport) -> [OutputMessage] {
        [midiControlChange(channel: FLStudioTransport.channel, FLStudioTransport.firstCC + key.rawValue, 127)]
    }

    private static func flStudioMessage(_ channel: Int, _ track: Int, _ value: Int) -> [OutputMessage] {
        [midiControlChange(channel: channel, FLStudioMixer.firstCC + track, value)]
    }
}
