import Foundation

// The Plugin area of the FL Studio page (protocol.md 7.5, security.md 5.13): eight knobs of one plug-in, the
// parameter last moved in FL Studio, its presets, and the plug-ins of the selected channel and mixer track.
// deckOS -> FL Studio: control changes on a channel of their own, the plug-in first, so a value never lands on a
// plug-in chosen in the meantime. FL Studio -> deckOS: short SysEx messages, untrusted like the mixer's: they only
// change what the page shows. The iPad sends knob numbers and values; which parameter a knob is, the script and
// DeckHost decide (security.md K1).

/// A plug-in in FL Studio: a channel rack instrument (`slot` -1) or the effect in a mixer track's slot.
public struct FLPluginTarget: Hashable, Codable, Sendable {
    /// The channel (grouped order) or the mixer track, 0-127.
    public var index: Int
    /// The mixer slot from 0, or -1 for the channel rack.
    public var slot: Int

    public init(index: Int, slot: Int) {
        self.index = index
        self.slot = slot
    }

    /// The slot as one 7-bit value: the channel rack is 127.
    var slotByte: Int { slot < 0 ? FLStudioPlugin.channelRack : slot }

    init?(index: Int, slotByte: Int) {
        guard (0...127).contains(index) else { return nil }
        if slotByte == FLStudioPlugin.channelRack {
            self.init(index: index, slot: -1)
        } else {
            guard slotByte < FLStudioParameter.slots else { return nil }
            self.init(index: index, slot: slotByte)
        }
    }
}

/// One knob as the script reports it.
public struct FLPluginKnob: Equatable, Sendable {
    /// The plug-in's parameter number, 0-4095.
    var param: Int
    /// 0-16383 (14 bits); nil when FL Studio does not give it as 0...1 (a VST parameter not moved since the
    /// project was opened: measured on FL Studio 2026, it reports the plug-in's own units then).
    var value: Int?
    var name: String
    /// FL Studio's text for the value, such as "-3.0dB"; may be empty.
    var text: String
}

/// A plug-in the area offers to switch to.
public struct FLPluginChip: Equatable, Sendable {
    var target: FLPluginTarget
    var name: String
}

/// A place of the area on the page.
public enum FLPluginSlot: Hashable, Sendable {
    /// The plug-in's name; `active` while its window is in front in FL Studio.
    case header
    /// Knob 0-7; hidden when it has no parameter.
    case knob(Int)
    /// An empty knob: puts the last moved parameter there.
    case learn(Int)
    /// The last moved parameter, as a knob.
    case lastTouched
    /// "Put in slot n": the first empty knob, or the last one.
    case put
    /// A plug-in of the selected channel or mixer track.
    case chip(Int)
    case preset(next: Bool)
    /// The EQ page (FLStudioEQ.swift): the template's title, hidden when the plug-in has none; Pro-Q's gain scale
    /// and output level, shown only; a field of a band.
    case eqHeader, eqScale, eqOutput
    case eq(Int, FLEQField)
    /// Solo of the mixer track the EQ is on, so the spectrum (the whole FL Studio output) shows that track;
    /// hidden for the channel rack and Master.
    case eqSolo
    /// The plug-in's bypass and auto gain keys (FLEQGlobal).
    case eqBypass, eqAutoGain

    public static let all: [FLPluginSlot] = [.header, .lastTouched, .put, .preset(next: false), .preset(next: true)]
        + (0..<FLStudioPlugin.knobs).flatMap { [.knob($0), .learn($0)] }
        + (0..<FLStudioPlugin.maxChips).map { .chip($0) }
        + [.eqHeader, .eqScale, .eqOutput, .eqSolo, .eqBypass, .eqAutoGain] + FLEQField.slots

