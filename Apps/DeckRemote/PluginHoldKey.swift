import SwiftUI

/// A key that acts while held: down when the finger lands, up when it lifts. VoiceOver toggles it.
struct PluginHoldKey: View {
    let title: String
    let enabled: Bool
    let onChange: (Bool) -> Void

    @GestureState private var touching = false
    @State private var down = false

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.subheadline.weight(.bold)).lineLimit(1)
            Text("hold").font(.caption).foregroundStyle(down ? Color.black.opacity(0.75) : DeckStyle.secondaryText)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 14)
        .frame(minWidth: 44, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 11).fill(down ? DeckStyle.warn : DeckStyle.well))
        .foregroundStyle(down ? Color.black : DeckStyle.text)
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
