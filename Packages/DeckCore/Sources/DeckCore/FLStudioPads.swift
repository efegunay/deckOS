import Foundation

// The Pads area of the FL Studio page (protocol.md 7.5, security.md 5.13): sixteen pads at a time that play the
// channel rack's channels (one pad per channel, at its root note), or the selected channel's FPC pads. Touch down
// plays, lifting the finger ends the note; a dropped connection ends it too (K7).
// deckOS -> FL Studio: on MIDI channel 10, the channel first (a CC), then a note on or off; the script plays it
// on that channel with `channels.midiNoteOn`, which FL Studio records like a keyboard. FL Studio -> deckOS: names,
// colours and notes as short SysEx messages, untrusted: they only change what the pads show. The iPad sends a pad
// and a velocity; which channel and note a pad plays, DeckHost decides (security.md K1).

/// Where the pads come from.
public enum FLPadSource: Int, Equatable, Sendable {
    /// Pad n plays channel n of the channel rack at `FLStudioPads.rackNote`.
    case rack = 0
    /// The selected channel is an FPC: pad n plays FPC pad n's note on that channel.
    case fpc = 1
}

/// One pad as the script reports it.
public struct FLPad: Equatable, Sendable {
    /// The channel it plays (global index), 0-127.
    var channel: Int
    var note: Int
    var name: String
    var color: UInt32
}

/// The note a pad plays in FL Studio, for counting the connections that hold it (K7).
struct FLPadNote: Hashable, Sendable {
    var channel: Int
    var note: Int
    init(_ pad: FLPad) { channel = pad.channel; note = pad.note }
}

/// The pads FL Studio reported.
public struct FLPadState: Equatable, Sendable {
    var source = FLPadSource.rack
    /// The FPC's channel, for `.fpc`.
    var fpcChannel: Int?
    /// Pads FL Studio has: channels in the rack, or the FPC's pads (at most `FLStudioPads.maxPads`).
    var count = 0
    var pads: [Int: FLPad] = [:]

    var bankCount: Int { max(1, min(FLStudioPads.banks, (count + FLStudioPads.perBank - 1) / FLStudioPads.perBank)) }

    mutating func receive(source: FLPadSource, fpcChannel: Int?, count: Int) {
        if source != self.source || fpcChannel != self.fpcChannel { pads = [:] }
        self.source = source
        self.fpcChannel = fpcChannel
        self.count = count
        pads = pads.filter { $0.key < count }
    }

    mutating func receive(source: FLPadSource, place: Int, _ pad: FLPad) {
        guard source == self.source, place < count else { return }
        pads[place] = pad
    }
}

/// A place of the area on the page: pad 0-15 of the bank shown (0 bottom left, as on hardware), or a bank key.
public enum FLPadSlot: Hashable, Sendable {
    case pad(Int)
    case bank(Int)

    public static let all: [FLPadSlot] = (0..<FLStudioPads.perBank).map { .pad($0) }
        + (0..<FLStudioPads.banks).map { .bank($0) }

    var id: String {
        switch self {
        case .pad(let i): return "pad.\(i)"
        case .bank(let b): return "padBank.\(b)"
        }
    }
}

public enum FLStudioPads {
    /// MIDI channel 10: FL Studio's mixer uses 11-16; 1-9 stay free for the user's own keys.
    static let channel = 10
    /// The channel the next note is for (global index, 0-127).
    static let targetCC = 118
    /// DeckHost sends 127 here every `leaseInterval` seconds while a connection shows the FL Studio page; the script
    /// reads the pads' names and colours only while the last one is at most `leaseSeconds` old (no cost otherwise).
    static let leaseCC = 117
    static let leaseSeconds = 4
    public static let leaseInterval = 2
    /// The note a channel rack pad plays: C5, the root note of FL Studio's Sampler.
    static let rackNote = 60
    public static let perBank = 16
    public static let banks = 4
    static let maxPads = perBank * banks
    static let maxNameBytes = 32
    /// Velocity when the remote sends none ("Fixed" on the iPad).
    static let defaultVelocity = 100

    /// 0...1 to MIDI velocity 1-127; nil is `defaultVelocity`. Never 0, which would be a note off.
    static func velocity(_ value: Double?) -> Int {
        guard let value, value.isFinite else { return defaultVelocity }
        return 1 + Int((min(max(value, 0), 1) * 126).rounded())
    }

    /// Asks the script for the pads' names and colours for the next `leaseSeconds`.
    public static var leaseMessages: [OutputMessage] { [midiControlChange(channel: channel, leaseCC, 127)] }

