import SwiftUI

/// Compact segmented control in the iPad EQ header switching between Variant A ("Classic") and Variant B
/// ("Full Curve"). Persisted by `FLEQView` in `@AppStorage("flEQDesign")`.
struct FLEQDesignSwitch: View {
    @Binding var design: FLEQDesign

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        ViewThatFits(in: .horizontal) {
            segments(compact: false)
            segments(compact: true)
        }
        .padding(3)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius + 2)
                .fill(FLEQTheme.well)
                .stroke(FLEQTheme.border, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("EQ layout design")
    }

    private func segments(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(FLEQDesign.allCases) { option in
                let isSelected = design == option
                Button {
                    select(option)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: option.symbol)
                            .font(.caption.bold())
                            .accessibilityHidden(true)
                        Text(compact ? option.shortTitle : option.title)
                            .font(.footnote.weight(isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? FLEQTheme.textPrimary : FLEQTheme.textSecondary)
                    .padding(.horizontal, compact ? 9 : 11)
                    .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
                    .background {
                        RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius - 1)
                            .fill(isSelected ? FLEQTheme.controlActive : Color.clear)
                            .stroke(
                                isSelected ? FLEQTheme.accent.opacity(differentiateWithoutColor ? 0.9 : 0.6) : Color.clear,
                                lineWidth: isSelected ? 1.25 : 0
                            )
                    }
                    .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius - 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.accessibilityName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func select(_ option: FLEQDesign) {
        if reduceMotion {
            design = option
        } else {
            withAnimation(.snappy(duration: 0.2)) {
                design = option
            }
        }
    }
}
