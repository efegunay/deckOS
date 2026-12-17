import Foundation

// The EQ curve page of the FL Studio Plugin area (protocol.md 7.5, security.md 5.13): a fixed template for an
// equalizer plug-in, matched by the plug-in's name and its parameters' names (never their numbers). The script
// reads each band's fields by name and reports them 0...1; deckOS draws the curve from them. The iPad sends a
// band number, a field number and a 0...1 value; which parameter that is, the script decides from the template
// (K1). Reports from FL Studio are untrusted like the mixer's: they only change what the page shows.

/// A field of an EQ band, in the order the wire uses (CC `FLStudioEQ.fieldCC`).
public enum FLEQField: Int, CaseIterable, Hashable, Sendable {
    case used, enabled, frequency, gain, q, shape, slope, stereo
    /// Band solo: only this band's range is heard (Pro-Q's Alt-click). A key, reported as a flag like `enabled`.
    case solo
    /// Dynamic EQ (Pro-Q's per-band dynamics): on or off, a key reported as a flag like `enabled`.
    case dynamics
    /// How far the band's gain moves when its dynamics act, in the plug-in's dB (the curve's dashed line).
    case dynamicRange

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
        case .solo: return "solo"
        case .dynamics: return "dyn"
        case .dynamicRange: return "dynRange"
        }
    }

    /// Fields that are keys: a press turns them on or off.
    static let toggles: [FLEQField] = [.enabled, .solo, .dynamics]

    /// The fields reported as values after a band's flags (SysEx 13), and set from the iPad as values.
    static let valued: [FLEQField] = [.frequency, .gain, .q, .shape, .slope, .stereo, .dynamicRange]
    /// Fields the iPad may change; `used` (adding a band) is not one of them.
    var isWritable: Bool { self != .used }
}

/// A setting of the whole plug-in the iPad may change, in the order the wire uses (CC `FLStudioEQ.globalCC`).
public enum FLEQGlobal: Int, CaseIterable, Hashable, Sendable {
    case bypass = 1, gainScale, output, autoGain

    /// Keys; the others are faders.
    var isToggle: Bool { self == .bypass || self == .autoGain }
}

/// A filter shape the curve can draw (a template maps its own shape choices to these).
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

/// An equalizer the EQ page knows. The page, the curve and the band controls are shared; what belongs to one
/// plug-in lives in its template (see `FLEQProQ4.swift`): its names, band count, parameter names and ranges, the
/// order of its shapes, how its Q reads, which bands make up its main curve, and its output level in dB. Adding an
/// EQ is adding a template to `all`.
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
    var bypass: String
    /// The plug-in's own level matching, if it has one.
    var autoGain: String?
    /// The plug-in's shape choices in order, as the curve draws them.
    public var shapes: [FLEQShape]
    /// Turns the plug-in's Q into the curve's, where 1 is Butterworth for every shape (`FLEQFilter.q`).
    public var qToCurve: Double
    /// Stereo placement choices whose bands make up the main curve, as the plug-in draws it; nil is every band.
    public var mainCurvePlacements: Set<Int>?
    /// The output level's 0...1 in dB.
    var outputDBScale: FLEQScale
    /// The lowest output level is silence (-inf dB).
    var outputSilentAtLow: Bool

    func paramName(band: Int, _ field: FLEQField) -> String? {
        fields[field].map { bandFormat.replacingOccurrences(of: "{n}", with: "\(band + 1)")
            .replacingOccurrences(of: "{name}", with: $0.name) }
    }

    public static let all = [proQ4]
    /// The most bands any template has: the wire limit for a band number.
    static let maxBands = all.map(\.bands).max() ?? 0

    /// The template for a plug-in FL Studio reported, by its exact name.
    public static func matching(_ pluginName: String) -> FLEQTemplate? {
        all.first { $0.names.contains(pluginName) }
    }

    /// The template the page names (the `eqHeader` title).
    public static func titled(_ title: String) -> FLEQTemplate? { all.first { $0.title == title } }

    /// The output level in dB.
    public func outputDB(_ v: Double) -> Double {
        if outputSilentAtLow && v <= 0.0005 { return -.infinity }
        return outputDBScale.real(v) ?? 0
    }

    /// The shape of a shape choice.
    public func shape(_ choice: Int) -> FLEQShape? { shapes.indices.contains(choice) ? shapes[choice] : nil }

    /// The shape of a band's 0...1 shape value.
    public func shape(value v: Double) -> FLEQShape? { fields[.shape]?.scale.real(v).flatMap { shape(Int($0)) } }

    /// The 0...1 value that picks a shape; nil when the plug-in has no such shape.
    public func value(of shape: FLEQShape) -> Double? {
        guard let i = shapes.firstIndex(of: shape), let scale = fields[.shape]?.scale else { return nil }
        return scale.value(ofChoice: i)
    }

    /// Whether a band with these 0...1 fields is part of the main curve.
    public func inMainCurve(_ values: [FLEQField: Double]) -> Bool {
        guard let placements = mainCurvePlacements, let v = values[.stereo],
              let placement = fields[.stereo]?.scale.real(v) else { return true }
        return placements.contains(Int(placement.rounded()))
    }
}

