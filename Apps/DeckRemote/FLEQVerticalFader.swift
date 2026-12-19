import DeckCore
import SwiftUI

/// Vertical fader column for the wide EQ band editor (variant A, FLStudioEQ.swift, protocol.md 6.2, 7.5):
/// value readout on top, relative vertical fader track in the middle (scaled by Fine 1/4x),
/// and step buttons underneath. Display only: sends 0...1 through the page's own control ID (security.md K1).
struct FLEQVerticalFader: View {
    struct StepAction: Identifiable {
        let id: String
        let title: String
        /// Title shown when the button spans a full row in the two-row compact button layout.
        var expandedTitle: String?
        let systemImage: String?
        let accessibilityLabel: String
        /// Optional tinted style (e.g. the snap-to-note button in variant A).
        var accentTint: Color? = nil
        let target: () -> Double?
    }

    let title: String
    /// Optional pill badge replacing the plain uppercase title (e.g. RANGE's "DYN ON" header badge).
    var badgeTitle: String? = nil
    var badgeActive = false
    let valueText: String
    /// Second line under the value (e.g. musical note for frequency, octave width for Q, "Range" for dynamic range).
    let detail: String
    let value: Double?
    let enabled: Bool
    let tint: Color
    /// Optional persistent outline around the whole fader card (cyan on active RANGE).
    var cardOutline: Color? = nil
    /// Outline of the fader cap (white for FREQ/GAIN/Q, cyan for RANGE).
    var thumbOutline: Color = .white
    /// Scales drag deltas to 1/4x when active.
    let fine: Bool
    /// Normalized 0...1 center for bipolar fill (0 dB on Gain / Dynamic Range); nil fills from bottom.
    var bipolarCenter: Double?
    /// Normalized 0...1 reference mark (0 dB or Q = 1.0) and double-tap reset target.
    var referenceValue: Double?
    /// True puts step buttons on two aligned rows so narrower columns never truncate text.
    var compactButtons = false
    /// True when a parent vertical ScrollView wraps the fader (Split View), scoping high-priority drag to the track.
    var inVerticalScroll = false
    let steps: [StepAction]
    let onChange: (FaderPhase, Double) -> Void

    @State private var drag: Drag?
    @State private var sent: Double?
    @State private var vertical: Bool?
    @GestureState private var touching = false
    @Environment(\.colorScheme) private var colorScheme

    private struct Drag: Equatable {
        var start: Double
        var now: Double
        var scale: Double
    }

    private static let knobWidth: CGFloat = 50
    private static let knobHeight: CGFloat = 32

    private var shown: Double? { drag?.now ?? sent ?? value }

