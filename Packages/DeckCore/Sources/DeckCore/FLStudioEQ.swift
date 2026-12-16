import Foundation

// The EQ curve page of the FL Studio Plugin area (protocol.md 7.5, security.md 5.13): a fixed template for an
// equalizer plug-in, matched by the plug-in's name and its parameters' names (never their numbers). The script
// reads each band's fields by name and reports them 0...1; deckOS draws the curve from them. The iPad sends a
// band number, a field number and a 0...1 value; which parameter that is, the script decides from the template
// (K1). Reports from FL Studio are untrusted like the mixer's: they only change what the page shows.

/// A field of an EQ band, in the order the wire uses (CC `FLStudioEQ.fieldCC`).
public enum FLEQField: Int, CaseIterable, Hashable, Sendable {
    case used, enabled, frequency, gain, q, shape, slope, stereo

    var id: String {
        switch self {
        case .used: return "used"
        case .enabled: return "on"
        case .frequency: return "freq"
        case .gain: return "gain"
        case .q: return "q"
        case .shape: return "shape"
        case .slope: return "slope"
        case .stereo: return "stereo"
        }
    }

    /// The fields reported as values after a band's flags (SysEx 13), and set from the iPad as values.
    static let valued: [FLEQField] = [.frequency, .gain, .q, .shape, .slope, .stereo]
    /// Fields the iPad may change; `used` (adding a band) is not one of them.
    var isWritable: Bool { self != .used }
}

/// A filter shape, in Pro-Q 4's order.
public enum FLEQShape: Int, CaseIterable, Sendable {
    case bell, lowShelf, lowCut, highShelf, highCut, notch, bandPass, tiltShelf, flatTilt, allPass

    public var title: String {
        ["Bell", "Low Shelf", "Low Cut", "High Shelf", "High Cut", "Notch", "Band Pass", "Tilt Shelf",
         "Flat Tilt", "All Pass"][rawValue]
    }

    /// Gain does something for this shape.
    public var hasGain: Bool { [.bell, .lowShelf, .highShelf, .tiltShelf, .flatTilt].contains(self) }
    /// Slope does something for this shape.
    public var hasSlope: Bool { [.lowCut, .highCut, .bandPass].contains(self) }
}

/// How a 0...1 value maps to what the user sees.
public enum FLEQScale: Equatable, Sendable {
    /// `2^(lo + v (hi - lo))` Hz (Pro-Q's frequency is log2 Hz).
    case pow2(Double, Double)
    case linear(Double, Double)
    /// `lo (hi / lo)^v` (Pro-Q's Q).
    case exponential(Double, Double)
    /// Evenly spaced steps over 0...1, values between them interpolated; nil is "Brickwall".
    case steps([Double?])
    /// One of `count` choices.
    case choice(Int)

    public func real(_ v: Double) -> Double? {
        let v = min(max(v, 0), 1)
        switch self {
        case .pow2(let lo, let hi): return pow(2, lo + v * (hi - lo))
        case .linear(let lo, let hi): return lo + v * (hi - lo)
        case .exponential(let lo, let hi): return lo * pow(hi / lo, v)
        case .steps(let steps):
            let x = v * Double(steps.count - 1), i = Int(x.rounded(.down)), f = x - Double(i)
            guard let a = steps[i] else { return nil }
            guard i + 1 < steps.count, f > 0 else { return a }
            guard let b = steps[i + 1] else { return f < 0.5 ? a : nil }
            return a + f * (b - a)
        case .choice(let count): return (v * Double(count - 1)).rounded()
        }
    }

    /// The 0...1 value of a choice or step.
    public func value(ofChoice i: Int) -> Double {
        switch self {
        case .choice(let count): return count > 1 ? Double(min(max(i, 0), count - 1)) / Double(count - 1) : 0
        case .steps(let steps): return steps.count > 1 ? Double(min(max(i, 0), steps.count - 1)) / Double(steps.count - 1) : 0
        default: return 0
        }
    }