/// A band as the script reports it: each field 0...1, nil while FL Studio gives no usable value.
public struct FLEQBand: Equatable, Sendable {
    public var used = false
    public var enabled = true
    public var solo = false
    /// Dynamic EQ on (`FLEQField.dynamics`).
    public var dynamics = false
    public var values: [FLEQField: Double] = [:]

    public init(used: Bool = false, enabled: Bool = true, solo: Bool = false, dynamics: Bool = false,
                values: [FLEQField: Double] = [:]) {
        self.used = used
        self.enabled = enabled
        self.solo = solo
        self.dynamics = dynamics
        self.values = values
    }

    func isOn(_ field: FLEQField) -> Bool {
        switch field {
        case .solo: return solo
        case .dynamics: return dynamics
        default: return enabled
        }
    }

    mutating func set(_ field: FLEQField, _ on: Bool) {
        switch field {
        case .solo: solo = on
        case .dynamics: dynamics = on
        default: enabled = on
        }
    }
}

/// The whole plug-in beyond its bands.
public struct FLEQGlobals: Equatable, Sendable {
    var bypass = false
    var autoGain = false
    /// 0...1 each, nil while unknown.
    var gainScale: Double?
    var output: Double?

    func value(_ g: FLEQGlobal) -> Double? {
        switch g {
        case .bypass: return bypass ? 1 : 0
        case .autoGain: return autoGain ? 1 : 0
        case .gainScale: return gainScale
        case .output: return output
        }
    }

    mutating func set(_ g: FLEQGlobal, _ v: Double?) {
        switch g {
        case .bypass: bypass = (v ?? 0) >= 0.5
        case .autoGain: autoGain = (v ?? 0) >= 0.5
        case .gainScale: gainScale = v
        case .output: output = v
        }
    }
}

/// What the page shows of the EQ: the template, bands by number, globals.
public struct FLEQState: Equatable, Sendable {
    var template: FLEQTemplate
    var bands: [Int: FLEQBand] = [:]
    var globals = FLEQGlobals()
    /// When a field was last moved from here: a report already on its way does not move it back.
    var moved: [FLEQKey: Double] = [:]
    var movedGlobals: [FLEQGlobal: Double] = [:]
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
        guard let s = real(.shape).map(Int.init), let shape = template.shape(s), let hz = real(.frequency),
              let q = real(.q) else { return nil }
        let slope: Double? = values[.slope].map { template.fields[.slope]?.scale.real($0) } ?? 12
        self.init(shape: shape, frequency: hz, gain: real(.gain) ?? 0, q: q * template.qToCurve, slope: slope)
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

    /// dB of one band at `hz`. `band.q` is FabFilter's kind of Q, where 1 is Butterworth: the usual Q / sqrt(0.5)
    /// (FabFilter forum topic 7700). Measured against Pro-Q 4's own display, that holds for bells, shelves and
    /// notches; cuts matched with the Q as it is.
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

/// FL Studio's spectrum as the curve draws it (protocol.md 9.2 `spectrum.frame`): Mixr's bands are spaced evenly
/// in octaves over 20 Hz-20 kHz, each 0...1 for -90...0 dBFS. Like Pro-Q's analyzer, 4.5 dB per octave is added
/// around 1 kHz, so music, which falls about that much, looks level.
public enum FLEQSpectrum {
    public static let lowHz = 20.0, highHz = 20000.0
    public static let floorDB = -90.0
    public static let tiltPerOctave = 4.5

