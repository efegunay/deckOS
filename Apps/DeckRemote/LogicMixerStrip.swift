import DeckCore
import SwiftUI

/// A channel strip in Logic's own order (layout B, integrations-design.md "Channel strip"): pan knob, volume and
/// peak, fader with meter, M and S, R, and the name at the bottom, outlined when selected. Stereo Out has no pan,
/// keys or meter: Mackie Control has none for it. Display only: every part sends its own control ID (K1).
struct LogicMixerStrip: View {
    let metrics: FLStripMetrics
    let name: String
    /// Logic's 0...1 fader, `unity` its 0 dB.
    let volume: Double
    let unity: Double
    /// dB worked out from the fader, such as "-3.2".
    let valueText: String
    /// The highest meter step of the last seconds, in dB; nil while quiet.
    let peakText: String?
    let levels: [Double]
    let selected: Bool
    /// Nil for Stereo Out.
    let pan: LogicPanKnob.Model?
    /// Mute, solo, record; empty for Stereo Out.
    let switches: [FLStripSwitch]
    let enabled: Bool
    let onVolume: (FaderPhase, Double) -> Void
    let onSelect: (() -> Void)?

    @State private var drag: (start: Double, now: Double)?
    @State private var sent: Double?
    @GestureState private var touching = false
    /// Set by the touch's first move and kept until it ends: a swipe that turns later never
    /// takes the control (like `FLSlider`).
    @State private var vertical: Bool?

    private static let accessibilityStep = 0.04
    private var muted: Bool { switches.contains { $0.kind == .mute && $0.on } }
    private var shown: Double { drag?.now ?? sent ?? volume }

    var body: some View {
        VStack(spacing: metrics.short ? 4 : 8) {
            if let pan { LogicPanKnob(model: pan, short: metrics.short) } else {
                Color.clear.frame(height: metrics.short ? LogicPanKnob.shortSize : LogicPanKnob.height)
            }
            values
            HStack(spacing: FLStripMetrics.gap) {
                fader
                if !switches.isEmpty {
                    FLMeter(levels: muted ? [] : levels, barWidth: metrics.meterBar, spacing: 2)
                        .padding(.vertical, metrics.knob.height / 2)
                }
            }
            .frame(maxHeight: .infinity)
            LogicStripKeys(name: name, switches: switches, short: metrics.short).equatable()
            nameBar
        }
        .padding(.top, metrics.short ? 6 : 10)
        .padding(.horizontal, metrics.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous).fill(DeckStyle.surface))
        .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
                    .strokeBorder(DeckStyle.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .opacity(enabled ? 1 : 0.5)
        .allowsHitTesting(enabled || drag != nil)
        .onChange(of: touching) { if !touching { finish() } }
        .onDisappear(perform: finish)
        .onChange(of: volume) { sent = nil }
        .task(id: sent) {
            guard sent != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            sent = nil
        }
        // Only under the finger: automation or the Mac's mouse passing 0 dB stays silent.
        .sensoryFeedback(.selection, trigger: shown == unity) { _, new in new && drag != nil }
    }

    /// Volume in dB and the peak, side by side like Logic's two boxes.
    private var values: some View {
        HStack(spacing: 3) {
            box(valueText, DeckStyle.text)
            if !switches.isEmpty { box(peakText ?? "\u{2013}", peakText == "0.0" ? DeckStyle.danger : DeckStyle.warn) }
        }
        .font((metrics.short ? Font.caption : .footnote).weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityHidden(true)
    }

    private func box(_ text: String, _ color: Color) -> some View {
        Text(text)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: metrics.short ? 20 : 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(DeckStyle.well))
    }

    private var nameBar: some View {
        Button { onSelect?() } label: {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? .white : DeckStyle.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: metrics.short ? 32 : 44)
                .background(selected ? DeckStyle.accent : DeckStyle.well)
                .padding(.horizontal, -metrics.padding)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onSelect == nil)
        .accessibilityLabel(onSelect == nil ? name : "\(DynamicText.select) \(name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func finish() {
        vertical = nil
        guard let v = drag?.now else { return }
        sent = v
        drag = nil
        onVolume(.end, v)
    }

    private func set(_ v: Double) {
        let v = min(1, max(0, v))
        sent = v
        onVolume(.begin, v)
        onVolume(.end, v)
    }

    private var fader: some View {
        GeometryReader { geo in
            let travel = max(geo.size.height - metrics.knob.height, 1)
            let y = (1 - shown) * travel
            ZStack(alignment: .top) {
                Capsule().fill(DeckStyle.well).frame(width: 6)
                // The 0 dB notch.
                Capsule()
                    .fill(Color(uiColor: .systemGray2))
                    .frame(width: 22, height: 2)
                    .offset(y: (1 - unity) * travel + metrics.knob.height / 2 - 1)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(white: 0.92))
                    .overlay(Capsule().fill(Color.black.opacity(0.5)).frame(height: 2).padding(.horizontal, 6))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: metrics.knob.width, height: metrics.knob.height)
                    .offset(y: y)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { set(unity) }
            .gesture(DragGesture(minimumDistance: 4)
                .updating($touching) { _, touching, _ in touching = true }
                .onChanged { g in
                    if vertical == nil { vertical = abs(g.translation.height) > abs(g.translation.width) }
                    guard drag != nil || vertical == true else { return }
                    let start = drag?.start ?? shown
                    let first = drag == nil
                    var v = min(1, max(0, start - g.translation.height / travel))
                    if abs(v - unity) < 0.012 { v = unity }
                    drag = (start, v)
                    onVolume(first ? .begin : .change, v)
                })
        }
        .frame(width: metrics.knob.width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) volume")
        .accessibilityValue("\(valueText) dB")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            set(shown + (direction == .increment ? Self.accessibilityStep : -Self.accessibilityStep))
        }
    }
}

