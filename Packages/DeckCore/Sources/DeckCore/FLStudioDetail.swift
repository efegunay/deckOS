import Foundation

// The detail window of the FL Studio Mixer page (protocol.md 7.5, security.md 5.13): pan, stereo
// width, effects and sends of FL Studio's selected track. One value is two or three CCs on a channel
// of its own: the track first, so a value never lands on a track selected in the meantime.

/// A value of a mixer track that its strip does not show.
public enum FLStudioParameter: Hashable, Sendable {
    case pan, width
    /// Dry/wet level and on/off of the effect in a slot (from 0).
    case mix(Int), effect(Int)
    /// Level of the send to this track.
    case send(Int)

    static let channel = 12
    static let trackCC = 119
    /// The send's target track, before its level.
    static let targetCC = 118
    static let levelCC = 117
    static let panCC = 20
    static let widthCC = 21
    static let mixCC = 30
    static let effectCC = 60
    /// FL Studio has 10 effect slots on a track, newer versions up to 25.
    public static let slots = 25
    /// Sends shown for one track.
    public static let sends = 16
    /// A target track is one 7-bit value.
    static let maxTrack = 127

    /// The controller and what must be sent before it.
    func messages(track: Int, _ value: Int) -> [OutputMessage] {
        func cc(_ controller: Int, _ value: Int) -> OutputMessage {
            .midi([0xB0 | UInt8(Self.channel - 1), UInt8(controller), UInt8(value)])
        }
        let track = cc(Self.trackCC, track)
        switch self {
        case .pan: return [track, cc(Self.panCC, value)]
        case .width: return [track, cc(Self.widthCC, value)]
        case .mix(let slot): return [track, cc(Self.mixCC + slot, value)]
        case .effect(let slot): return [track, cc(Self.effectCC + slot, value)]
        case .send(let target): return [track, cc(Self.targetCC, target), cc(Self.levelCC, value)]
        }
    }

    /// The middle of pan and stereo width is the exact step 64, the ends are 1 and 127.
    static let centre = 64

    /// 0...1 from the page as a 7-bit step.
    func step(_ value: Double) -> Int {
        switch self {
        case .pan, .width:
            guard value.isFinite else { return Self.centre }
            let side: Double = min(max(value, 0), 1) * 2 - 1
            return Self.centre + Int((side * 63).rounded())
        case .mix, .effect, .send: return FLStudioMixer.step(value)
        }
    }

    func value(step: Int) -> Double {
        switch self {
        case .pan, .width:
            let side = Double(step - Self.centre) / 63
            return min(max((side + 1) / 2, 0), 1)
        case .send: return FLStudioMixer.value(step: step)
        case .mix, .effect: return Double(step) / 127
        }
    }
}

/// What FL Studio's script says about the selected track.
public struct FLStudioDetail: Equatable, Sendable {
    var track: Int
    /// Only effects and sends the track has are in here.
    var steps: [FLStudioParameter: Int] = [:]

    /// Effect slots in use, in order.
    var effects: [Int] {
        steps.keys.compactMap { if case .effect(let slot) = $0 { return slot } else { return nil } }.sorted()
    }

    /// Tracks this one is sent to, in order.
    var sends: [Int] {
        steps.keys.compactMap { if case .send(let target) = $0 { return target } else { return nil } }.sorted()
    }
}

/// A place on the page for one of those values.
public enum FLStudioDetailSlot: Hashable, Sendable {
    /// The track's volume, the same as on its strip.
    case volume
    case pan, width
    case mix(Int), effect(Int)
    /// The n-th send.
    case send(Int)

    public static let all: [FLStudioDetailSlot] = [.volume, .pan, .width]
        + (0..<FLStudioParameter.slots).flatMap { [.effect($0), .mix($0)] }
        + (0..<FLStudioParameter.sends).map { .send($0) }

    var id: String {
        switch self {
        case .volume: return "volume"
        case .pan: return "pan"
        case .width: return "width"
        case .effect(let i): return "effect.\(i)"
        case .mix(let i): return "effect.\(i).mix"
        case .send(let i): return "send.\(i)"
        }
    }

    /// On and off; the others are faders.
    var isKey: Bool {
        if case .effect = self { return true }
        return false
    }
}

extension FLStudioFeedback {
    /// SysEx 5: the track, pan, width, then slot, on and mix of every effect.
    static func detail(_ data: ArraySlice<UInt8>) -> Event? {
        let d = data.map(Int.init)
        guard d.count >= 3, d[0] <= FLStudioMixer.tracks, (d.count - 3) % 3 == 0 else { return nil }
        var steps: [FLStudioParameter: Int] = [.pan: max(1, d[1]), .width: max(1, d[2])]
        for i in stride(from: 3, to: d.count, by: 3) {
            guard d[i] < FLStudioParameter.slots else { return nil }
            steps[.effect(d[i])] = d[i + 1] > 0 ? 127 : 0
            steps[.mix(d[i])] = d[i + 2]
        }
        return .detail(FLStudioDetail(track: d[0], steps: steps))
    }

