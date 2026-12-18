import SwiftUI

/// Illuminated studio toggle keycap for the EQ page (band ON, SOLO, DYN, global Bypass, Auto Gain,
/// Track Solo, Spectrum). Guarantees a 44 pt touch target and non-color state feedback.
struct FLEQToggleButton: View {
    let title: String
    var symbol: String?
    var iconOnly = false
    let isOn: Bool
    let tint: Color
    var showsLED = true
    var enabled = true
    var accessibilityTitle: String?
    let action: () -> Void

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if showsLED && !iconOnly {
                    Circle()
                        .fill(isOn ? tint : FLEQTheme.textMuted.opacity(0.45))
                        .frame(width: 6, height: 6)
                        .shadow(color: isOn ? tint.opacity(0.8) : .clear, radius: 4)
                        .accessibilityHidden(true)
                }
                if let symbol {
                    Image(systemName: symbol)
                        .font(.footnote.bold())
                        .accessibilityHidden(true)
                }
                if !iconOnly {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isOn ? tint : FLEQTheme.textSecondary)
            .padding(.horizontal, iconOnly ? 0 : 11)
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                    .fill(isOn ? tint.opacity(0.16) : FLEQTheme.control)
                    .stroke(borderStyle, lineWidth: borderWidth)
            }
            .overlay(alignment: .bottom) {
                if isOn && (iconOnly || differentiateWithoutColor) {
                    Capsule()
                        .fill(tint)
                        .frame(width: iconOnly ? 16 : 22, height: 2.5)
                        .padding(.bottom, 4)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isOn)
        .accessibilityLabel(accessibilityTitle ?? title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var borderStyle: Color {
        isOn ? tint.opacity(0.75) : FLEQTheme.border
    }

    private var borderWidth: CGFloat {
        isOn ? (differentiateWithoutColor ? 1.75 : 1.25) : 1
    }
}