    /// The 0...1 value of a real value (frequency in Hz, gain in dB, Q).
    public func value(ofReal x: Double) -> Double {
        let v: Double
        switch self {
        case .pow2(let lo, let hi): v = (log2(max(x, 1e-9)) - lo) / (hi - lo)
        case .linear(let lo, let hi): v = (x - lo) / (hi - lo)
        case .exponential(let lo, let hi): v = log(max(x, 1e-9) / lo) / log(hi / lo)
        case .steps, .choice: v = 0
        }
        return v.isFinite ? min(max(v, 0), 1) : 0
    }
}

/// One parameter of the template: its name in the plug-in, the plug-in's own range (FL Studio reports untouched
/// VST parameters in it, and Pro-Q's value text is in it), and how 0...1 shows.
public struct FLEQParam: Equatable, Sendable {
    public var name: String
    var low: Double
    var high: Double
    public var scale: FLEQScale
    /// Names of the choices, for the page.
    public var labels: [String] = []
}

/// A plug-in the EQ page knows: its names, band count, and band parameters by name.
public struct FLEQTemplate: Equatable, Sendable {
    public var title: String
    /// Plug-in names it matches exactly (FL Studio's `getPluginName`, not the user's name for it).
    var names: [String]
    public var bands: Int
    /// `Band {n} {name}`: n from 1.
    var bandFormat: String
    public var fields: [FLEQField: FLEQParam]
    public var gainScale: FLEQParam
    public var output: FLEQParam
    /// The plug-in's own display range (Pro-Q: ±3, 6, 12 or 30 dB), so the page's curve has the same height.
    public var displayRange: FLEQParam
    var bypass: String

    func paramName(band: Int, _ field: FLEQField) -> String? {
        fields[field].map { bandFormat.replacingOccurrences(of: "{n}", with: "\(band + 1)")
            .replacingOccurrences(of: "{name}", with: $0.name) }
    }

    /// Measured on FabFilter Pro-Q 4 4.0.2 (AU parameter tree, 2026-12-16): 24 bands of 24 parameters, then 24
    /// global ones. FL Studio's 0...1 is (plain - low) / (high - low).
    public static let proQ4 = FLEQTemplate(
        title: "Pro-Q 4", names: ["Pro-Q 4", "FabFilter Pro-Q 4"], bands: 24, bandFormat: "Band {n} {name}",
        fields: [
            .used: FLEQParam(name: "Used", low: 0, high: 1, scale: .choice(2)),
            .enabled: FLEQParam(name: "Enabled", low: 0, high: 1, scale: .choice(2)),
            .frequency: FLEQParam(name: "Frequency", low: 3.321928, high: 14.872674, scale: .pow2(3.321928, 14.872674)),
            .gain: FLEQParam(name: "Gain", low: -30, high: 30, scale: .linear(-30, 30)),
            .q: FLEQParam(name: "Q", low: 0, high: 1, scale: .exponential(0.025, 40)),
            .shape: FLEQParam(name: "Shape", low: 0, high: 9, scale: .choice(10), labels: FLEQShape.allCases.map(\.title)),
            .slope: FLEQParam(name: "Slope", low: 0, high: 10, scale: .steps([0, 6, 12, 18, 24, 30, 36, 48, 72, 96, nil]),
                              labels: ["0", "6", "12", "18", "24", "30", "36", "48", "72", "96", "Brickwall"]),
            .stereo: FLEQParam(name: "Stereo Placement", low: 0, high: 4, scale: .choice(5),
                               labels: ["Left", "Right", "Stereo", "Mid", "Side"]),
        ],
        gainScale: FLEQParam(name: "Gain Scale", low: 0, high: 2, scale: .linear(0, 2)),
        output: FLEQParam(name: "Output Level", low: -1, high: 1, scale: .linear(-1, 1)),
        displayRange: FLEQParam(name: "Display Range", low: 0, high: 3, scale: .steps([3, 6, 12, 30])),
        bypass: "Bypass")

    public static let all = [proQ4]

    /// The template for a plug-in FL Studio reported, by its exact name.
    public static func matching(_ pluginName: String) -> FLEQTemplate? {
        all.first { $0.names.contains(pluginName) }
    }

    /// The template the page names (the `eqHeader` title).
    public static func titled(_ title: String) -> FLEQTemplate? { all.first { $0.title == title } }