    /// Each band's centre in Hz and its tilted level in dB.
    public static func points(_ levels: [Double]) -> [(hz: Double, db: Double)] {
        let n = Double(levels.count)
        return levels.enumerated().map { i, v in
            let hz = lowHz * pow(highHz / lowHz, (Double(i) + 0.5) / n)
            let db = floorDB * (1 - min(max(v, 0), 1))
            return (hz, db + tiltPerOctave * log2(hz / 1000))
        }
    }
}

public enum FLStudioEQ {
    /// Which band and field the next value is for, then the value's high and low 7 bits (channel 11).
    static let bandCC = 88
    static let fieldCC = 89
    static let valueCC = 90
    static let valueLowCC = 91
    /// A setting of the whole plug-in (`FLEQGlobal`) instead of a band: the value follows on `valueCC`, `valueLowCC`.
    static let globalCC = 92
    /// The band sent before a global setting: never a band of a template (`maxBands` is far below).
    static let noBand = 127

    /// SysEx 13: index, slot, band, flags (1 used, 2 enabled, 4 solo, 8 dynamics), then for each of `FLEQField.valued`: 1 if known
    /// and the value in two 7-bit parts. An unused band stops after its flags.
    static func band(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count >= 4, let target = FLPluginTarget(index: d[0], slotByte: d[1]),
              d[2] < FLEQTemplate.maxBands, d[3] < 16 else { return nil }
        var band = FLEQBand(used: d[3] & 1 != 0, enabled: d[3] & 2 != 0, solo: d[3] & 4 != 0,
                            dynamics: d[3] & 8 != 0)
        if band.used {
            // A script installed before Dynamic Range was added stops after Stereo Placement.
            let parts = (d.count - 4) / 3
            guard (d.count - 4) % 3 == 0, parts == FLEQField.valued.count || parts == FLEQField.valued.count - 1
            else { return nil }
            for (i, field) in FLEQField.valued.prefix(parts).enumerated() where d[4 + 3 * i] == 1 {
                band.values[field] = Double(min(d[5 + 3 * i] << 7 | d[6 + 3 * i], FLStudioPlugin.maxValue))
                    / Double(FLStudioPlugin.maxValue)
            }
        } else if d.count != 4 {
            return nil
        }
        return .eqBand(target, d[2], band)
    }

    /// SysEx 14: index, slot, flags (1 bypassed, 2 auto gain), then gain scale and output level, each 1 if known
    /// and two parts.
    static func globals(_ d: [Int]) -> FLStudioFeedback.Event? {
        guard d.count == 9, let target = FLPluginTarget(index: d[0], slotByte: d[1]), d[2] < 4 else { return nil }
        func value(_ i: Int) -> Double? {
            d[i] == 1 ? Double(min(d[i + 1] << 7 | d[i + 2], FLStudioPlugin.maxValue)) / Double(FLStudioPlugin.maxValue)
                : nil
        }
        return .eqGlobals(target, FLEQGlobals(bypass: d[2] & 1 != 0, autoGain: d[2] & 2 != 0, gainScale: value(3),
                                              output: value(6)))
    }

    /// "-inf dB", "+3.0 dB".
    static func dbText(_ db: Double) -> String { db.isFinite ? String(format: "%+.1f dB", db) : "-inf dB" }

    /// The text a field shows, such as "3.10 kHz".
    public static func text(_ template: FLEQTemplate, _ field: FLEQField, _ v: Double?) -> String {
        guard let v, let param = template.fields[field], let x = param.scale.real(v) ?? (field == .slope ? nil : 0)
        else { return field == .slope && v != nil ? "Brickwall" : "" }
        switch field {
        case .used, .enabled, .solo, .dynamics: return x >= 0.5 ? "On" : "Off"
        case .frequency: return x >= 1000 ? String(format: x >= 10000 ? "%.1f kHz" : "%.2f kHz", x / 1000)
            : String(format: "%.0f Hz", x)
        case .gain, .dynamicRange: return String(format: "%+.1f dB", x)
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
    static let slots: [FLPluginSlot] = (0..<FLEQTemplate.maxBands).flatMap { b in allCases.map { .eq(b, $0) } }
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
                case .enabled, .solo, .dynamics: band.set(key.field, old.isOn(key.field))
                default: band.values[key.field] = old.values[key.field]
                }
            }
        }
        eq.bands[i] = band
        self.eq = eq
    }

    mutating func receive(_ target: FLPluginTarget, globals: FLEQGlobals, now: Double) {
        guard target == self.target,
              var eq = eq ?? header.flatMap({ FLEQTemplate.matching($0.name) }).map({ FLEQState(template: $0) })
        else { return }
        var globals = globals
        // Like a band: a report already on its way does not move a setting just moved here back.
        for (g, at) in eq.movedGlobals where now - at < FLStudioState.settle { globals.set(g, eq.globals.value(g)) }
        eq.globals = globals
        self.eq = eq
    }
}

