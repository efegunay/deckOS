import Foundation

// The detail window of the Ableton Live Mixer page (protocol.md 7.5, security.md 5.13): pan, sends and devices
// of Live's selected track. A value is two CCs on a channel of Live's own: the track first, so a value never
// lands on a track selected in the meantime.

/// A value of a track that its strip does not show.
public enum AbletonParameter: Hashable, Sendable {
    case pan
    /// Level of the send to return track A, B... (from 0).
    case send(Int)
    /// On/off of the device in this place of the track's chain (from 0).
    case device(Int)

    /// The solo channel: its controllers 20-84 are the tracks, these are above them.
    static let channel = 6
    static let trackCC = 119
    static let panCC = 85
    static let sendCC = 86
    static let deviceCC = 100
    /// Live has at most 12 return tracks (A-L).
    public static let sends = 12
    /// Devices shown for one track.
    public static let devices = 16
    /// The middle of pan is the exact step 64, the ends are 1 and 127.
    static let centre = 64

    var controller: Int {
        switch self {
        case .pan: return Self.panCC
        case .send(let i): return Self.sendCC + i
        case .device(let i): return Self.deviceCC + i
        }
    }

    /// 0...1 from the page as a 7-bit step.
    func step(_ value: Double) -> Int {
        let value = value.isFinite ? min(max(value, 0), 1) : (self == .pan ? 0.5 : 0)
        switch self {
        case .pan: return Self.centre + Int(((value * 2 - 1) * 63).rounded())
        case .send: return Int((value * 127).rounded())
        case .device: return value >= 0.5 ? 127 : 0
        }
    }

    func value(step: Int) -> Double {
        switch self {
        case .pan: return min(max((Double(step - Self.centre) / 63 + 1) / 2, 0), 1)
        case .send, .device: return min(max(Double(step) / 127, 0), 1)
        }
    }

    func messages(track: Int, _ step: Int) -> [OutputMessage] {
        let status = 0xB0 | UInt8(Self.channel - 1)
        return [.midi([status, UInt8(Self.trackCC), UInt8(track)]),
                .midi([status, UInt8(controller), UInt8(min(max(step, 0), 127))])]
    }
}

/// What Live's script says about the selected track.
public struct AbletonDetail: Equatable, Sendable {
    var track: Int
    var pan: Int
    var panText = ""
    /// How many sends and devices the track has (at most `AbletonParameter.sends` / `.devices`).
    var sendCount = 0
    var deviceCount = 0
    var sendSteps: [Int: Int] = [:]
    var sendTexts: [Int: String] = [:]
    var deviceNames: [Int: String] = [:]
    var devicesOn: [Int: Bool] = [:]
    /// When a value was last moved from here: a report already on its way must not move it back.
    var moved: [AbletonParameter: Double] = [:]

    func step(_ parameter: AbletonParameter) -> Int? {
        switch parameter {
        case .pan: return pan
        case .send(let i): return i < sendCount ? sendSteps[i] : nil
        case .device(let i): return i < deviceCount ? devicesOn[i].map { $0 ? 127 : 0 } : nil
        }
    }
}

/// A place on the page for one of those values.
public enum AbletonDetailSlot: Hashable, Sendable {
    /// The track's volume, the same as on its strip.
    case volume
    case pan
    case send(Int)
    case device(Int)

    public static let all: [AbletonDetailSlot] = [.volume, .pan]
        + (0..<AbletonParameter.sends).map { .send($0) } + (0..<AbletonParameter.devices).map { .device($0) }

    var id: String {
        switch self {
        case .volume: return "volume"
        case .pan: return "pan"
        case .send(let i): return "send.\(i)"
        case .device(let i): return "device.\(i)"
        }
    }

    /// On and off; the others are faders.
    var isKey: Bool {
        if case .device = self { return true }
        return false
    }
}

extension AbletonFeedback {
    /// 12, track, pan step, sends, devices, pan text; 13, track, send, step, its text; 14, return track, RGB and
    /// name as hex digits; 15, track, device, on, name as hex digits.
    static func detailMessage(_ kind: UInt8, _ body: [UInt8]) -> Event? {
        switch kind {
        case 12:
            guard body.count >= 4, body.count <= 4 + maxText, Int(body[0]) <= AbletonLive.tracks,
                  Int(body[2]) <= AbletonParameter.sends, Int(body[3]) <= AbletonParameter.devices else { return nil }
            return .detail(track: Int(body[0]), pan: max(1, Int(body[1])), sends: Int(body[2]),
                           devices: Int(body[3]), panText: text(body.dropFirst(4)))
        case 13:
            guard body.count >= 3, body.count <= 3 + maxText, Int(body[0]) <= AbletonLive.tracks,
                  Int(body[1]) < AbletonParameter.sends else { return nil }
            return .send(track: Int(body[0]), Int(body[1]), step: Int(body[2]), text: text(body.dropFirst(3)))
        case 14:
            guard body.count >= 1, Int(body[0]) < AbletonParameter.sends, let bytes = hex(body.dropFirst()),
                  bytes.count >= 3 else { return nil }
            return .returnTrack(Int(body[0]), name: name(bytes.dropFirst(3)), color: color(bytes))
        case 15:
            guard body.count >= 3, Int(body[0]) <= AbletonLive.tracks, Int(body[1]) < AbletonParameter.devices,
                  let bytes = hex(body.dropFirst(3)) else { return nil }
            return .device(track: Int(body[0]), Int(body[1]), on: body[2] & 1 != 0, name: name(bytes[...]))
        default:
            return nil
        }
    }
}