    var id: String {
        switch self {
        case .header: return "header"
        case .knob(let i): return "knob.\(i)"
        case .learn(let i): return "knob.\(i).learn"
        case .lastTouched: return "last"
        case .put: return "put"
        case .chip(let i): return "chip.\(i)"
        case .preset(let next): return next ? "preset.next" : "preset.previous"
        case .eqHeader: return "eq"
        case .eqScale: return "eq.scale"
        case .eqOutput: return "eq.output"
        case .eq(let b, let field): return "eq.\(b).\(field.id)"
        case .eqSolo: return "eq.solo"
        case .eqBypass: return "eq.bypass"
        case .eqAutoGain: return "eq.autoGain"
        }
    }

    var isFader: Bool {
        switch self {
        case .knob, .lastTouched, .eqScale, .eqOutput: return true
        case .eq(_, let field): return FLEQField.valued.contains(field)
        default: return false
        }
    }
}

public enum FLStudioPlugin {
    /// MIDI channel 11: FL Studio's mixer uses 12-16, Ableton Live 5-8 on its own port.
    static let channel = 11
    public static let knobs = 8
    /// The last moved parameter takes the place after the knobs in value messages.
    static let lastTouched = 8
    /// Value of knob i (8: the last moved parameter): the high 7 bits on `valueCC + i`, then the low 7 bits on
    /// `valueLowCC + i`; the script sets the value when the low part comes.
    static let valueCC = 20
    static let valueLowCC = 52
    /// Which parameter knob i is: high 7 bits, then low 7 bits; 127, 127 empties the knob.
    static let assignCC = 102
    static let assignLowCC = 110
    /// The plug-in, before every message above: index, then slot (127 = channel rack).
    static let targetCC = 118
    static let targetSlotCC = 119
    /// 127 the next preset, 0 the previous one.
    static let presetCC = 85
    /// The parameter a "last moved" value is for, high and low 7 bits: the script never takes it from its own state.
    static let lastParamCC = 86
    static let lastParamLowCC = 87
    static let channelRack = 127
    /// Parameter numbers FL Studio gives a plug-in (VSTs: 0-4095, then MIDI CCs FL Studio adds).
    static let maxParam = 4095
    static let none = 127 << 7 | 127
    static let maxValue = 16383
    public static let maxChips = 12
    static let maxNameBytes = 32
    static let maxTextBytes = 16
    /// Plug-ins whose knobs DeckHost keeps.
    static let maxSaved = 256

    static func cc(_ controller: Int, _ value: Int) -> OutputMessage {
        midiControlChange(channel: channel, controller, value)
    }

    static func targetMessages(_ target: FLPluginTarget) -> [OutputMessage] {
        [cc(targetCC, target.index), cc(targetSlotCC, target.slotByte)]
    }

    static func assignMessages(_ knob: Int, _ param: Int?) -> [OutputMessage] {
        let p = param.flatMap { (0...maxParam).contains($0) ? $0 : nil } ?? none
        return [cc(assignCC + knob, p >> 7), cc(assignLowCC + knob, p & 0x7F)]
    }

    /// 0...1 as 14 bits; anything else is clamped, not-a-number is 0.
    static func step(_ value: Double) -> Int {
        value.isFinite ? Int((min(max(value, 0), 1) * Double(maxValue)).rounded()) : 0
    }

    // MARK: From the script

    /// SysEx 8: index, slot, named parameter count (two 7-bit parts), flags (1 presets, 2 window in front),
    /// then the plug-in's name as hex digits. Index and slot 127, 127: no plug-in.
    static func header(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count >= 5 else { return nil }
        if d[0] == 127, d[1] == 127 { return .pluginHeader(nil) }
        guard let target = FLPluginTarget(index: d[0], slotByte: d[1]),
              let name = hexDecoded(ArraySlice(d.dropFirst(5).map(UInt8.init))) else { return nil }
        return .pluginHeader(FLPluginHeader(target: target, name: midiName(name[...], maxBytes: maxNameBytes),
                                            named: min(d[2] << 7 | d[3], maxParam + 1),
                                            hasPresets: d[4] & 1 != 0, focused: d[4] & 2 != 0))
    }

