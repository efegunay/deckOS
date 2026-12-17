import Foundation

// The EQ page's compare bar and value fields (integrations-design.md "Plug-in templates"): what of the shared
// A/B, undo and nudges is the equalizer's. Remote only: values go back through the page's own controls (K1).

/// A value of the EQ page that A/B and undo keep.
public enum FLEQParamKey: Hashable, Sendable {
    case band(Int, FLEQField)
    case global(FLEQGlobal)
}

public enum FLEQCompare {
    /// Band fields a snapshot keeps: what shapes the sound. Solo and `used` are not settings to compare.
    public static let bandFields: [FLEQField] = [.enabled, .frequency, .gain, .q, .shape, .slope, .stereo,
                                                 .dynamics, .dynamicRange]
    /// Whole plug-in values a snapshot keeps. Bypass and Auto Gain are listening aids, not settings.
    public static let globals: [FLEQGlobal] = [.gainScale, .output]

    /// The values to keep from what the page shows. Bands not in use get `enabled` 0, so a band that is in use
    /// when a snapshot without it comes back is turned off.
    public static func values(_ template: FLEQTemplate, bands: [Int: FLEQBand], gainScale: Double?,
                              output: Double?) -> [FLEQParamKey: Double] {
        var out: [FLEQParamKey: Double] = [:]
        for b in 0..<template.bands {
            guard let band = bands[b], band.used else {
                out[.band(b, .enabled)] = 0
                continue
            }
            out[.band(b, .enabled)] = band.enabled ? 1 : 0
            if template.fields[.dynamics] != nil { out[.band(b, .dynamics)] = band.dynamics ? 1 : 0 }
            for field in bandFields where !FLEQField.toggles.contains(field) && template.fields[field] != nil {
                if let v = band.values[field] { out[.band(b, field)] = v }
            }
        }
        if let gainScale { out[.global(.gainScale)] = gainScale }
        if let output { out[.global(.output)] = output }
        return out
    }

    /// Writes the page may send: only to bands in use now (a band cannot be added from the remote,
    /// `FLEQField.isWritable`), only fields the template has, values in 0...1.
    public static func sendable(_ writes: [FLEQParamKey: Double], _ template: FLEQTemplate,
                                used: Set<Int>) -> [FLEQParamKey: Double] {
        writes.filter { key, v in
            guard v.isFinite, (0...1).contains(v) else { return false }
            switch key {
            case .band(let b, let field):
                return used.contains(b) && bandFields.contains(field) && template.fields[field] != nil
            case .global(let g):
                return globals.contains(g)
            }
        }
    }

    /// One nudge step of a band field, `steps` times (negative is down): frequency a semitone, gain 0.5 dB,
    /// Q by a sixth of an octave's ratio. Nil for fields without a step.
    public static func nudged(_ template: FLEQTemplate, _ field: FLEQField, _ v: Double, steps: Int) -> Double? {
        guard let scale = template.fields[field]?.scale, let x = scale.real(v) else { return nil }
        let n = Double(steps)
        let target: Double
        switch field {
        case .frequency: target = x * pow(2, n / 12)
        case .gain, .dynamicRange: target = x + 0.5 * n
        case .q: target = x * pow(2, n / 6)
        default: return nil
        }
        return min(max(scale.value(ofReal: target), 0), 1)
    }

    /// A frequency value moved to the nearest note.
    public static func snappedToNote(_ template: FLEQTemplate, _ v: Double) -> Double? {
        guard let scale = template.fields[.frequency]?.scale, let hz = scale.real(v) else { return nil }
        return min(max(scale.value(ofReal: PluginNote.snapped(hz: hz)), 0), 1)
    }

    /// The note of a frequency value, "G7 −20¢".
    public static func note(_ template: FLEQTemplate, _ v: Double?) -> String {
        guard let v, let hz = template.fields[.frequency]?.scale.real(v) else { return "" }
        return PluginNote.name(hz: hz)
    }
}