    /// Pro-Q's output level: -1...1 is -inf...+36 dB, linear in dB.
    public func outputDB(_ v: Double) -> Double {
        guard let x = output.scale.real(v) else { return 0 }
        return x <= -0.999 ? -.infinity : 36 * x
    }
}

/// A band as the script reports it: each field 0...1, nil while FL Studio gives no usable value.
public struct FLEQBand: Equatable, Sendable {
    public var used = false
    public var enabled = true
    public var values: [FLEQField: Double] = [:]

    public init(used: Bool = false, enabled: Bool = true, values: [FLEQField: Double] = [:]) {
        self.used = used
        self.enabled = enabled
        self.values = values
    }
}

/// The whole plug-in beyond its bands.
public struct FLEQGlobals: Equatable, Sendable {
    var bypass = false
    /// 0...1 each, nil while unknown.
    var gainScale: Double?
    var output: Double?
    var displayRange: Double?
}

/// What the page shows of the EQ: the template, bands by number, globals.
public struct FLEQState: Equatable, Sendable {
    var template: FLEQTemplate
    var bands: [Int: FLEQBand] = [:]
    var globals = FLEQGlobals()
    /// When a field was last moved from here: a report already on its way does not move it back.
    var moved: [FLEQKey: Double] = [:]
}

struct FLEQKey: Hashable, Sendable {
    var band: Int
    var field: FLEQField
}

/// A band in real units, for drawing.
public struct FLEQFilter: Equatable, Sendable {
    public var shape: FLEQShape
    public var frequency: Double
    public var gain: Double
    public var q: Double
    /// dB per octave; nil is Brickwall.
    public var slope: Double?

    public init(shape: FLEQShape, frequency: Double, gain: Double, q: Double, slope: Double?) {
        self.shape = shape
        self.frequency = frequency
        self.gain = gain
        self.q = q
        self.slope = slope
    }

    /// The band's 0...1 fields read with the template's scales; nil while a needed one is unknown.
    public init?(_ template: FLEQTemplate, values: [FLEQField: Double]) {
        func real(_ f: FLEQField) -> Double? { values[f].flatMap { template.fields[f]?.scale.real($0) } }
        guard let s = real(.shape).map(Int.init), let shape = FLEQShape(rawValue: s), let hz = real(.frequency),
              let q = real(.q) else { return nil }
        let slope: Double? = values[.slope].map { template.fields[.slope]?.scale.real($0) } ?? 12
        self.init(shape: shape, frequency: hz, gain: real(.gain) ?? 0, q: q, slope: slope)
    }
}

/// Magnitude of the bands at a frequency, from analog prototypes. FabFilter does not publish Pro-Q's exact
/// filters: this is close for bells, shelves and cuts, approximate for Brickwall, Tilt and fractional slopes.
public enum FLEQCurve {
    private struct C { var re, im: Double }
    private static func mul(_ a: C, _ b: C) -> C { C(re: a.re * b.re - a.im * b.im, im: a.re * b.im + a.im * b.re) }
    private static func abs(_ a: C) -> Double { (a.re * a.re + a.im * a.im).squareRoot() }
    /// |a2 s^2 + a1 s + a0| for s = j w.
    private static func quad(_ w: Double, _ a2: Double, _ a1: Double, _ a0: Double) -> Double {
        abs(C(re: a0 - a2 * w * w, im: a1 * w))
    }
    private static func db(_ m: Double) -> Double { 20 * log10(Swift.max(m, 1e-9)) }

    /// dB of one second-order low pass (`high` false) or high pass at w = f / f0.
    private static func pass2(_ w: Double, _ q: Double, high: Bool) -> Double {
        db((high ? w * w : 1) / quad(w, 1, 1 / q, 1))
    }
    private static func pass1(_ w: Double, high: Bool) -> Double {
        db((high ? w : 1) / (1 + w * w).squareRoot())
    }

    /// A cut of `order` (6 dB/oct each): the first second-order part takes the band's Q.
    private static func cut(_ w: Double, _ q: Double, order: Int, high: Bool) -> Double {
        guard order > 0 else { return 0 }
        var total = order % 2 == 1 ? pass1(w, high: high) : 0
        for i in 0..<order / 2 { total += pass2(w, i == 0 ? q : 0.7071, high: high) }
        return total
    }