    /// SysEx 9: index, slot, knob (0-7, 8 the last moved), parameter (two parts; 127, 127 none), 1 if the value
    /// is known, value (two parts), then name and text as hex digits with a space between.
    static func knob(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count >= 8, let target = FLPluginTarget(index: d[0], slotByte: d[1]), d[2] <= lastTouched else {
            return nil
        }
        let param = d[3] << 7 | d[4]
        guard param != none else { return .pluginKnob(target, d[2], nil) }
        guard param <= maxParam else { return nil }
        let rest = d.dropFirst(8).map(UInt8.init)
        let parts = rest.split(separator: 0x20, maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = hexDecoded(parts.first ?? []), let text = hexDecoded(parts.count > 1 ? parts[1] : []) else {
            return nil
        }
        let value = d[5] == 1 ? min(d[6] << 7 | d[7], maxValue) : nil
        return .pluginKnob(target, d[2], FLPluginKnob(param: param, value: value,
                                                      name: midiName(name[...], maxBytes: maxNameBytes),
                                                      text: midiName(text[...], maxBytes: maxTextBytes)))
    }

    /// SysEx 12: how many plug-ins, then for one of them its place, index, slot and name as hex digits.
    static func chip(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard let count = d.first, count <= maxChips else { return nil }
        if d.count == 1 { return .pluginChips(count: count, place: 0, nil) }
        guard d.count >= 4, d[1] < count, let target = FLPluginTarget(index: d[2], slotByte: d[3]),
              let name = hexDecoded(ArraySlice(d.dropFirst(4).map(UInt8.init))) else { return nil }
        return .pluginChips(count: count, place: d[1],
                            FLPluginChip(target: target, name: midiName(name[...], maxBytes: maxNameBytes)))
    }
}

public struct FLPluginHeader: Equatable, Sendable {
    var target: FLPluginTarget
    var name: String
    /// Parameters with a name.
    var named: Int
    var hasPresets: Bool
    /// Its window is the one in front in FL Studio.
    var focused: Bool
}

/// The plug-in the area shows, as the script reported it or as it was moved from here.
public struct FLPluginState: Equatable, Sendable {
    var header: FLPluginHeader?
    var knobs: [Int: FLPluginKnob] = [:]
    var lastTouched: FLPluginKnob?
    var chips: [Int: FLPluginChip] = [:]
    var chipCount = 0
    /// When a knob (8: the last moved parameter) was last turned from here.
    var moved: [Int: Double] = [:]
    /// The EQ page, when the plug-in has a template (FLStudioEQ.swift).
    var eq: FLEQState?

    var target: FLPluginTarget? { header?.target }

    func knob(_ i: Int) -> FLPluginKnob? { i == FLStudioPlugin.lastTouched ? lastTouched : knobs[i] }

    /// Where "Put in slot" puts the last moved parameter: the first empty knob, or the last one.
    var putIndex: Int {
        (0..<FLStudioPlugin.knobs).first { knobs[$0] == nil } ?? FLStudioPlugin.knobs - 1
    }

    mutating func receive(_ header: FLPluginHeader?) {
        if header?.target != self.header?.target || header?.name != self.header?.name {
            knobs = [:]
            lastTouched = nil
            moved = [:]
            eq = nil
        }
        self.header = header
    }

    mutating func receive(_ target: FLPluginTarget, _ i: Int, _ knob: FLPluginKnob?, now: Double) {
        guard target == self.target else { return }
        var knob = knob
        // A value already on its way does not move a knob just turned here back.
        if let at = moved[i], now - at < FLStudioState.settle, let old = self.knob(i), old.param == knob?.param {
            knob?.value = old.value
        }
        if i == FLStudioPlugin.lastTouched { lastTouched = knob } else { knobs[i] = knob }
    }

