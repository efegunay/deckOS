import DeckCore
import SwiftUI

/// A tall fader beside the EQ curve for a whole plug-in value (gain scale, output level): drag up or down from
/// anywhere on it, the value moves with the finger from where it was. Sends 0...1 through the page's own control
/// (security.md K1).
struct FLEQRailFader: View {
    let name: String
    let text: String
    let value: Double?
    let enabled: Bool
    var tint: Color = .yellow
    /// The value the track marks with a line (100 %, 0 dB), 0...1.
    var mark: Double?
    let onChange: (FaderPhase, Double) -> Void

    /// The value when the drag began, and where it is now.
    @State private var start: Double?
    @State private var now: Double?
    @GestureState private var touching = false

    private var shown: Double { min(max(now ?? value ?? 0, 0), 1) }

    var body: some View {
        VStack(spacing: 6) {
            Text(name)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DeckStyle.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 12).fill(DeckStyle.well)
                    Rectangle()
                        .fill((enabled ? tint : DeckStyle.offFill).opacity(0.28))
                        .frame(height: h * shown)
                    if let mark {
                        Rectangle()
                            .fill(DeckStyle.secondaryText)
                            .frame(height: 1)
                            .offset(y: -h * min(max(mark, 0), 1))
                    }
                    Capsule()
                        .fill(enabled ? tint : DeckStyle.offFill)
                        .frame(height: 6)
                        .padding(.horizontal, 5)
                        .offset(y: -max(h - 6, 0) * shown)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint, lineWidth: start == nil ? 0 : 2))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2)
                    .updating($touching) { _, touching, _ in touching = true }
                    .onChanged { g in
                        guard enabled || start != nil else { return }
                        if start == nil {
                            let from = min(max(value ?? 0, 0), 1)
                            start = from
                            onChange(.begin, from)
                        }
                        guard let start else { return }
                        let v = min(max(start - Double(g.translation.height / max(h, 1)), 0), 1)
                        now = v
                        onChange(.change, v)
                    })
            }
            .frame(minWidth: 44)
            Text(text)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(enabled ? tint : DeckStyle.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        // A drag the system cancels still ends.
        .onChange(of: touching) { if !touching { finish() } }
        .onDisappear(perform: finish)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            guard enabled, start == nil else { return }
            let v = min(max(shown + (direction == .increment ? 0.02 : -0.02), 0), 1)
            onChange(.begin, v)
            onChange(.end, v)
        }
    }

    private func finish() {
        guard let start else { return }
        onChange(.end, now ?? start)
        self.start = nil
        now = nil
    }
}