extension HostCore {
    /// Takes a detail report; values only for the track it names and inside the counts it gave.
    func applyAbletonDetail(_ event: AbletonFeedback.Event, to state: inout AbletonState, now: Double) {
        func settled(_ p: AbletonParameter) -> Bool {
            state.detail?.moved[p].map { now - $0 >= AbletonState.settle } ?? true
        }
        switch event {
        case .detail(let track, let pan, let sends, let devices, let panText):
            // Only the selected track's report replaces the detail (security.md 5.13); Live sends the
            // transport with the new selection before the detail in the same update.
            guard track == state.selected else { return }
            var d = state.detail?.track == track ? state.detail! : AbletonDetail(track: track, pan: pan)
            if settled(.pan) || d.track != state.detail?.track {
                d.pan = pan
                d.panText = panText
            }
            d.sendCount = sends
            d.deviceCount = devices
            d.sendSteps = d.sendSteps.filter { $0.key < sends }
            d.sendTexts = d.sendTexts.filter { $0.key < sends }
            d.deviceNames = d.deviceNames.filter { $0.key < devices }
            d.devicesOn = d.devicesOn.filter { $0.key < devices }
            state.detail = d
        case .send(let track, let i, let step, let text):
            guard var d = state.detail, d.track == track, i < d.sendCount else { return }
            if settled(.send(i)) || d.sendSteps[i] == nil { d.sendSteps[i] = min(step, 127) }
            d.sendTexts[i] = text
            state.detail = d
        case .device(let track, let i, let on, let name):
            guard var d = state.detail, d.track == track, i < d.deviceCount else { return }
            if settled(.device(i)) || d.devicesOn[i] == nil { d.devicesOn[i] = on }
            d.deviceNames[i] = name
            state.detail = d
        case .returnTrack(let i, let name, let color):
            state.returnNames[i] = name
            state.returnColors[i] = color
        default:
            break
        }
    }

    /// The detail of the track the page shows as selected; nil until Live has answered for it.
    var abletonSelectedDetail: AbletonDetail? {
        guard ableton.connected, let d = ableton.detail, d.track == ableton.selected else { return nil }
        return d
    }

    /// State and behavior of a control of the detail window; hidden when the track has no such send or device.
    func abletonDetailControl(_ slot: AbletonDetailSlot) -> DynamicControl {
        let enabled = supportedActions.contains(.midiCC)
        let track = ableton.selected
        let hidden = DynamicControl(state: ControlState(enabled: false, hidden: true), behavior: .none)
        if slot == .volume {
            return DynamicControl(
                state: ControlState(title: ableton.title(track), value: ableton.volume(track), enabled: enabled,
                                    subtitle: ableton.volumeText[track]),
                behavior: .abletonVolume(track))
        }
        guard let detail = abletonSelectedDetail else { return hidden }
        let parameter: AbletonParameter, title: String, subtitle: String?
        var color: UInt32?
        switch slot {
        case .volume, .pan: (parameter, title, subtitle) = (.pan, DynamicText.pan, detail.panText)
        case .send(let i):
            let letter = String(UnicodeScalar(UInt8(65 + i)))
            let name = ableton.returnNames[i].flatMap { $0.isEmpty ? nil : $0 } ?? letter
            (parameter, title, subtitle) = (.send(i), name, detail.sendTexts[i])
            color = ableton.returnColors[i]
        case .device(let i):
            (parameter, title, subtitle) = (.device(i), detail.deviceNames[i] ?? "", nil)
        }
        guard let step = detail.step(parameter) else { return hidden }
        return DynamicControl(
            state: ControlState(title: title, value: slot.isKey ? nil : parameter.value(step: step), enabled: enabled,
                                subtitle: subtitle, active: slot.isKey && step > 0 ? true : nil, color: color),
            behavior: .abletonParameter(parameter, track))
    }

    /// The new value is shown at once and sent if it is another step.
    func setAbleton(_ parameter: AbletonParameter, _ track: Int, _ value: Double, now: Double) -> [OutputMessage] {
        let step = parameter.step(value)
        guard var d = ableton.detail, d.track == track, let shown = d.step(parameter), shown != step else { return [] }
        switch parameter {
        case .pan: d.pan = step
        case .send(let i): d.sendSteps[i] = step
        case .device(let i): d.devicesOn[i] = step > 0
        }
        d.moved[parameter] = now
        ableton.detail = d
        return parameter.messages(track: track, step)
    }

    func toggleAbleton(_ parameter: AbletonParameter, _ track: Int, now: Double) -> [OutputMessage] {
        let on = ableton.detail.flatMap { $0.track == track ? $0.step(parameter) : nil } ?? 0 > 0
        return setAbleton(parameter, track, on ? 0 : 1, now: now)
    }
}
