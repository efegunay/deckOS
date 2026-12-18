import DeckCore
import SwiftUI

/// One band chip in Variant A's band selector strip, consistently tinted with its band color.
struct FLEQBandChip: View {
    let band: FLEQBandInfo
    let shape: FLEQShape?
    let frequencyText: String
    let gainText: String
    let isSelected: Bool
    let narrow: Bool
    let onSelect: () -> Void

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Text("\(band.id + 1)")
                    .font(.caption.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(band.enabled ? FLEQTheme.darkInk : band.color.opacity(0.85))
                    .frame(width: 24, height: 24)
                    .background {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(band.enabled ? band.color : FLEQTheme.well)
                            .stroke(band.enabled ? Color.clear : band.color.opacity(0.55), lineWidth: 1)
                    }
                if let shape {
                    FLEQShapeIcon(shape: shape)
                        .foregroundStyle(band.color)
                        .frame(width: 19, height: 12)
                }
                if !narrow {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(frequencyText)
                            .font(.caption.weight(isSelected ? .bold : .semibold))
                            .foregroundStyle(FLEQTheme.textPrimary)
                            .monospacedDigit()
                            .lineLimit(1)
                        if shape?.hasGain == true && !gainText.isEmpty {
                            Text(gainText)
                                .font(.caption2)
                                .foregroundStyle(FLEQTheme.textSecondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                }
                if band.solo || band.dynamics {
                    HStack(spacing: 3) {
                        if band.solo {
                            Circle()
                                .fill(FLEQTheme.soloAmber)
                                .frame(width: 5, height: 5)
                                .accessibilityHidden(true)
                        }
                        if band.dynamics {
                            Circle()
                                .fill(FLEQTheme.dynamic)
                                .frame(width: 5, height: 5)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
            .padding(.horizontal, narrow ? 8 : 10)
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius + 1)
                    .fill(isSelected ? band.color.opacity(0.15) : FLEQTheme.panel)
                    .stroke(
                        isSelected ? band.color : FLEQTheme.border,
                        lineWidth: isSelected ? (differentiateWithoutColor ? 2.25 : 1.5) : 1
                    )
            }
            .opacity(band.enabled ? 1 : 0.5)
            .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius + 1))
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isSelected)
        .accessibilityLabel("Band \(band.id + 1), \(shape?.title ?? "EQ"), \(frequencyText)")
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityValue: String {
        var states = [band.enabled ? "On" : "Off"]
        if band.solo { states.append("Solo") }
        if band.dynamics { states.append("Dynamics on") }
        return states.joined(separator: ", ")
    }
}
