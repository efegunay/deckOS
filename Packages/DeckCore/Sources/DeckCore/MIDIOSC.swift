import Foundation

// MARK: - MIDI and OSC output (security.md 5.13, config.md "MIDI", "OSC")

/// A MIDI key, fader or rotary. Channel, note and controller come from the Mac's config; the
/// only number from the network is a fader or rotary value, turned into 0...127 here (K3).
public enum MIDIAction: Equatable, Sendable {
    /// Note on at `down`, note off at `up`/`cancel` (K7: never a stuck note).
    case note(channel: Int, note: Int, velocity: Int)
    /// Control change. Key: sends `value`, or with `toggle` flips between 127 and 0.
    case cc(channel: Int, controller: Int, value: Int?, toggle: Bool, step: Double?)
    case program(channel: Int, program: Int)

    public static let defaultVelocity = 100

    var isValid: Bool {
        let byte = 0...127
        switch self {
        case .note(let ch, let note, let velocity):
            return (1...16).contains(ch) && byte.contains(note) && (1...127).contains(velocity)
        case .cc(let ch, let controller, let value, _, let step):
            return (1...16).contains(ch) && byte.contains(controller) && (value.map(byte.contains) ?? true)
                && OutputState.isValidStep(step)
        case .program(let ch, let program):
            return (1...16).contains(ch) && byte.contains(program)
        }
    }
}

/// One fixed OSC argument from config.
public enum OSCArg: Equatable, Sendable, Codable {
    case int(Int32)
    case float(Float)
    case string(String)
    case bool(Bool)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        // Bool first so `true` is not 1; a whole number is `i`, any other number `f`.
        if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? c.decode(Int32.self) {
            self = .int(i)
        } else if let d = try? c.decode(Double.self), d.isFinite, abs(d) <= Double(Float.greatestFiniteMagnitude) {
            self = .float(Float(d))
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "OSC argument: number, string or bool")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .int(let i): try c.encode(i)
        case .float(let f): try c.encode(Double(f))
        case .string(let s): try c.encode(s)
        case .bool(let b): try c.encode(b)
        }
    }

    var isValid: Bool {
        guard case .string(let s) = self else { return true }
        // OSC strings end at NUL; no control characters at all (security.md 5.13).
        return s.utf8.count <= OSC.maxStringBytes
            && !s.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}

/// An `osc.send` key, fader or rotary (security.md 5.13).
public struct OSCAction: Equatable, Sendable {
    /// An IP address on this Mac or the local network, never a name (`OSC.isAllowedHost`).
    public var host: String
    public var port: Int
    public var address: String
    public var args: [OSCArg]
    /// Fader and rotary range for the one float they add.
    public var min: Double
    public var max: Double
    public var step: Double?
    /// Keys only: adds `true`/`false` in turn.
    public var toggle: Bool

    public init(host: String, port: Int, address: String, args: [OSCArg] = [], min: Double = 0, max: Double = 1,
                step: Double? = nil, toggle: Bool = false) {
        self.host = host
        self.port = port
        self.address = address
        self.args = args
        self.min = min
        self.max = max
        self.step = step
        self.toggle = toggle
    }

    var isValid: Bool {
        OSC.isAllowedHost(host) && (1024...65535).contains(port) && OSC.isValidAddress(address)
            && args.count <= OSC.maxArgs && args.allSatisfy(\.isValid)
            && min.isFinite && max.isFinite && min != max && OutputState.isValidStep(step)
            // Room for the one value a fader, rotary or toggle adds (1 KiB packet limit).
            && OSC.message(address: address, args: args + [.float(0)]) != nil
    }
}

extension Action {
    /// A MIDI CC or OSC action with `toggle: true`, which only a key can use.
    var togglesOnKey: Bool {
        switch self {
        case .midi(.cc(_, _, _, true, _)): return true
        case .osc(let o): return o.toggle
        default: return false
        }
    }
}

public enum OSC {
    public static let maxAddressBytes = 128
    public static let maxStringBytes = 128
    public static let maxArgs = 8
    public static let maxPacketBytes = 1024

    /// `/` and at least one more character, printable ASCII, none of OSC's pattern characters or space.
    public static func isValidAddress(_ address: String) -> Bool {
        let forbidden = Set("#*,?[]{} ".utf8)
        return address.hasPrefix("/") && (2...maxAddressBytes).contains(address.utf8.count)
            && address.utf8.allSatisfy { (0x21...0x7e).contains($0) && !forbidden.contains($0) }
    }

    /// Loopback, private IPv4, IPv4 link-local and IPv6 ULA; never VPN ranges, never names or
    /// zones (security.md 5.13), so an imported config cannot send packets to the internet.
    public static func isAllowedHost(_ host: String) -> Bool {
        guard !host.contains("%"), let address = InetAddress(host) else { return false }
        if SourceAddressFilter.tailscalePrefixes.contains(where: { $0.contains(address) }) { return false }
        return allowedPrefixes.contains { $0.contains(address) }
    }