    private static func cut(_ w: Double, _ q: Double, slope: Double?, high: Bool) -> Double {
        // Brickwall: as steep as Pro-Q's steepest ordinary slope, and twice that.
        let orders = (slope ?? 192) / 6
        let low = Int(orders.rounded(.down)), f = orders - Double(low)
        let a = cut(w, q, order: low, high: high)
        return f > 0 ? a + f * (cut(w, q, order: low + 1, high: high) - a) : a
    }

    /// dB of one band at `hz`. Pro-Q's Q is the usual Q / sqrt(0.5), so its Q 1 is Butterworth (FabFilter forum
    /// topic 7700); measured against Pro-Q 4's own display, this holds for bells, shelves and notches. Its cuts
    /// matched with the Q as it is.
    public static func gain(_ band: FLEQFilter, at hz: Double) -> Double {
        let isCut = band.shape == .lowCut || band.shape == .highCut
        let w = hz / band.frequency, q = Swift.max(band.q, 0.01) * (isCut ? 1 : 0.5.squareRoot())
        let a = pow(10, band.gain / 40), g = band.gain
        switch band.shape {
        case .bell:
            return db(quad(w, 1, a / q, 1) / quad(w, 1, 1 / (a * q), 1))
        case .lowShelf:
            return db(a * quad(w, 1, a.squareRoot() / q, a) / quad(w, a, a.squareRoot() / q, 1))
        case .highShelf:
            return db(a * quad(w, a, a.squareRoot() / q, 1) / quad(w, 1, a.squareRoot() / q, a))
        case .lowCut: return cut(w, q, slope: band.slope, high: true)
        case .highCut: return cut(w, q, slope: band.slope, high: false)
        case .notch: return db(quad(w, 1, 0, 1) / quad(w, 1, 1 / q, 1))
        case .bandPass:
            let order = Swift.max(1, Int(((band.slope ?? 96) / 12).rounded()))
            return Double(order) * db((w / q) / quad(w, 1, 1 / q, 1))
        case .tiltShelf:
            // Down by half the gain below the frequency, up by half above it.
            return db(a * quad(w, a, a.squareRoot() / q, 1) / quad(w, 1, a.squareRoot() / q, a)) - g / 2
        case .flatTilt:
            // The gain spread over 20 Hz-20 kHz, pivoting on the frequency.
            return g * log2(w) / log2(1000)
        case .allPass: return 0
        }
    }

    /// The whole plug-in at each frequency: used, enabled bands summed, gains scaled, plus the output level.
    public static func response(_ bands: [FLEQFilter], gainScale: Double = 1, outputDB: Double = 0,
                                at frequencies: [Double]) -> [Double] {
        frequencies.map { hz in
            bands.reduce(0) { total, band in
                var b = band
                if b.shape.hasGain { b.gain *= gainScale }
                return total + gain(b, at: hz)
            } + (outputDB.isFinite ? outputDB : -120)
        }
    }

    /// `count` frequencies spaced evenly in octaves over `low...high` Hz.
    public static func frequencies(_ count: Int, low: Double = 10, high: Double = 30000) -> [Double] {
        guard count > 1 else { return [low] }
        return (0..<count).map { low * pow(high / low, Double($0) / Double(count - 1)) }
    }
}

public enum FLStudioEQ {
    /// Which band and field the next value is for, then the value's high and low 7 bits (channel 11).
    static let bandCC = 88
    static let fieldCC = 89
    static let valueCC = 90
    static let valueLowCC = 91

    /// SysEx 13: index, slot, band, flags (1 used, 2 enabled), then for each of `FLEQField.valued`: 1 if known
    /// and the value in two 7-bit parts. An unused band stops after its flags.
    static func band(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count >= 4, let target = FLPluginTarget(index: d[0], slotByte: d[1]),
              d[2] < FLEQTemplate.proQ4.bands, d[3] < 4 else { return nil }
        var band = FLEQBand(used: d[3] & 1 != 0, enabled: d[3] & 2 != 0)
        if band.used {
            guard d.count == 4 + 3 * FLEQField.valued.count else { return nil }
            for (i, field) in FLEQField.valued.enumerated() where d[4 + 3 * i] == 1 {
                band.values[field] = Double(min(d[5 + 3 * i] << 7 | d[6 + 3 * i], FLStudioPlugin.maxValue))
                    / Double(FLStudioPlugin.maxValue)
            }
        } else if d.count != 4 {
            return nil
        }
        return .eqBand(target, d[2], band)
    }

