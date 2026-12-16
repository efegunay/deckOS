import DeckCore
import SwiftUI

/// A plug-in value as a large field (integrations-design.md "Plug-in templates", shared by every template): drag
/// sideways to change it, finer the further the finger moves off the field (`PluginScrub`); step buttons for exact
/// moves. Sends 0...1 through the page's own control (security.md K1).
struct PluginValueField: View {
    let name: String
    let text: String
    /// A second line, such as a frequency's note.
    var detail: String = ""
    let value: Double?
    let enabled: Bool
    var tint: Color = DeckStyle.accent
    var large = false
    let onChange: (FaderPhase, Double) -> Void
    /// The value `steps` nudges away (negative is down); nil hides the step buttons.
    var nudge: ((Int) -> Double?)?
    var nudgeLabels = (down: "Down", up: "Up")
    /// Snap to the nearest note, for frequencies.
    var snap: (() -> Double?)?

    @State private var drag: Drag?
    @State private var sent: Double?
    @State private var size: CGSize = .zero
    @GestureState private var touching = false

    private struct Drag: Equatable {
        var now: Double
        var lastX: CGFloat
    }

    private var shown: Double? { drag?.now ?? sent ?? value }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DeckStyle.secondaryText)
                        .lineLimit(1)
                    Text(text)
                        .font(large ? .title3.weight(.bold) : .headline)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption2)
                            .foregroundStyle(DeckStyle.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 2)
                if nudge != nil {
                    stepButton(-1, "chevron.left", nudgeLabels.down)
                    stepButton(1, "chevron.right", nudgeLabels.up)
                }
                if snap != nil {
                    Button("Snap to note", systemImage: "music.note") { send(snap?()) }
                        .labelStyle(.iconOnly)
                        .modifier(StepStyle(enabled: enabled))
                }
            }
            Capsule()
                .fill(DeckStyle.surface)
                .frame(height: 3)
                .overlay(alignment: .leading) {
                    if let shown {
                        GeometryReader { g in
                            Capsule()
                                .fill(enabled ? tint : DeckStyle.offFill)
                                .frame(width: g.size.width * shown)
                        }
                    }
                }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(DeckStyle.well))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint, lineWidth: drag == nil ? 0 : 2))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 4)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged(scrub))
        .onChange(of: touching) { if !touching { finish() } }
        .onDisappear(perform: finish)
        .onChange(of: value) { sent = nil }
        .task(id: sent) {
            guard sent != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            sent = nil
        }
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(detail.isEmpty ? text : "\(text), \(detail)")
        .accessibilityActions {
            if let snap { Button("Snap to note") { send(snap()) } }
        }
        .accessibilityAdjustableAction { direction in
            let steps = direction == .increment ? 1 : -1
            if let nudge { send(nudge(steps)) } else if let shown { send(min(1, max(0, shown + Double(steps) * 0.02))) }
        }
    }

    private func stepButton(_ steps: Int, _ symbol: String, _ label: String) -> some View {
        Button(label, systemImage: symbol) { send(nudge?(steps)) }
            .labelStyle(.iconOnly)
            .modifier(StepStyle(enabled: enabled))
    }

    /// A step or a snap: one begin and end, like a pick.
    private func send(_ v: Double?) {
        guard enabled, drag == nil, let v else { return }
        sent = v
        onChange(.begin, v)
        onChange(.end, v)
    }

    private func scrub(_ g: DragGesture.Value) {
        guard drag != nil || enabled, let start = drag?.now ?? shown else { return }
        let first = drag == nil
        let lastX = drag?.lastX ?? g.startLocation.x
        // How far the finger is above or below the field.
        let off = max(0, abs(g.location.y - size.height / 2) - size.height / 2)
        let v = min(1, max(0, start + PluginScrub.delta(dx: g.location.x - lastX, width: size.width, offField: off)))
        drag = Drag(now: v, lastX: g.location.x)
        onChange(first ? .begin : .change, v)
    }

    private func finish() {
        guard let v = drag?.now else { return }
        sent = v
        drag = nil
        onChange(.end, v)
    }
}

/// The small step and snap buttons of a value field: a 44 pt target around a small chip.
private struct StepStyle: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DeckStyle.text)
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(DeckStyle.surface))
            .frame(width: 34, height: 44)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .disabled(!enabled)
    }
}
