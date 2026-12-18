import DeckCore
import SwiftUI

/// The Plugin area of the FL Studio page (FLStudioPlugin.swift): eight knobs the user put on the plug-in in
/// front, the parameter moved last in FL Studio, the plug-ins of the selected channel and mixer track, and
/// presets. Display only: every part sends the page's own control IDs (security.md K1).
///
/// iPad: four by two knobs with a side column. iPhone upright: two by two knobs, a page at a time, with the
/// last moved parameter on top.
struct FLPluginView<AreaSwitch: View>: View {
    let view: RemoteViewState
    let connected: Bool
    let onFader: (DynamicSlot, FaderPhase, Double) -> Void
    let press: (DynamicSlot) -> Void
    /// Holds (true) or lets go of (false) a key: the EQ page holds its header while it shows the spectrum.
    let hold: (DynamicSlot, Bool) -> Void
    /// iPhone upright: four knobs at a time.
    let narrow: Bool
    /// iPad: the page's Mixer | Plugin switch, drawn here so the EQ page keeps one header row for its curve.
    let areaSwitch: AreaSwitch?
    @State private var secondPage = false
    /// The eight knobs instead of the EQ page of a plug-in that has one (FLEQView).
    @State private var showsKnobs = false

    private func state(_ part: FLPluginSlot) -> ControlState? { view.states[DynamicSlot.flStudioPlugin(part).controlID] }

    /// The plug-in has an EQ template (FLEQTemplate.all): the curve page.
    private var hasEQ: Bool { state(.eqHeader).map { $0.hidden != true } == true }

    var body: some View {
        if hasEQ && !showsKnobs {
            FLEQView(view: view, connected: connected, onFader: onFader, press: press, hold: hold, narrow: narrow,
                     showKnobs: { showsKnobs = true }, areaSwitch: areaSwitch)
        } else {
            knobsArea
        }
    }