    /// SysEx 14: index, slot, flags (1 bypassed), then gain scale, output level and display range, each 1 if known
    /// and two parts.
    static func globals(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count == 12, let target = FLPluginTarget(index: d[0], slotByte: d[1]), d[2] < 2 else { return nil }
        func value(_ i: Int) -> Double? {
            d[i] == 1 ? Double(min(d[i + 1] << 7 | d[i + 2], FLStudioPlugin.maxValue)) / Double(FLStudioPlugin.maxValue)
                : nil
        }
        return .eqGlobals(target, FLEQGlobals(bypass: d[2] & 1 != 0, gainScale: value(3), output: value(6),
                                                   displayRange: value(9)))
    }

    /// The text a field shows, such as "3.10 kHz".
    public static func text(_ template: FLEQTemplate, _ field: FLEQField, _ v: Double?) -> String {
        guard let v, let param = template.fields[field], let x = param.scale.real(v) ?? (field == .slope ? nil : 0)
        else { return field == .slope && v != nil ? "Brickwall" : "" }
        switch field {
        case .used, .enabled: return x >= 0.5 ? "On" : "Off"
        case .frequency: return x >= 1000 ? String(format: x >= 10000 ? "%.1f kHz" : "%.2f kHz", x / 1000)
            : String(format: "%.0f Hz", x)
        case .gain: return String(format: "%+.1f dB", x)
        case .q: return String(format: x < 10 ? "%.2f" : "%.1f", x)
        case .shape, .stereo:
            let i = Int(x)
            return param.labels.indices.contains(i) ? param.labels[i] : ""
        case .slope: return String(format: "%.0f dB/oct", x)
        }
    }
}

/// A place of the EQ page (`FLPluginSlot.eq`).
extension FLEQField {
    /// Bands times fields: the places the page has.
    static let slots: [FLPluginSlot] = (0..<FLEQTemplate.proQ4.bands).flatMap { b in allCases.map { .eq(b, $0) } }
}

extension FLPluginState {
    mutating func receive(_ target: FLPluginTarget, band i: Int, _ band: FLEQBand, now: Double) {
        // The page appears once the script reports the template's bands, not from the name alone.
        guard target == self.target, var eq = eq ?? header.flatMap({ FLEQTemplate.matching($0.name) })
            .map({ FLEQState(template: $0) }), i < eq.template.bands else { return }
        var band = band
        // A value already on its way does not move a field just moved here back.
        if let old = eq.bands[i] {
            for (key, at) in eq.moved where key.band == i && now - at < FLStudioState.settle {
                switch key.field {
                case .used: break
                case .enabled: band.enabled = old.enabled
                default: band.values[key.field] = old.values[key.field]
                }
            }
        }
        eq.bands[i] = band
        self.eq = eq
    }

    mutating func receive(_ target: FLPluginTarget, globals: FLEQGlobals) {
        guard target == self.target,
              var eq = eq ?? header.flatMap({ FLEQTemplate.matching($0.name) }).map({ FLEQState(template: $0) })
        else { return }
        eq.globals = globals
        self.eq = eq
    }
}

extension HostCore {
    /// State and behavior of a control of the EQ page.
    func flStudioEQControl(_ slot: FLPluginSlot) -> DynamicControl {
        let enabled = supportedActions.contains(.midiCC) && flStudio.connected
        guard let target = flStudio.plugin.target, let eq = flStudio.plugin.eq else { return .hidden }
        let t = eq.template
        switch slot {
        case .eqHeader:
            return DynamicControl(state: ControlState(title: t.title, value: eq.globals.displayRange, enabled: enabled,
                                                      active: eq.globals.bypass ? true : nil), behavior: .none)
        case .eqScale:
            return DynamicControl(state: ControlState(title: t.gainScale.name, value: eq.globals.gainScale,
                                                      enabled: false), behavior: .none)
        case .eqOutput:
            return DynamicControl(state: ControlState(title: t.output.name, value: eq.globals.output,
                                                      enabled: false), behavior: .none)
        case .eq(let b, let field):
            guard b < t.bands, let band = eq.bands[b], band.used else { return .hidden }
            switch field {
            case .used:
                return DynamicControl(state: ControlState(title: "\(b + 1)", enabled: false), behavior: .none)
            case .enabled:
                return DynamicControl(state: ControlState(title: "\(b + 1)", enabled: enabled,
                                                          active: band.enabled ? true : nil),
                                      behavior: .flStudioEQ(b, .enabled, target))
            default:
                let v = band.values[field]
                return DynamicControl(state: ControlState(title: t.fields[field]?.name, value: v, enabled: enabled,
                                                          subtitle: FLStudioEQ.text(t, field, v)),
                                      behavior: .flStudioEQ(b, field, target))
            }
        default: return .hidden
        }
    }