    static let allowedPrefixes: [IPPrefix] = [
        "127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "::1/128", "fc00::/7",
    ].compactMap(IPPrefix.init)

    /// One OSC 1.0 message: padded address, type tags, big-endian arguments. Nil past 1 KiB.
    public static func message(address: String, args: [OSCArg]) -> Data? {
        var data = padded(Data(address.utf8))
        data.append(padded(Data(("," + args.map(tag).joined()).utf8)))
        for arg in args {
            switch arg {
            case .int(let i): withUnsafeBytes(of: i.bigEndian) { data.append(contentsOf: $0) }
            case .float(let f): withUnsafeBytes(of: f.bitPattern.bigEndian) { data.append(contentsOf: $0) }
            case .string(let s): data.append(padded(Data(s.utf8)))
            case .bool: break
            }
        }
        return data.count <= maxPacketBytes ? data : nil
    }

    private static func tag(_ arg: OSCArg) -> String {
        switch arg {
        case .int: return "i"
        case .float: return "f"
        case .string: return "s"
        case .bool(let b): return b ? "T" : "F"
        }
    }

    /// NUL-terminated, padded to a multiple of 4 bytes.
    private static func padded(_ d: Data) -> Data {
        var out = d
        out.append(0)
        while out.count % 4 != 0 { out.append(0) }
        return out
    }
}

/// What DeckHost sends for one input.
public enum OutputMessage: Equatable, Sendable {
    /// Raw MIDI bytes for the "deckOS" virtual source.
    case midi([UInt8])
    /// One UDP datagram.
    case osc(host: String, port: Int, packet: Data)
    /// One Mackie Control message (a channel message or a SysEx) for Logic Pro, on the "deckOS Logic" source
    /// (LogicPro.swift).
    case mcu([UInt8])
}

/// Values the host remembers per control for MIDI and OSC: CC values (rotary, fader, toggle),
/// OSC positions and toggles. Drives `value` and `active` on the iPad (protocol.md 7.6). Lives
/// in memory only; a new config drops controls that are gone, and a control whose action
/// changed starts again from nothing. Notes are kept per control, not per connection: with two
/// iPads holding the same note key, the first `up` ends it (never a stuck note, K7).
public struct OutputState: Equatable, Sendable {
    public private(set) var ccValues: [String: Int] = [:]
    public private(set) var oscValues: [String: Double] = [:]
    public private(set) var toggles: [String: Bool] = [:]
    /// Notes sounding now, by control, so `up`, `cancel` or a closed connection ends them.
    public private(set) var notes: [String: (channel: Int, note: Int)] = [:]
    /// The action each remembered value belongs to.
    private var sources: [String: Action] = [:]

    public init() {}

    public static func == (a: OutputState, b: OutputState) -> Bool {
        a.ccValues == b.ccValues && a.oscValues == b.oscValues && a.toggles == b.toggles && a.sources == b.sources
            && a.notes.mapValues { [$0.channel, $0.note] } == b.notes.mapValues { [$0.channel, $0.note] }
    }

    static func isValidStep(_ step: Double?) -> Bool {
        guard let step else { return true }
        return step.isFinite && step != 0 && abs(step) <= 1
    }

    /// The messages one input sends, updating the remembered values. Key `up`/`cancel` ends a
    /// held note; for every other action it sends nothing.
    public mutating func messages(for action: Action, controlID: String, event: InputEvent) -> [OutputMessage] {
        if sources[controlID] != action {
            ccValues[controlID] = nil
            oscValues[controlID] = nil
            toggles[controlID] = nil
            sources[controlID] = action
        }
        switch action {
        case .midi(let m): return midi(m, controlID: controlID, event: event)
        case .osc(let o): return osc(o, controlID: controlID, event: event)
        default: return []
        }
    }

    /// Ends a held note (K7). Nothing if none sounds for `controlID`.
    public mutating func release(controlID: String) -> [OutputMessage] {
        guard let n = notes.removeValue(forKey: controlID) else { return [] }
        return [.midi([0x80 | UInt8(n.channel - 1), UInt8(n.note), 0])]
    }