    private var knobsArea: some View {
        VStack(spacing: DeckStyle.isPhone ? 10 : 14) {
            if let areaSwitch { areaSwitch }
            chips
            if narrow {
                pluginCard
                lastCard
                pageSwitch
                knobGrid(secondPage ? 4..<8 : 0..<4, columns: 2)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    knobGrid(0..<FLStudioPlugin.knobs, columns: 4)
                    VStack(spacing: 14) {
                        pluginCard
                        lastCard
                    }
                    .frame(width: DeckStyle.isPhone ? 220 : 280)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Plug-ins

    /// The selected channel's instrument and the selected mixer track's effects.
    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(0..<FLStudioPlugin.maxChips, id: \.self) { i in
                    if let s = state(.chip(i)), s.hidden != true {
                        chip(i, s)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ i: Int, _ s: ControlState) -> some View {
        let selected = s.active == true
        return Button { press(.flStudioPlugin(.chip(i))) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(s.title ?? "")
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                Text(s.subtitle ?? "")
                    .font(.caption2)
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Capsule().fill(selected ? DeckStyle.well : DeckStyle.surface))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!connected || s.enabled != true)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Name, named parameters and presets of the plug-in shown.
    private var pluginCard: some View {
        let header = state(.header)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if header?.active == true {
                    Circle().fill(DeckStyle.ok).frame(width: 7, height: 7)
                        .accessibilityLabel("Window open in FL Studio")
                }
                Text(header?.title ?? "")
                    .font(.headline)
                    .lineLimit(1)
            }
            Text("\(header?.subtitle ?? "0") parameters")
                .font(.caption)
                .foregroundStyle(DeckStyle.secondaryText)
            if hasEQ {
                Button("EQ Curve", systemImage: "waveform.path") { showsKnobs = false }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(DeckStyle.well))
                    .buttonStyle(.plain)
            }
            if state(.preset(next: true))?.hidden != true {
                HStack(spacing: 8) {
                    presetButton(next: false)
                    presetButton(next: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    private func presetButton(next: Bool) -> some View {
        let slot = FLPluginSlot.preset(next: next)
        return Button { press(.flStudioPlugin(slot)) } label: {
            Label(state(slot)?.title ?? "", systemImage: next ? "chevron.right" : "chevron.left")
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule().fill(DeckStyle.well))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!connected || state(slot)?.enabled != true)
    }

    // MARK: Last moved

    /// The parameter moved last in FL Studio: turned here too, or put on a knob.
    private var lastCard: some View {
        let last = state(.lastTouched)
        let put = state(.put)
        return Group {
            if let last, last.hidden != true {
                HStack(spacing: 12) {
                    FLKnobDial(value: last.value, text: last.subtitle ?? "", name: last.title ?? "",
                                 enabled: connected && last.enabled == true, size: narrow ? 44 : 64,
                                 onChange: { onFader(.flStudioPlugin(.lastTouched), $0, $1) })
                        .id("last.\(last.title ?? "")")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last moved")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DeckStyle.secondaryText)
                        Text(last.title ?? "")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(last.subtitle ?? "")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(DeckStyle.secondaryText)
                    }
                    Spacer(minLength: 0)
                    if let put, put.hidden != true {
                        Button { press(.flStudioPlugin(.put)) } label: {
                            Text("Put on \(put.title ?? "")")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(Capsule().fill(DeckStyle.well))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!connected || put.enabled != true)
                    }
                }
            } else {
                Text("Move a knob in FL Studio to see it here.")
                    .font(.caption)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    // MARK: Knobs

    private var pageSwitch: some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { second in
                let selected = secondPage == second
                Button { secondPage = second } label: {
                    Text(second ? "5-8" : "1-4")
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(selected ? DeckStyle.well : .clear).padding(.vertical, 4))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Knobs \(second ? "5-8" : "1-4")")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(Capsule().fill(DeckStyle.surface))
    }

    private func knobGrid(_ knobs: Range<Int>, columns: Int) -> some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(Array(stride(from: knobs.lowerBound, to: knobs.upperBound, by: columns)), id: \.self) { row in
                GridRow {
                    ForEach(row..<min(row + columns, knobs.upperBound), id: \.self) { i in
                        knobCell(i)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func knobCell(_ i: Int) -> some View {
        let s = state(.knob(i))
        let learn = state(.learn(i))
        return VStack(spacing: 6) {
            if let s, s.hidden != true {
                Text(s.title ?? "")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                FLKnobDial(value: s.value, text: s.subtitle ?? "", name: s.title ?? "",
                             enabled: connected && s.enabled == true, size: DeckStyle.isPhone ? 64 : 84,
                             onChange: { onFader(.flStudioPlugin(.knob(i)), $0, $1) })
                    // Another parameter on this knob is another control: a drag never carries over.
                    .id("knob.\(i).\(s.title ?? "")")
                Text(s.subtitle ?? "")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
            } else if let learn, learn.hidden != true {
                Text("Knob \(i + 1)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DeckStyle.secondaryText)
                Button { press(.flStudioPlugin(.learn(i))) } label: {
                    Text(learn.title ?? "")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: DeckStyle.isPhone ? 64 : 84, height: DeckStyle.isPhone ? 64 : 84)
                        .background(Circle().strokeBorder(DeckStyle.separator, style: StrokeStyle(lineWidth: 2, dash: [4, 4])))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!connected || learn.enabled != true)
                .accessibilityLabel("Learn knob \(i + 1)")
                .accessibilityHint("Puts the parameter moved last in FL Studio on this knob")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }
}

/// A knob drawn by deckOS: a 270° arc. `value` nil: FL Studio does not say where a VST parameter is until it has
/// been moved, so the ring is empty and the first drag starts where the finger is on the arc.
struct FLKnobDial: View {
    let value: Double?
    let text: String
    let name: String
    let enabled: Bool
    let size: CGFloat
    let onChange: (FaderPhase, Double) -> Void
    @State private var drag: (start: Double, now: Double)?
    @State private var sent: Double?
    @GestureState private var touching = false

    private var shown: Double? { drag?.now ?? sent ?? value }
    private static let sweep = 0.75

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: Self.sweep)
                .stroke(DeckStyle.well, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                .rotationEffect(.degrees(135))
            if let shown {
                Circle()
                    .trim(from: 0, to: Self.sweep * shown)
                    .stroke(enabled ? DeckStyle.accent : DeckStyle.offFill,
                            style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Capsule()
                    .fill(DeckStyle.text)
                    .frame(width: 3, height: size * 0.22)
                    .offset(y: -size * 0.2)
                    .rotationEffect(.degrees((shown - 0.5) * 270))
            } else {
                Text("?")
                    .font(.headline)
                    .foregroundStyle(DeckStyle.secondaryText)
            }
        }
        .padding(size * 0.05)
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 2)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { g in
                guard drag != nil || enabled else { return }
                // Unknown: the finger's place on the arc says where to start.
                let start = drag?.start ?? shown ?? Self.angleValue(g.startLocation, size: size)
                let first = drag == nil
                let v = min(1, max(0, start - g.translation.height / 200))
                drag = (start, v)
                onChange(first ? .begin : .change, v)
            })
        .onChange(of: touching) { if !touching { finish() } }
        .onDisappear(perform: finish)
        .onChange(of: value) { sent = nil }
        .task(id: sent) {
            guard sent != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            sent = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(text.isEmpty ? shown.map { "\(Int(($0 * 100).rounded())) %" } ?? "unknown" : text)
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            let v = min(1, max(0, (shown ?? 0.5) + (direction == .increment ? 0.02 : -0.02)))
            sent = v
            onChange(.begin, v)
            onChange(.end, v)
        }
    }

    private func finish() {
        guard let v = drag?.now else { return }
        sent = v
        drag = nil
        onChange(.end, v)
    }

    /// 0 at the arc's start (bottom left), 1 at its end (bottom right).
    static func angleValue(_ point: CGPoint, size: CGFloat) -> Double {
        let dx = point.x - size / 2, dy = point.y - size / 2
        // Clockwise from straight down, 0...360.
        var degrees = atan2(-dx, dy) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return min(1, max(0, (degrees - 45) / 270))
    }
}