    mutating func receive(chips count: Int, _ place: Int, _ chip: FLPluginChip?) {
        chipCount = count
        chips = chips.filter { $0.key < count }
        if let chip { chips[place] = chip }
    }
}

/// The knobs the user put on each plug-in, by the plug-in's name; DeckHost keeps them between launches.
public struct FLPluginKnobs: Codable, Equatable, Sendable {
    /// Eight parameter numbers per plug-in, nil for an empty knob.
    public var plugins: [String: [Int?]] = [:]

    public init() {}

    /// What a stored copy says, without names or numbers that do not fit.
    public init(checking stored: FLPluginKnobs) {
        for (name, params) in stored.plugins.prefix(FLStudioPlugin.maxSaved)
        where name.utf8.count <= FLStudioPlugin.maxNameBytes && !name.isEmpty {
            plugins[name] = (0..<FLStudioPlugin.knobs).map { i in
                params.indices.contains(i) ? params[i].flatMap { (0...FLStudioPlugin.maxParam).contains($0) ? $0 : nil }
                    : nil
            }
        }
    }
}

extension HostCore {
    /// State and behavior of a control of the Plugin area.
    func flStudioPluginControl(_ slot: FLPluginSlot, view: DynamicView = DynamicView()) -> DynamicControl {
        let enabled = supportedActions.contains(.midiCC) && flStudio.connected
        let plugin = flStudio.plugin
        guard let header = plugin.header else { return .hidden }
        switch slot {
        case .eqHeader, .eqScale, .eqOutput, .eq, .eqSolo, .eqBypass, .eqAutoGain:
            return flStudioEQControl(slot, view: view)
        default: break
        }
        func knob(_ i: Int) -> DynamicControl {
            guard let k = plugin.knob(i) else { return .hidden }
            return DynamicControl(
                state: ControlState(title: k.name, value: k.value.map { Double($0) / Double(FLStudioPlugin.maxValue) },
                                    enabled: enabled, subtitle: k.text),
                behavior: .flStudioPluginKnob(i, header.target, param: k.param))
        }
        switch slot {
        case .header:
            return DynamicControl(state: ControlState(title: header.name, enabled: enabled,
                                                      subtitle: "\(header.named)",
                                                      active: header.focused ? true : nil),
                                  behavior: .none)
        case .knob(let i): return knob(i)
        case .lastTouched: return knob(FLStudioPlugin.lastTouched)
        case .learn(let i):
            guard plugin.knobs[i] == nil else { return .hidden }
            return DynamicControl(state: ControlState(title: DynamicText.learn, enabled: enabled && plugin.lastTouched != nil),
                                  behavior: .flStudioPluginLearn(i, header.target))
        case .put:
            guard plugin.lastTouched != nil else { return .hidden }
            return DynamicControl(state: ControlState(title: "\(plugin.putIndex + 1)", enabled: enabled),
                                  behavior: .flStudioPluginLearn(plugin.putIndex, header.target))
        case .chip(let i):
            guard i < plugin.chipCount, let chip = plugin.chips[i] else { return .hidden }
            let where_ = chip.target.slot < 0 ? DynamicText.channelRack : "\(DynamicText.slot) \(chip.target.slot + 1)"
            return DynamicControl(state: ControlState(title: chip.name, enabled: enabled, subtitle: where_,
                                                      active: chip.target == header.target ? true : nil),
                                  behavior: .flStudioPluginTarget(chip.target))
        case .eqHeader, .eqScale, .eqOutput, .eq, .eqSolo, .eqBypass, .eqAutoGain: return .hidden
        case .preset(let next):
            guard header.hasPresets else { return .hidden }
            return DynamicControl(state: ControlState(title: next ? DynamicText.nextPreset : DynamicText.previousPreset,
                                                      enabled: enabled),
                                  behavior: .flStudioPluginPreset(header.target, next: next))
        }
    }

