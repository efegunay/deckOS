import Foundation

public enum ControlKind: String, Codable, Sendable {
    case key, fader, rotary
}

public enum KeyEvent: String, Codable, Sendable {
    case down, up, cancel
}

public enum FaderPhase: String, Codable, Sendable {
    case begin, change, end
}

/// The raw input a remote reports for one control (protocol.md 6). The remote never says what
/// the control does (security.md K1).
public enum InputEvent: Equatable, Sendable {
    case key(KeyEvent)
    case fader(phase: FaderPhase, value: Double)
    case rotary(delta: Int)

    public var kind: ControlKind {
        switch self {
        case .key: return .key
        case .fader: return .fader
        case .rotary: return .rotary
        }
    }

    /// `up`, `cancel` and fader `end` finish an interaction. They are never dropped by rate
    /// limits and are not subject to the `layoutRevision` check (protocol.md 6.4, security.md K7).
    public var isFinishing: Bool {
        switch self {
        case .key(.up), .key(.cancel), .fader(.end, _): return true
        default: return false
        }
    }
}

public struct InputBody: Equatable, Sendable {
    public var layoutRevision: Int
    public var controlID: String
    public var event: InputEvent
    /// Remote monotonic clock, seconds. Only for timing between events of one control.
    public var t: Double
    /// A button inside a Now Playing card (protocol.md 6.1); keys only.
    public var part: MediaPart?
    /// How hard a pad was struck, 0...1 (protocol.md 6.1); key `down` only.
    public var velocity: Double?

    public init(layoutRevision: Int, controlID: String, event: InputEvent, t: Double,
                part: MediaPart? = nil, velocity: Double? = nil) {
        self.layoutRevision = layoutRevision
        self.controlID = controlID
        self.event = event
        self.t = t
        self.part = part
        self.velocity = velocity
    }

    public var kind: ControlKind { event.kind }
}

extension InputBody: Codable {
    private enum CodingKeys: String, CodingKey {
        case layoutRevision, controlID, kind, event, phase, value, delta, t, part, velocity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layoutRevision = try c.decode(Int.self, forKey: .layoutRevision)
        controlID = try c.decode(String.self, forKey: .controlID)
        t = try c.decode(Double.self, forKey: .t)
        // An unknown `part` fails decoding: `bad_message` (protocol.md 6.1).
        part = try c.decodeIfPresent(MediaPart.self, forKey: .part)
        switch try c.decode(ControlKind.self, forKey: .kind) {
        case .key:
            event = .key(try c.decode(KeyEvent.self, forKey: .event))
        case .fader:
            event = .fader(phase: try c.decode(FaderPhase.self, forKey: .phase),
                           value: try c.decode(Double.self, forKey: .value))
        case .rotary:
            event = .rotary(delta: try c.decode(Int.self, forKey: .delta))
        }
        if part != nil, kind != .key {
            throw DecodingError.dataCorruptedError(forKey: .part, in: c, debugDescription: "part is for keys only")
        }
        velocity = try c.decodeIfPresent(Double.self, forKey: .velocity)
        if velocity != nil, event != .key(.down) {
            throw DecodingError.dataCorruptedError(forKey: .velocity, in: c, debugDescription: "velocity is for key down only")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(layoutRevision, forKey: .layoutRevision)
        try c.encode(controlID, forKey: .controlID)
        try c.encode(kind, forKey: .kind)
        try c.encode(t, forKey: .t)
        try c.encodeIfPresent(part, forKey: .part)
        try c.encodeIfPresent(velocity, forKey: .velocity)
        switch event {
        case .key(let e):
            try c.encode(e, forKey: .event)
        case .fader(let phase, let value):
            try c.encode(phase, forKey: .phase)
            try c.encode(value, forKey: .value)
        case .rotary(let delta):
            try c.encode(delta, forKey: .delta)
        }
    }
}

public enum InputValidationError: Error, Equatable, Sendable {
    case unknownControl
    case kindMismatch(expected: ControlKind, got: ControlKind)
    case valueOutOfRange
    case staleLayout

    public var code: ErrorCode {
        switch self {
        case .unknownControl: return .unknownControl
        case .kindMismatch, .valueOutOfRange: return .badMessage
        case .staleLayout: return .staleLayout
        }
    }
}

extension InputBody {
    /// Host-side checks that need no connection state (protocol.md 6, security.md K1):
    /// known control, matching kind, finite and in-range values, current layout revision for
    /// starting events. Rate limits and the pressed-control registry live in the host.
    ///
    /// - Parameter controlKinds: kind of every control in the host's current layout, by ID.
    public func validate(currentLayoutRevision: Int,
                         controlKinds: [String: ControlKind]) throws {
        guard t.isFinite else { throw InputValidationError.valueOutOfRange }
        switch event {
        case .fader(_, let value):
            guard value.isFinite, Limits.faderRange.contains(value) else {
                throw InputValidationError.valueOutOfRange
            }
        case .rotary(let delta):
            guard Limits.rotaryDeltaRange.contains(delta) else {
                throw InputValidationError.valueOutOfRange
            }
        case .key:
            if let velocity, !(velocity.isFinite && (0...1).contains(velocity)) {
                throw InputValidationError.valueOutOfRange
            }
        }
        // Finishing events are handled from the host's own pressed/dragging record,
        // whatever the layout revision (protocol.md 6.4).
        if event.isFinishing { return }
        guard layoutRevision == currentLayoutRevision else { throw InputValidationError.staleLayout }
        guard let expected = controlKinds[controlID] else { throw InputValidationError.unknownControl }
        guard expected == kind else {
            throw InputValidationError.kindMismatch(expected: expected, got: kind)
        }
    }
}
