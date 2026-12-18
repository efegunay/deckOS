import SwiftUI

/// A key that acts while held: down when the finger lands, up when it lifts. VoiceOver toggles it.
struct PluginHoldKey: View {
    let title: String
    let enabled: Bool
    let onChange: (Bool) -> Void

    @GestureState private var touching = false
    @State private var down = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(down ? FLEQTheme.darkInk : FLEQTheme.bypassCoral.opacity(0.65))
                .frame(width: 6, height: 6)
                .shadow(color: down ? .clear : FLEQTheme.bypassCoral.opacity(0.6), radius: 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.footnote.bold())
                    .lineLimit(1)
                Text("HOLD")
                    .font(.caption2.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(down ? FLEQTheme.darkInk.opacity(0.75) : FLEQTheme.textMuted)
            }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                .fill(down ? FLEQTheme.bypassCoral : FLEQTheme.control)
                .stroke(down ? FLEQTheme.bypassCoral : FLEQTheme.border, lineWidth: 1)
        }
        .foregroundStyle(down ? FLEQTheme.darkInk : FLEQTheme.textPrimary)
        .opacity(enabled ? 1 : 0.42)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: down)
        .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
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