    /// SysEx 7: the track, then target and level of every send.
    static func sends(_ data: ArraySlice<UInt8>) -> Event? {
        let d = data.map(Int.init)
        guard d.count >= 1, d[0] <= FLStudioMixer.tracks, (d.count - 1) % 2 == 0,
              d.count <= 1 + 2 * FLStudioParameter.sends else { return nil }
        var levels: [Int: Int] = [:]
        for i in stride(from: 1, to: d.count, by: 2) { levels[d[i]] = d[i + 1] }
        return .sends(track: d[0], levels)
    }
}

extension FLStudioState {
    /// The detail of the selected track; nil until FL Studio has answered for it.
    var selectedDetail: FLStudioDetail? {
        guard connected, let detail, detail.track == selected else { return nil }
        return detail
    }

    /// Takes a report, except values just moved from here: it was already on its way.
    mutating func receive(_ new: FLStudioDetail, now: Double) {
        var steps = new.steps
        if detail?.track == new.track {
            for (parameter, step) in detail?.steps ?? [:] {
                if case .send = parameter { steps[parameter] = step }  // a message of their own
                else if steps[parameter] != nil, isSettling(parameter, now) { steps[parameter] = step }
            }
        } else {
            movedDetail = [:]
            effectNames = [:]
        }
        detail = FLStudioDetail(track: new.track, steps: steps)
    }

    mutating func receive(sends: [Int: Int], track: Int, now: Double) {
        guard var d = detail, d.track == track else { return }
        for target in d.sends where sends[target] == nil { d.steps[.send(target)] = nil }
        for (target, level) in sends where d.steps[.send(target)] == nil || !isSettling(.send(target), now) {
            d.steps[.send(target)] = level
        }
        detail = d
    }

    private func isSettling(_ parameter: FLStudioParameter, _ now: Double) -> Bool {
        movedDetail[parameter].map { now - $0 < Self.settle } ?? false
    }
}

extension HostCore {
    /// State and behavior of a control of the detail window; hidden when the track has no such
    /// effect or send.
    func flStudioDetailControl(_ slot: FLStudioDetailSlot) -> DynamicControl {
        let enabled = supportedActions.contains(.midiCC)
        let track = flStudio.selected
        if slot == .volume {
            return DynamicControl(
                state: ControlState(title: flStudio.title(track), value: flStudio.volume(track), enabled: enabled),
                behavior: .flStudioVolume(track))
        }
        let parameter: FLStudioParameter?, title: String
        var color: UInt32?
        let detail = flStudio.selectedDetail
        switch slot {
        case .volume, .pan: (parameter, title) = (.pan, DynamicText.pan)
        case .width: (parameter, title) = (.width, DynamicText.stereoWidth)
        case .effect(let i): (parameter, title) = (.effect(i), flStudio.effectNames[i] ?? "")
        case .mix(let i): (parameter, title) = (.mix(i), flStudio.effectNames[i] ?? "")
        case .send(let i):
            let sends = detail?.sends ?? []
            let target = sends.indices.contains(i) ? sends[i] : nil
            (parameter, title) = (target.map { .send($0) }, target.map(flStudio.title) ?? "")
            color = target.flatMap { flStudio.colors[$0] }
        }
        guard let parameter, let step = detail?.steps[parameter] else {
            return DynamicControl(state: ControlState(enabled: false, hidden: true), behavior: .none)
        }
        return DynamicControl(
            state: ControlState(title: title, value: slot.isKey ? nil : parameter.value(step: step), enabled: enabled,
                                active: slot.isKey && step > 0 ? true : nil, color: color),
            behavior: .flStudioParameter(parameter, track))
    }

    /// The new value is shown at once and sent if it is another step.
    func setFLStudio(_ parameter: FLStudioParameter, _ track: Int, _ value: Double, now: Double) -> [OutputMessage] {
        let step = parameter.step(value)
        guard let old = flStudio.detail, old.track == track, let shown = old.steps[parameter], shown != step else { return [] }
        flStudio.detail?.steps[parameter] = step
        flStudio.movedDetail[parameter] = now
        return parameter.messages(track: track, step)
    }

    func toggleFLStudio(_ parameter: FLStudioParameter, _ track: Int, now: Double) -> [OutputMessage] {
        let on = flStudio.detail?.steps[parameter] ?? 0 > 0
        return setFLStudio(parameter, track, on ? 0 : 1, now: now)
    }
}