    var body: some View {
        VStack(spacing: 4) {
            header
            track
            stepButtons
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(DeckStyle.groove.opacity(0.65)))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(drag != nil ? tint : (cardOutline ?? Color.clear),
                        lineWidth: drag != nil ? 2 : (cardOutline != nil ? 1.5 : 0))
        )
        .opacity(enabled || drag != nil ? 1 : 0.45)
        .onChange(of: touching) { if !touching { finish() } }
        .onChange(of: enabled) { if !enabled { finish() } }
        // Cancelled or vanished mid-drag: always finish with `end` (protocol.md 6.2, 6.4, security.md K7).
        .onDisappear(perform: finish)
        .onChange(of: value) { sent = nil }
        .task(id: sent) {
            guard sent != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            sent = nil
        }
        .sensoryFeedback(.selection, trigger: referenceHit) { _, hit in hit && drag != nil }
    }

    private var referenceHit: Bool {
        guard let ref = referenceValue, let now = drag?.now else { return false }
        return abs(now - ref) < 0.0005
    }

    private var header: some View {
        VStack(spacing: 2) {
            if let badgeTitle {
                Text(badgeTitle)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(badgeActive ? Color.black : DeckStyle.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(badgeActive ? tint : DeckStyle.well))
                    .fixedSize(horizontal: true, vertical: false)
            } else {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DeckStyle.secondaryText)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Text(valueText.isEmpty ? "—" : valueText)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(enabled ? (badgeTitle != nil && badgeActive ? tint : DeckStyle.text) : DeckStyle.secondaryText)
                .fixedSize(horizontal: true, vertical: false)
            Text(detail.isEmpty ? " " : detail)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(DeckStyle.secondaryText)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity)
    }

    private var thumbFill: Color {
        if !enabled { return DeckStyle.offFill }
        return colorScheme == .dark ? Color(white: 0.2) : Color.white
    }

    private var track: some View {
        GeometryReader { geo in
            let travel = max(geo.size.height - Self.knobHeight, 1)
            let level = shown ?? referenceValue ?? 0.5
            let thumbY = (1 - level) * travel
            let thumbCenterY = thumbY + Self.knobHeight / 2
            let trackHeight = max(geo.size.height - Self.knobHeight, 8)

            ZStack(alignment: .top) {
                ForEach([0.25, 0.5, 0.75], id: \.self) { mark in
                    Capsule()
                        .fill(DeckStyle.separator.opacity(0.4))
                        .frame(width: 24, height: 1)
                        .offset(y: (1 - mark) * travel + Self.knobHeight / 2)
                }

                Capsule()
                    .fill(DeckStyle.well.opacity(0.65))
                    .overlay(Capsule().stroke(DeckStyle.separator.opacity(0.35), lineWidth: 1))
                    .frame(width: 10, height: trackHeight)
                    .offset(y: Self.knobHeight / 2)

                if let shown {
                    fillBar(shown: shown, travel: travel, thumbCenterY: thumbCenterY, height: geo.size.height)
                }

                if let ref = referenceValue {
                    let refY = (1 - ref) * travel + Self.knobHeight / 2 - 1
                    Capsule()
                        .fill(DeckStyle.secondaryText.opacity(0.75))
                        .frame(width: 32, height: 2)
                        .offset(y: refY)
                }

                if shown != nil {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(thumbFill)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(enabled ? thumbOutline : DeckStyle.separator, lineWidth: 1.5)
                        )
                        .overlay {
                            Capsule()
                                .fill(enabled ? tint : DeckStyle.secondaryText)
                                .frame(width: 22, height: 3)
                        }
                        .frame(width: Self.knobWidth, height: Self.knobHeight)
                        .offset(y: thumbY)
                }
            }
            .frame(maxWidth: inVerticalScroll ? 60 : .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard enabled, let ref = referenceValue else { return }
                sendSingle(ref)
            }
            // Relative vertical drag: resting on the fader never jumps the parameter.
            // Uses `.gesture` normally; only prioritizes vertical drag on the 60 pt track column when
            // enclosed in a Split View vertical ScrollView (no horizontal ScrollView wraps faders).
            .modifier(FaderTrackGesture(
                highPriority: inVerticalScroll,
                gesture: DragGesture(minimumDistance: 4)
                    .updating($touching) { _, touching, _ in touching = true }
                    .onChanged { g in
                        if vertical == nil {
                            vertical = abs(g.translation.height) >= abs(g.translation.width)
                        }
                        guard drag != nil || (enabled && vertical == true) else { return }
                        let start = drag?.start ?? shown ?? referenceValue ?? 0.5
                        let scale = drag?.scale ?? (fine ? 0.25 : 1)
                        let first = drag == nil
                        var v = min(1, max(0, start - Double(g.translation.height) / Double(travel) * scale))
                        if !fine, let ref = referenceValue, abs(v - ref) < 0.01 { v = ref }
                        drag = Drag(start: start, now: v, scale: scale)
                        onChange(first ? .begin : .change, v)
                    }
            ))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: Self.knobWidth, minHeight: 56, maxHeight: .infinity)
        .allowsHitTesting(enabled || drag != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail.trimmingCharacters(in: .whitespaces).isEmpty ? valueText : "\(valueText), \(detail)")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            let target = direction == .increment ? steps.last?.target() : steps.first?.target()
            if let v = target {
                sendSingle(v)
            } else if let shown {
                sendSingle(min(1, max(0, shown + (direction == .increment ? 0.02 : -0.02))))
            }
        }
    }

    @ViewBuilder
    private func fillBar(shown: Double, travel: CGFloat, thumbCenterY: CGFloat, height: CGFloat) -> some View {
        if let center = bipolarCenter {
            let centerY = (1 - center) * travel + Self.knobHeight / 2
            let top = min(centerY, thumbCenterY)
            let barHeight = max(abs(thumbCenterY - centerY), 2)
            Capsule()
                .fill(enabled ? tint : DeckStyle.offFill)
                .frame(width: 10, height: barHeight)
                .offset(y: top)
        } else {
            let bottomY = height - Self.knobHeight / 2
            let barHeight = max(bottomY - thumbCenterY, 0)
            Capsule()
                .fill(enabled ? tint : DeckStyle.offFill)
                .frame(width: 10, height: barHeight)
                .offset(y: thumbCenterY)
        }
    }

    @ViewBuilder private var stepButtons: some View {
        if compactButtons {
            if steps.count == 3 {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        stepButton(steps[0], expanded: false)
                        stepButton(steps[2], expanded: false)
                    }
                    stepButton(steps[1], expanded: true)
                }
            } else {
                VStack(spacing: 4) {
                    ForEach(steps) { step in
                        stepButton(step, expanded: true)
                    }
                }
            }
        } else {
            HStack(spacing: 2) {
                ForEach(steps) { step in
                    stepButton(step, expanded: false)
                }
            }
        }
    }

    private func stepButton(_ step: StepAction, expanded: Bool) -> some View {
        let shownTitle = expanded ? (step.expandedTitle ?? step.title) : step.title
        let accent = enabled ? step.accentTint : nil
        return Button {
            sendSingle(step.target())
        } label: {
            Group {
                if let symbol = step.systemImage {
                    if expanded || !shownTitle.isEmpty {
                        Label(shownTitle, systemImage: symbol)
                    } else {
                        Label(step.accessibilityLabel, systemImage: symbol)
                            .labelStyle(.iconOnly)
                    }
                } else {
                    Text(shownTitle)
                }
            }
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(accent ?? (enabled ? DeckStyle.text : DeckStyle.secondaryText))
            .padding(.horizontal, 4)
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(accent.map { $0.opacity(0.2) } ?? DeckStyle.surface)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(step.accessibilityLabel)
    }

    private func sendSingle(_ v: Double?) {
        guard enabled, drag == nil, let v else { return }
        let clamped = min(1, max(0, v))
        sent = clamped
        onChange(.begin, clamped)
        onChange(.end, clamped)
    }

    private func finish() {
        vertical = nil
        guard let v = drag?.now else { return }
        sent = v
        drag = nil
        onChange(.end, v)
    }
}

private struct FaderTrackGesture<G: Gesture>: ViewModifier {
    let highPriority: Bool
    let gesture: G

    func body(content: Content) -> some View {
        if highPriority {
            content.highPriorityGesture(gesture)
        } else {
            content.gesture(gesture)
        }
    }
}