    private mutating func midi(_ m: MIDIAction, controlID: String, event: InputEvent) -> [OutputMessage] {
        switch (m, event) {
        case (.note(let ch, let note, let velocity), .key(.down)):
            let end = release(controlID: controlID)
            notes[controlID] = (ch, note)
            return end + [.midi([0x90 | UInt8(ch - 1), UInt8(note), UInt8(velocity)])]
        case (.note, .key(.up)), (.note, .key(.cancel)):
            return release(controlID: controlID)
        case (.program(let ch, let program), .key(.down)):
            return [.midi([0xC0 | UInt8(ch - 1), UInt8(program)])]
        case (.cc(let ch, let controller, let fixed, let toggle, let step), _):
            let current = ccValues[controlID] ?? 0
            let next: Int
            switch event {
            case .key(.down):
                if toggle {
                    next = current >= 64 ? 0 : 127
                } else if let fixed {
                    next = fixed
                } else if let step {
                    next = Self.clamp(current + Int((step * 127).rounded()))
                } else {
                    return []
                }
            case .fader(_, let value):
                next = Self.clamp(Int((Self.unit(value) * 127).rounded()))
            case .rotary(let delta):
                let perStep = step.map { Int(($0 * 127).rounded()) } ?? 1
                next = Self.clamp(current + delta * (perStep == 0 ? 1 : perStep))
            default:
                return []
            }
            ccValues[controlID] = next
            return [midiControlChange(channel: ch, controller, next)]
        default:
            return []
        }
    }

    private mutating func osc(_ o: OSCAction, controlID: String, event: InputEvent) -> [OutputMessage] {
        var args = o.args
        switch event {
        case .key(.down):
            if o.toggle {
                let on = !(toggles[controlID] ?? false)
                toggles[controlID] = on
                args.append(.bool(on))
            }
        case .fader(_, let value):
            let position = Self.unit(value)
            oscValues[controlID] = position
            args.append(.float(Float(o.min + (o.max - o.min) * position)))
        case .rotary(let delta):
            let position = Self.unit((oscValues[controlID] ?? 0) + Double(delta) * (o.step ?? 0.02))
            oscValues[controlID] = position
            args.append(.float(Float(o.min + (o.max - o.min) * position)))
        default:
            return []
        }
        guard let packet = OSC.message(address: o.address, args: args) else { return [] }
        return [.osc(host: o.host, port: o.port, packet: packet)]
    }

    /// What the control shows: a 0...1 value (faders, rotaries) and whether it is on.
    public func display(for action: Action, controlID: String) -> (value: Double?, active: Bool) {
        guard sources[controlID] == action else { return (nil, false) }
        switch action {
        case .midi(.cc(_, _, _, let toggle, _)):
            let v = ccValues[controlID]
            return (v.map { Double($0) / 127 }, toggle && (v ?? 0) >= 64)
        case .midi(.note):
            return (nil, notes[controlID] != nil)
        case .osc(let o):
            return (oscValues[controlID], o.toggle && toggles[controlID] == true)
        default:
            return (nil, false)
        }
    }

    /// Drops values of controls that are gone after a config reload; returns notes to end.
    public mutating func prune(keep ids: Set<String>) -> [OutputMessage] {
        let gone = notes.keys.filter { !ids.contains($0) }
        let ends = gone.flatMap { release(controlID: $0) }
        ccValues = ccValues.filter { ids.contains($0.key) }
        oscValues = oscValues.filter { ids.contains($0.key) }
        toggles = toggles.filter { ids.contains($0.key) }
        sources = sources.filter { ids.contains($0.key) }
        return ends
    }

    private static func clamp(_ v: Int) -> Int { Swift.min(127, Swift.max(0, v)) }

    private static func unit(_ v: Double) -> Double { v.isFinite ? Swift.min(1, Swift.max(0, v)) : 0 }
}

// MARK: Shared by the FL Studio and Ableton Live scripts

/// 0...1 as a 7-bit step; anything else is clamped, not-a-number is 0.
func midiStep(_ value: Double) -> Int {
    value.isFinite ? Int((min(max(value, 0), 1) * 127).rounded()) : 0
}

/// One control change on `channel` (1...16).
func midiControlChange(channel: Int, _ controller: Int, _ value: Int) -> OutputMessage {
    .midi([0xB0 | UInt8(channel - 1), UInt8(controller), UInt8(value)])
}

/// ASCII hex digits from a script's SysEx as bytes; nil if a digit is wrong or one is missing.
func hexDecoded(_ data: ArraySlice<UInt8>) -> [UInt8]? {
    let digits = data.map { Character(UnicodeScalar($0)).hexDigitValue }
    guard digits.count % 2 == 0, !digits.contains(nil) else { return nil }
    return stride(from: 0, to: digits.count, by: 2).map { UInt8(digits[$0]! << 4 | digits[$0 + 1]!) }
}

/// A track or device name from a script: untrusted, so capped and without control characters.
func midiName(_ bytes: ArraySlice<UInt8>, maxBytes: Int) -> String {
    // A name cut in the middle of a character ends with a replacement character: drop it.
    var text = String(decoding: bytes.prefix(maxBytes), as: UTF8.self)
    while text.last == "\u{FFFD}" { text.removeLast() }
    return String(String.UnicodeScalarView(text.unicodeScalars.filter {
        !$0.properties.generalCategory.isControlOrFormat
    })).trimmingCharacters(in: .whitespaces)
}
