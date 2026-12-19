import SwiftUI

/// A key that acts while held: down when the finger lands, up when it lifts. VoiceOver toggles it.
struct PluginHoldKey: View {
    let title: String
    /// Shows a small "hold" subtitle under compact titles such as "Original".
    var showHoldSubtitle = true
    /// Outlined warm amber style for the wide compare bar (variant A).
    var outlined = false
    let enabled: Bool
    let onChange: (Bool) -> Void

    @GestureState private var touching = false
    @State private var down = false

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.subheadline.weight(.bold)).lineLimit(1)
            if showHoldSubtitle {
                Text("hold").font(.caption).foregroundStyle(down ? Color.black.opacity(0.75) : DeckStyle.secondaryText)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 14)
        .frame(minWidth: 44, minHeight: 44)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(down ? DeckStyle.warn : (outlined ? DeckStyle.warn.opacity(0.12) : DeckStyle.well))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(DeckStyle.warn.opacity(outlined ? 0.75 : 0), lineWidth: 1.5)
        )
        .foregroundStyle(down ? Color.black : (outlined ? DeckStyle.warn : DeckStyle.text))
        .opacity(enabled ? 1 : 0.5)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).updating($touching) { _, touching, _ in touching = true })
        .onChange(of: touching) { set(touching) }
        .onDisappear { set(false) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(down ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { set(!down) }
    }

    private func set(_ on: Bool) {
        guard on != down, !on || enabled else { return }
        down = on
        onChange(on)
    }
}