    static func noteOn(_ pad: FLPad, velocity: Int) -> [OutputMessage] {
        [midiControlChange(channel: channel, targetCC, pad.channel),
         .midi([0x90 | UInt8(channel - 1), UInt8(pad.note & 0x7F), UInt8(min(max(velocity, 1), 127))])]
    }

    /// The channel again, so the note ends where it started even if a pad was played on another one since.
    static func noteOff(_ pad: FLPad) -> [OutputMessage] {
        [midiControlChange(channel: channel, targetCC, pad.channel),
         .midi([0x80 | UInt8(channel - 1), UInt8(pad.note & 0x7F), 0])]
    }

    // MARK: From the script

    /// SysEx 15: source (0 rack, 1 FPC), the FPC's channel (127 none), how many pads.
    static func header(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count == 3, let source = FLPadSource(rawValue: d[0]), d[2] <= maxPads else { return nil }
        let fpc = d[1] == 127 ? nil : d[1]
        guard (source == .fpc) == (fpc != nil) else { return nil }
        return .padHeader(source, fpcChannel: fpc, count: d[2])
    }

    /// SysEx 16: source, place, channel, note, then RGB as six hex digits and the name as hex digits.
    static func pad(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count >= 10, let source = FLPadSource(rawValue: d[0]), d[1] < maxPads, d[2] < 127,
              let bytes = hexDecoded(ArraySlice(d.dropFirst(4).map(UInt8.init))), bytes.count >= 3 else { return nil }
        let color = bytes.prefix(3).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return .pad(source, place: d[1], FLPad(channel: d[2], note: d[3], name: midiName(bytes.dropFirst(3), maxBytes: maxNameBytes),
                                               color: color))
    }
}

extension HostCore {
    /// The pad a slot shows in this view, if FL Studio reported one there.
    func flStudioPad(_ i: Int, view: DynamicView) -> FLPad? {
        let pads = flStudio.pads
        let place = (view.flStudioPadBank % pads.bankCount) * FLStudioPads.perBank + i
        guard flStudio.connected, place < pads.count else { return nil }
        return pads.pads[place]
    }

    /// State and behavior of a control of the Pads area.
    func flStudioPadControl(_ slot: FLPadSlot, view: DynamicView) -> DynamicControl {
        let enabled = supportedActions.contains(.midiNote) && flStudio.connected
        let pads = flStudio.pads
        switch slot {
        case .pad(let i):
            guard let pad = flStudioPad(i, view: view) else { return .hidden }
            let place = (view.flStudioPadBank % pads.bankCount) * FLStudioPads.perBank + i
            // FPC gives no pad names; a channel without a name is unusual but possible.
            let title = pad.name.isEmpty ? "Pad \(place + 1)" : pad.name
            let subtitle = pads.source == .fpc ? noteName(pad.note) : "\(pad.channel + 1)"
            return DynamicControl(state: ControlState(title: title, enabled: enabled, subtitle: subtitle, color: pad.color),
                                  behavior: .flStudioPad(pad))
        case .bank(let b):
            guard flStudio.connected, pads.bankCount > 1, b < pads.bankCount else { return .hidden }
            let shown = view.flStudioPadBank % pads.bankCount == b
            let title = ["A", "B", "C", "D"][b]
            return DynamicControl(state: ControlState(title: title, enabled: true,
                                                      subtitle: pads.source == .fpc ? "FPC" : DynamicText.channelRack,
                                                      active: shown ? true : nil),
                                  behavior: .flStudioPadBank(b))
        }
    }

    /// One connection lets go of a pad: its note-off, or nothing while another connection still holds
    /// the same note (K7, like `releaseOutput` for MIDI keys).
    func releaseFLPad(_ pad: FLPad) -> [OutputMessage] {
        let key = FLPadNote(pad)
        let left = (flPadHolders[key] ?? 1) - 1
        flPadHolders[key] = left > 0 ? left : nil
        return left > 0 ? [] : FLStudioPads.noteOff(pad)
    }

    /// Note-offs of pads that were held on a connection that closed (K7); DeckHost sends them as it ends.
    public func takeFLPadOutput() -> [OutputMessage] {
        defer { flPadOutput = [] }
        return flPadOutput
    }

    /// FL Studio's name of a note: C5 is 60.
    private func noteName(_ note: Int) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        return "\(names[note % 12])\(note / 12)"
    }
}