    /// A knob turned on the page: shown at once, sent if it is another step. Bound to the plug-in and parameter it
    /// had when the drag began.
    func setFLPlugin(_ i: Int, _ target: FLPluginTarget, param: Int, _ value: Double, now: Double) -> [OutputMessage] {
        guard flStudio.plugin.target == target, var knob = flStudio.plugin.knob(i), knob.param == param else {
            return []
        }
        let step = FLStudioPlugin.step(value)
        guard knob.value != step else { return [] }
        knob.value = step
        if i == FLStudioPlugin.lastTouched { flStudio.plugin.lastTouched = knob } else { flStudio.plugin.knobs[i] = knob }
        flStudio.plugin.moved[i] = now
        let bound = i == FLStudioPlugin.lastTouched
            ? [FLStudioPlugin.cc(FLStudioPlugin.lastParamCC, param >> 7), FLStudioPlugin.cc(FLStudioPlugin.lastParamLowCC, param & 0x7F)]
            : []
        return FLStudioPlugin.targetMessages(target) + bound
            + [FLStudioPlugin.cc(FLStudioPlugin.valueCC + i, step >> 7), FLStudioPlugin.cc(FLStudioPlugin.valueLowCC + i, step & 0x7F)]
    }

    /// Puts the last moved parameter on knob `i` and keeps it for this plug-in.
    func learnFLPlugin(_ i: Int, _ target: FLPluginTarget) -> [OutputMessage] {
        let plugin = flStudio.plugin
        guard plugin.target == target, let name = plugin.header?.name, !name.isEmpty,
              (0..<FLStudioPlugin.knobs).contains(i), let last = plugin.lastTouched else { return [] }
        var params = flPluginKnobs.plugins[name] ?? (0..<FLStudioPlugin.knobs).map { plugin.knobs[$0]?.param }
        params[i] = last.param
        if flPluginKnobs.plugins[name] == nil, flPluginKnobs.plugins.count >= FLStudioPlugin.maxSaved,
           let drop = flPluginKnobs.plugins.keys.sorted().first {
            flPluginKnobs.plugins[drop] = nil
        }
        flPluginKnobs.plugins[name] = params
        flPluginKnobsChanged = true
        flStudio.plugin.knobs[i] = last
        return FLStudioPlugin.targetMessages(target)
            + params.enumerated().flatMap { FLStudioPlugin.assignMessages($0.offset, $0.element) }
    }

    func selectFLPlugin(_ target: FLPluginTarget) -> [OutputMessage] {
        FLStudioPlugin.targetMessages(target)
    }

    func flPluginPreset(_ target: FLPluginTarget, next: Bool) -> [OutputMessage] {
        guard flStudio.plugin.target == target else { return [] }
        return FLStudioPlugin.targetMessages(target) + [FLStudioPlugin.cc(FLStudioPlugin.presetCC, next ? 127 : 0)]
    }

    /// The knobs kept for a plug-in FL Studio just reported, when it shows another plug-in than before (or
    /// started again).
    func applyFLPluginKnobs(_ header: FLPluginHeader?, previous: FLPluginHeader?) {
        guard let header, header.target != previous?.target || header.name != previous?.name,
              let params = flPluginKnobs.plugins[header.name] else { return }
        flPluginPending += FLStudioPlugin.targetMessages(header.target)
            + params.enumerated().flatMap { FLStudioPlugin.assignMessages($0.offset, $0.element) }
    }

    /// Messages for FL Studio that came from what it reported (kept knobs of a plug-in it just showed).
    public func takeFLPluginMessages() -> [OutputMessage] {
        defer { flPluginPending = [] }
        return flPluginPending
    }

    /// The kept knobs, once after each change, for DeckHost to store.
    public func takeFLPluginKnobsChange() -> FLPluginKnobs? {
        guard flPluginKnobsChanged else { return nil }
        flPluginKnobsChanged = false
        return flPluginKnobs
    }
}