extension HostCore {
    /// A spectrum frame from Mixr: kept only when it is FL Studio's (protocol.md 9.2).
    /// Returns whether the page changed.
    public func receiveFLSpectrum(appID: String, levels: [Int], now: Double) -> Bool {
        guard mixr.app(appID)?.bundleID == FLStudioMixer.bundleID,
              levels.count == MixrAPI.spectrumBands else { return false }
        flStudio.spectrum = levels.map { Double(min(max($0, 0), 255)) / 255 }
        flStudio.spectrumAt = now
        return true
    }

    /// The spectrum stops showing a second after the last frame (the page closed, Mixr stopped).
    public func expireFLSpectrum(now: Double) -> Bool {
        guard let at = flStudio.spectrumAt, now - at >= 1 else { return false }
        flStudio.spectrum = nil
        flStudio.spectrumAt = nil
        return true
    }

    /// Mixr's app ID for FL Studio while it plays, for `spectrum.start`; nil otherwise.
    public var flStudioMixrAppID: String? {
        mixr.apps.first { $0.bundleID == FLStudioMixer.bundleID }?.appID
    }

    /// State and behavior of a control of the EQ page.
    func flStudioEQControl(_ slot: FLPluginSlot, view: DynamicView = DynamicView()) -> DynamicControl {
        let enabled = supportedActions.contains(.midiCC) && flStudio.connected
        guard let target = flStudio.plugin.target, let eq = flStudio.plugin.eq else { return .hidden }
        let t = eq.template
        switch slot {
        case .eqHeader:
            // `levels`: FL Studio's spectrum, only to a connection that shows the page. Holding the
            // header is how a page asks for it (protocol.md 7.5).
            return DynamicControl(state: ControlState(title: t.title, enabled: enabled,
                                                      active: eq.globals.bypass ? true : nil,
                                                      levels: view.showsLevels ? flStudio.spectrum : nil),
                                  behavior: .flStudioEQSpectrum)
        case .eqScale:
            let v = eq.globals.gainScale
            return DynamicControl(state: ControlState(title: t.gainScale.name, value: v, enabled: enabled,
                                                      subtitle: v.flatMap(t.gainScale.scale.real)
                                                        .map { String(format: "%.0f %%", $0 * 100) }),
                                  behavior: .flStudioEQGlobal(.gainScale, target))
        case .eqOutput:
            let v = eq.globals.output
            return DynamicControl(state: ControlState(title: t.output.name, value: v, enabled: enabled,
                                                      subtitle: v.map { FLStudioEQ.dbText(t.outputDB($0)) }),
                                  behavior: .flStudioEQGlobal(.output, target))
        case .eqBypass:
            return DynamicControl(state: ControlState(title: t.bypass, enabled: enabled,
                                                      active: eq.globals.bypass ? true : nil),
                                  behavior: .flStudioEQGlobal(.bypass, target))
        case .eqAutoGain:
            guard let name = t.autoGain else { return .hidden }
            return DynamicControl(state: ControlState(title: name, enabled: enabled,
                                                      active: eq.globals.autoGain ? true : nil),
                                  behavior: .flStudioEQGlobal(.autoGain, target))
        case .eqSolo:
            // The mixer's own solo key of the track the plug-in is on: the spectrum is FL Studio's whole output,
            // so this is how it shows one track. The track comes from the script's report, not the iPad (K1).
            let track = target.index
            // The mixer page reaches tracks 1-32 (FLStudioMixer.tracks); Master has no solo in FL Studio.
            guard target.slot >= 0, (1...FLStudioMixer.tracks).contains(track) else { return .hidden }
            let on = flStudio.isOn(.solo, track)
            return DynamicControl(state: ControlState(title: DynamicText.solo, enabled: enabled,
                                                      subtitle: flStudio.title(track), active: on ? true : nil),
                                  behavior: .flStudioSwitch(.solo, track))
        case .eq(let b, let field):
            guard b < t.bands, let band = eq.bands[b], band.used else { return .hidden }
            switch field {
            case .used:
                return DynamicControl(state: ControlState(title: "\(b + 1)", enabled: false), behavior: .none)
            case .enabled, .solo, .dynamics:
                guard t.fields[field] != nil else { return .hidden }
                return DynamicControl(state: ControlState(title: "\(b + 1)", enabled: enabled,
                                                          active: band.isOn(field) ? true : nil),
                                      behavior: .flStudioEQ(b, field, target))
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
        guard field.isWritable, !FLEQField.toggles.contains(field), flStudio.plugin.target == target,
              var eq = flStudio.plugin.eq,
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
        toggleFLEQ(b, .enabled, target, now: now)
    }

    /// A band's on/off, solo or dynamics key.
    func toggleFLEQ(_ b: Int, _ field: FLEQField, _ target: FLPluginTarget, now: Double) -> [OutputMessage] {
        guard FLEQField.toggles.contains(field), flStudio.plugin.target == target, var eq = flStudio.plugin.eq,
              eq.template.fields[field] != nil, var band = eq.bands[b], band.used else { return [] }
        let on = !band.isOn(field)
        band.set(field, on)
        eq.bands[b] = band
        eq.moved[FLEQKey(band: b, field: field)] = now
        flStudio.plugin.eq = eq
        return Self.eqMessages(target, b, field, on ? FLStudioPlugin.maxValue : 0)
    }

    /// Gain scale or output level moved on the page: shown at once, sent if it is another step.
    func setFLEQGlobal(_ g: FLEQGlobal, _ target: FLPluginTarget, _ value: Double, now: Double) -> [OutputMessage] {
        guard !g.isToggle, flStudio.plugin.target == target, var eq = flStudio.plugin.eq else { return [] }
        let value = min(max(value.isFinite ? value : 0, 0), 1)
        let step = FLStudioPlugin.step(value)
        guard eq.globals.value(g).map(FLStudioPlugin.step) != step else { return [] }
        eq.globals.set(g, value)
        eq.movedGlobals[g] = now
        flStudio.plugin.eq = eq
        return Self.globalMessages(target, g, step)
    }

    /// The bypass or auto gain key.
    func toggleFLEQGlobal(_ g: FLEQGlobal, _ target: FLPluginTarget, now: Double) -> [OutputMessage] {
        guard g.isToggle, flStudio.plugin.target == target, var eq = flStudio.plugin.eq,
              g != .autoGain || eq.template.autoGain != nil else { return [] }
        let on = (eq.globals.value(g) ?? 0) < 0.5
        eq.globals.set(g, on ? 1 : 0)
        eq.movedGlobals[g] = now
        flStudio.plugin.eq = eq
        return Self.globalMessages(target, g, on ? FLStudioPlugin.maxValue : 0)
    }

    /// Band 127 first: a script from before CC 92 takes the value for a band no template has and sets nothing,
    /// instead of the band and field it was last given.
    private static func globalMessages(_ target: FLPluginTarget, _ g: FLEQGlobal, _ step: Int) -> [OutputMessage] {
        FLStudioPlugin.targetMessages(target)
            + [FLStudioPlugin.cc(FLStudioEQ.bandCC, FLStudioEQ.noBand),
               FLStudioPlugin.cc(FLStudioEQ.globalCC, g.rawValue),
               FLStudioPlugin.cc(FLStudioEQ.valueCC, step >> 7), FLStudioPlugin.cc(FLStudioEQ.valueLowCC, step & 0x7F)]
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
    /// (names, bands, format, fields in wire order as (name, low, high), gain scale, output, bypass, auto gain).
    static var pythonTemplates: String {
        func param(_ p: FLEQParam) -> String { "(\"\(p.name)\", \(p.low), \(p.high))" }
        let templates = FLEQTemplate.all.map { t in
            let names = t.names.map { "\"\($0)\", " }.joined()
            let fields = FLEQField.allCases.map { t.fields[$0].map(param) ?? "(\"\", 0, 1)" }.joined(separator: ", ")
            return "((\(names)), \(t.bands), \"\(t.bandFormat)\", (\(fields)), \(param(t.gainScale)), "
                + "\(param(t.output)), \"\(t.bypass)\", \"\(t.autoGain ?? "")\")"
        }
        return "[" + templates.joined(separator: ", ") + "]"
    }
}