    /// A field moved on the page: shown at once, sent if it is another step. Choices land on a choice.
    func setFLEQ(_ b: Int, _ field: FLEQField, _ target: FLPluginTarget, _ value: Double, now: Double) -> [OutputMessage] {
        guard field.isWritable, field != .enabled, flStudio.plugin.target == target, var eq = flStudio.plugin.eq,
              var band = eq.bands[b], band.used, let param = eq.template.fields[field] else { return [] }
        var value = min(max(value.isFinite ? value : 0, 0), 1)
        switch param.scale {
        case .choice(let n): value = param.scale.value(ofChoice: Int((value * Double(n - 1)).rounded()))
        case .steps(let s): value = param.scale.value(ofChoice: Int((value * Double(s.count - 1)).rounded()))
        default: break
        }
        let step = FLStudioPlugin.step(value)
        guard band.values[field].map(FLStudioPlugin.step) != step else { return [] }
        band.values[field] = value
        eq.bands[b] = band
        eq.moved[FLEQKey(band: b, field: field)] = now
        flStudio.plugin.eq = eq
        return Self.eqMessages(target, b, field, step)
    }

    /// The band's on/off key.
    func toggleFLEQ(_ b: Int, _ target: FLPluginTarget, now: Double) -> [OutputMessage] {
        guard flStudio.plugin.target == target, var eq = flStudio.plugin.eq, var band = eq.bands[b], band.used else {
            return []
        }
        band.enabled.toggle()
        eq.bands[b] = band
        eq.moved[FLEQKey(band: b, field: .enabled)] = now
        flStudio.plugin.eq = eq
        return Self.eqMessages(target, b, .enabled, band.enabled ? FLStudioPlugin.maxValue : 0)
    }

    private static func eqMessages(_ target: FLPluginTarget, _ b: Int, _ field: FLEQField, _ step: Int) -> [OutputMessage] {
        FLStudioPlugin.targetMessages(target)
            + [FLStudioPlugin.cc(FLStudioEQ.bandCC, b), FLStudioPlugin.cc(FLStudioEQ.fieldCC, field.rawValue),
               FLStudioPlugin.cc(FLStudioEQ.valueCC, step >> 7), FLStudioPlugin.cc(FLStudioEQ.valueLowCC, step & 0x7F)]
    }
}

extension FLStudioEQ {
    /// `FLEQField.valued` for the script.
    static var pythonValued: String { "(" + FLEQField.valued.map { "\($0.rawValue), " }.joined() + ")" }

    /// The templates for the script, from the fixed table above (never from the network or the config):
    /// (names, bands, format, fields in wire order as (name, low, high), gain scale, output, display range, bypass).
    static var pythonTemplates: String {
        func param(_ p: FLEQParam) -> String { "(\"\(p.name)\", \(p.low), \(p.high))" }
        let templates = FLEQTemplate.all.map { t in
            let names = t.names.map { "\"\($0)\", " }.joined()
            let fields = FLEQField.allCases.map { t.fields[$0].map(param) ?? "(\"\", 0, 1)" }.joined(separator: ", ")
            return "((\(names)), \(t.bands), \"\(t.bandFormat)\", (\(fields)), \(param(t.gainScale)), "
                + "\(param(t.output)), \(param(t.displayRange)), \"\(t.bypass)\")"
        }
        return "[" + templates.joined(separator: ", ") + "]"
    }
}