/// Logic's pan knob: an up or down drag turns it, a double tap centres it.
struct LogicPanKnob: View {
    struct Model {
        /// 0...1, the middle is centre.
        let value: Double
        /// "L20", "C", "R10".
        let text: String
        let name: String
        let enabled: Bool
        let onChange: (FaderPhase, Double) -> Void
    }

    static let height: CGFloat = 58
    static let centre = 64.0 / 127

    let model: Model
    let short: Bool
    @State private var drag: (start: Double, now: Double)?
    @State private var sent: Double?
    @GestureState private var touching = false
    /// Set by the touch's first move and kept until it ends: a swipe that turns later never
    /// takes the control (like `FLSlider`).
    @State private var vertical: Bool?

    private var shown: Double { drag?.now ?? sent ?? model.value }
    static let shortSize: CGFloat = 26
    private var size: CGFloat { short ? Self.shortSize : 36 }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().fill(DeckStyle.well)
                Capsule()
                    .fill(DeckStyle.text)
                    .frame(width: 2.5, height: size * 0.32)
                    .offset(y: -size * 0.22)
                    .rotationEffect(.degrees((shown - Self.centre) * 270))
            }
            .frame(width: size, height: size)
            if !short {
                Text(drag == nil ? model.text : Self.text(shown))
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: short ? size : Self.height)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            guard model.enabled else { return }
            sent = Self.centre
            model.onChange(.begin, Self.centre)
            model.onChange(.end, Self.centre)
        }
        .gesture(DragGesture(minimumDistance: 4)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { g in
                if vertical == nil { vertical = abs(g.translation.height) > abs(g.translation.width) }
                guard drag != nil || model.enabled && vertical == true else { return }
                let start = drag?.start ?? shown
                let first = drag == nil
                var v = min(1, max(0, start - g.translation.height / 160))
                if abs(v - Self.centre) < 0.01 { v = Self.centre }
                drag = (start, v)
                model.onChange(first ? .begin : .change, v)
            })
        .onChange(of: touching) { if !touching { finish() } }
        .onDisappear(perform: finish)
        .onChange(of: model.value) { sent = nil }
        .task(id: sent) {
            guard sent != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            sent = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.name) pan")
        .accessibilityValue(model.text)
        .accessibilityAdjustableAction { direction in
            guard model.enabled else { return }
            let v = min(1, max(0, shown + (direction == .increment ? 5.0 : -5.0) / 127))
            sent = v
            model.onChange(.begin, v)
            model.onChange(.end, v)
        }
    }

    private func finish() {
        vertical = nil
        guard let v = drag?.now else { return }
        sent = v
        drag = nil
        model.onChange(.end, v)
    }

    private static func text(_ value: Double) -> String {
        let pan = min(63, max(-64, Int((value * 127).rounded()) - 64))
        return pan == 0 ? "C" : pan < 0 ? "L\(-pan)" : "R\(pan)"
    }
}

/// M and S side by side, R under them, like Logic's strip.
private struct LogicStripKeys: View, Equatable {
    let name: String
    let switches: [FLStripSwitch]
    let short: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.short == b.short && a.switches.map(\.on) == b.switches.map(\.on)
            && a.switches.map { $0.press == nil } == b.switches.map { $0.press == nil }
    }

    var body: some View {
        if switches.isEmpty {
            // The keys' height (two rows of 32 or 44 pt and the gap): the faders line up.
            Color.clear.frame(height: short ? 32 + 4 + 32 : 44 + 6 + 44)
        } else {
            VStack(spacing: short ? 4 : 6) {
                HStack(spacing: short ? 4 : 6) {
                    key(.mute, "M")
                    key(.solo, "S")
                }
                key(.arm, "R")
            }
        }
    }

    @ViewBuilder private func key(_ kind: FLStudioSwitch, _ letter: String) -> some View {
        let on = switches.contains { $0.kind == kind && $0.on }
        if let press = switches.first(where: { $0.kind == kind })?.press {
            Button(action: press) {
                Text(letter)
                    .font(.body.weight(.bold))
                    .foregroundStyle(on ? (kind == .solo ? .black : .white) : DeckStyle.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: short ? 32 : 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill(kind, on)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(kind.title(on: on)) \(name)")
            .accessibilityAddTraits(on ? .isSelected : [])
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: short ? 32 : 44)
        }
    }

    /// Logic's colours: blue mute, yellow solo, red record.
    private func fill(_ kind: FLStudioSwitch, _ on: Bool) -> Color {
        guard on else { return DeckStyle.well }
        switch kind {
        case .mute: return DeckStyle.accent
        case .solo: return .yellow
        case .arm: return DeckStyle.danger
        }
    }
}
