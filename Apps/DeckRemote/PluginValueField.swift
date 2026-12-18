import DeckCore
import SwiftUI

/// A plug-in value as a recessed hardware readout field (integrations-design.md "Plug-in templates"): drag
/// sideways to change it, finer the further the finger moves off the field (`PluginScrub`); step buttons for exact
/// moves. Sends 0...1 through the page's own control (security.md K1).
struct PluginValueField: View {
    let name: String
    /// Optional fuller label announced by VoiceOver when `name` is abbreviated visually.
    var accessibilityTitle: String?
    let text: String
    /// A second line, such as a frequency's note.
    var detail: String = ""
    let value: Double?
    let enabled: Bool
    var tint: Color = FLEQTheme.accent
    var large = false
    /// One line, name and value side by side, for a plug-in's own settings in the compare bar.
    var compact = false
    /// Compact two-line readout for the floating band panel over the full-range curve.
    var dense = false
    let onChange: (FaderPhase, Double) -> Void
    /// The value `steps` nudges away (negative is down); nil hides the step buttons.
    var nudge: ((Int) -> Double?)?
    var nudgeLabels = (down: "Down", up: "Up")
    /// What the step buttons show, such as "◀ ½" or "− 0.5".
    var nudgeTitles = (down: "◀", up: "▶")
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
    private var isScrubbing: Bool { drag != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : dense ? 3 : 2) {
            if compact {
                compactContent
            } else if dense {
                denseContent
            } else {
                fullContent
            }
            bar
        }
        .padding(.horizontal, dense ? 10 : 12)
        .padding(.top, compact ? 7 : dense ? 7 : 4)
        .padding(.bottom, compact ? 7 : dense ? 8 : 10)
        .frame(maxWidth: .infinity, minHeight: FLEQTheme.minimumTouchTarget, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.fieldRadius)
                .fill(FLEQTheme.well)
                .stroke(isScrubbing ? tint : FLEQTheme.border, lineWidth: isScrubbing ? 1.5 : 1)
        }
        .shadow(color: isScrubbing ? tint.opacity(0.28) : .clear, radius: 8)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .contentShape(.rect(cornerRadius: FLEQTheme.fieldRadius))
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
        .opacity(enabled ? 1 : 0.42)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle ?? name)
        .accessibilityValue(detail.isEmpty ? text : "\(text), \(detail)")
        .accessibilityActions {
            if let snap { Button("Snap to note") { send(snap()) } }
        }
        .accessibilityAdjustableAction { direction in
            let steps = direction == .increment ? 1 : -1
            if let nudge {
                send(nudge(steps))
            } else if let shown {
                send(min(1, max(0, shown + Double(steps) * 0.02)))
            }
        }
    }

    private var compactContent: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(0.5)
                .foregroundStyle(FLEQTheme.textMuted)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(text)
                .font(.subheadline.bold())
                .foregroundStyle(FLEQTheme.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private var denseContent: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(name)
                        .font(.caption.weight(.semibold))
                        .tracking(0.5)
                        .foregroundStyle(FLEQTheme.textMuted)
                        .lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(tint.opacity(0.9))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                Text(text)
                    .font(.callout.bold())
                    .foregroundStyle(FLEQTheme.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            if snap != nil {
                Button("Snap to note", systemImage: "music.note") { send(snap?()) }
                    .labelStyle(.iconOnly)
                    .modifier(StepStyle(enabled: enabled, tint: tint))
            }
        }
    }

    /// Name and step buttons, the value, then the detail line.
    @ViewBuilder private var fullContent: some View {
        HStack(alignment: .center, spacing: 4) {
            Text(name)
                .font(.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(FLEQTheme.textMuted)
                .lineLimit(1)
            Spacer(minLength: 4)
            if nudge != nil {
                stepButton(-1, nudgeTitles.down, nudgeLabels.down)
                stepButton(1, nudgeTitles.up, nudgeLabels.up)
            }
            if snap != nil {
                Button("Snap to note", systemImage: "music.note") { send(snap?()) }
                    .labelStyle(.iconOnly)
                    .modifier(StepStyle(enabled: enabled, tint: tint))
            }
        }
        Text(text)
            .font(large ? .title2.bold() : .title3.bold())
            .foregroundStyle(FLEQTheme.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        Text(detail.isEmpty ? " " : detail)
            .font(.caption)
            .foregroundStyle(detail.isEmpty ? Color.clear : tint.opacity(0.85))
            .monospacedDigit()
            .lineLimit(1)
    }

    /// Precision illuminated meter track along the bottom of the readout.
    private var bar: some View {
        Capsule()
            .fill(Color.white.opacity(0.08))
            .frame(height: 3.5)
            .overlay(alignment: .leading) {
                if let shown {
                    GeometryReader { g in
                        Capsule()
                            .fill(enabled ? tint : FLEQTheme.textMuted)
                            .frame(width: max(3, g.size.width * shown))
                            .shadow(color: enabled ? tint.opacity(0.55) : .clear, radius: 3)
                    }
                }
            }
            .padding(.top, compact || dense ? 2 : 4)
    }

    private func stepButton(_ steps: Int, _ title: String, _ label: String) -> some View {
        Button { send(nudge?(steps)) } label: { Text(title).monospacedDigit() }
            .modifier(StepStyle(enabled: enabled, tint: tint))
            .accessibilityLabel(label)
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

/// The small step and snap buttons of a value field: a 44 pt touch target around a crisp recessed keycap.
private struct StepStyle: ViewModifier {
    let enabled: Bool
    let tint: Color

    func body(content: Content) -> some View {
        content
            .font(.caption.weight(.semibold))
            .foregroundStyle(FLEQTheme.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(minWidth: 30, minHeight: 28)
            .background {
                RoundedRectangle(cornerRadius: 7)
                    .fill(FLEQTheme.control)
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .disabled(!enabled)
    }
}
