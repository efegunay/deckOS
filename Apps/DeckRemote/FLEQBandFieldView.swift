import DeckCore
import SwiftUI

/// Renders one parameter (`frequency`, `gain`, `q`, `dynamicRange`) of an EQ band using `PluginValueField`.
/// Shared by Variant A's band card, Variant B's floating HUD and iPhone so formatting, nudges and note snap
/// stay identical everywhere (security.md K1).
struct FLEQBandFieldView: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let field: FLEQField
    let enabled: Bool
    var large = false
    var dense = false
    let onMove: (FaderPhase, Double) -> Void

    var body: some View {
        let value = band.values[field]
        PluginValueField(
            name: fieldTitle,
            text: FLStudioEQ.text(template, field, value),
            detail: detailText(value),
            value: value,
            enabled: enabled,
            tint: field == .dynamicRange ? FLEQTheme.dynamic : band.color,
            large: large,
            dense: dense,
            onChange: onMove,
            nudge: { steps in value.flatMap { FLEQCompare.nudged(template, field, $0, steps: steps) } },
            nudgeLabels: nudgeLabels,
            nudgeTitles: nudgeTitles,
            snap: field == .frequency ? { value.flatMap { FLEQCompare.snappedToNote(template, $0) } } : nil
        )
        .id("eq.\(band.id).\(field.rawValue)")
    }

    private var fieldTitle: String {
        switch field {
        case .frequency: return "FREQ"
        case .dynamicRange: return "DYN"
        default: return (template.fields[field]?.name ?? "").uppercased()
        }
    }

    private func detailText(_ value: Double?) -> String {
        switch field {
        case .frequency: return FLEQCompare.note(template, value)
        case .dynamicRange: return band.dynamics ? "ACTIVE" : "OFF"
        default: return ""
        }
    }

    private var nudgeLabels: (down: String, up: String) {
        switch field {
        case .frequency: return ("Down a semitone", "Up a semitone")
        case .gain, .dynamicRange: return ("Down 0.5 dB", "Up 0.5 dB")
        default: return ("Lower Q, wider", "Higher Q, narrower")
        }
    }

    private var nudgeTitles: (down: String, up: String) {
        switch field {
        case .frequency: return ("◀ ½", "½ ▶")
        case .gain, .dynamicRange: return ("− 0.5", "+ 0.5")
        default: return ("−", "+")
        }
    }
}
