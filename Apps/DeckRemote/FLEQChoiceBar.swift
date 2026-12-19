import SwiftUI

/// A few choices side by side, one tap each (a band's stereo placement on the EQ page): the plug-in's own menu
/// laid open.
struct FLEQChoiceBar: View {
    let name: String
    let labels: [String]
    let selected: Int?
    let enabled: Bool
    /// Equal widths across the bar (iPhone) or as wide as each label (iPad).
    var fills = false
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(labels.enumerated()), id: \.element) { i, label in
                let on = i == selected
                Button { pick(i) } label: {
                    Text(label)
                        .font(.footnote.weight(on ? .semibold : .regular))
                        .foregroundStyle(on ? Color.white : DeckStyle.secondaryText)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: fills ? .infinity : nil, minHeight: 38)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? DeckStyle.offFill : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}
