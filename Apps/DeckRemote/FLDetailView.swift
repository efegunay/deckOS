import DeckCore
import SwiftUI

/// Volume, pan, stereo width, effects and sends of the track selected in FL Studio (protocol.md 7.5):
/// a window over the mixer on the iPad, a sheet on the iPhone. Display only, like the mixer: every
/// part sends the page's own control IDs (security.md K1).
struct FLDetailView: View {
    let view: RemoteViewState
    /// Changes with the selected track.
    let selected: String
    let connected: Bool
    /// The room there is. Nil in a sheet, which the content fills.
    let available: CGSize?
    /// The sheet is low and wide: an iPhone in landscape.
    var wideSheet = false
    let onFader: (DynamicSlot, FaderPhase, Double) -> Void
    let onPress: (DynamicSlot) -> Void
    let onClose: () -> Void
    /// Narrow: sends in place of the effects.
    @State private var showsSends = false
    /// A slider is being moved: the lists hold still.
    @State private var sliding = false

    private static let maxWidth: CGFloat = 780
    private static let padding: CGFloat = 20
    private static let headerHeight: CGFloat = 48
    private static let titleHeight: CGFloat = 28
    private static let gap: CGFloat = 12

    private struct Row: Identifiable {
        let index: Int
        let state: ControlState
        var id: Int { index }
    }

    private func state(_ slot: DynamicSlot) -> ControlState? { view.states[slot.controlID] }
    private func state(_ slot: FLStudioDetailSlot) -> ControlState? { state(.flStudioDetail(slot)) }

    private func rows(_ count: Int, _ slot: (Int) -> FLStudioDetailSlot) -> [Row] {
        (0..<count).compactMap { i in
            state(slot(i)).flatMap { $0.hidden == true ? nil : Row(index: i, state: $0) }
        }
    }

    private var known: Bool { state(.pan).map { $0.hidden != true } ?? false }
    private var name: String { state(.flStudioSelected)?.title ?? "" }

    var body: some View {
        let effects = rows(FLStudioParameter.slots) { .mix($0) }
        let sends = rows(FLStudioParameter.sends) { .send($0) }
        Group {
            if let available {
                let wide = available.width >= 700
                let height = min(available.height, wide ? wideHeight(effects.count, sends.count) : available.height)
                content(effects, sends, wide: wide)
                    .padding(Self.padding)
                    .frame(width: min(available.width, wide ? Self.maxWidth : 440), height: height)
                    // The shadow is the shape's: on the whole view every knob and text would get it too.
                    .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(DeckStyle.surface)
                        .shadow(color: .black.opacity(0.4), radius: 30))
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12)))
                    // A touch on the window never reaches the mixer under it.
                    .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .onTapGesture {}
            } else {
                content(effects, sends, wide: wideSheet)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    /// Only as tall as its longer column.
    private func wideHeight(_ effects: Int, _ sends: Int) -> CGFloat {
        let left = 3 * FLSlider.height + (sends == 0 ? 0 : Self.gap + Self.titleHeight + CGFloat(sends) * FLSendRow.height)
        let right = Self.titleHeight + max(1, CGFloat(effects)) * FLEffectRow.height
        return 2 * Self.padding + Self.headerHeight + 2 * Self.gap + 1 + max(left, right)
    }

    private func content(_ effects: [Row], _ sends: [Row], wide: Bool) -> some View {
        VStack(spacing: Self.gap) {
            header
            Rectangle().fill(DeckStyle.separator).frame(height: 1)
            if wide {
                HStack(alignment: .top, spacing: 28) {
                    VStack(spacing: 0) {
                        main
                        if !sends.isEmpty {
                            title("Sends", sends.count).padding(.top, Self.gap)
                            list { sendRows(sends) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 0) {
                        title("Effects", effects.count)
                        if effects.isEmpty { noEffects } else { list { effectRows(effects) } }
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                main
                if sends.isEmpty {
                    title("Effects", effects.count)
                } else {
                    switcher(effects.count, sends.count)
                }
                if showsSends, !sends.isEmpty {
                    list { sendRows(sends) }
                } else if effects.isEmpty {
                    noEffects
                } else {
                    list { effectRows(effects) }
                }
                Spacer(minLength: 0)
            }
        }
        // Another track: a drag or a value just sent never carries over.
        .id("\(selected).\(name)")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(state(.flStudioSelected)?.color.map { Color(rgb: $0) } ?? DeckStyle.well)
                .frame(width: 5, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.title3.weight(.bold)).foregroundStyle(DeckStyle.text).lineLimit(1)
                HStack(spacing: 4) {
                    Text("Peak").foregroundStyle(DeckStyle.secondaryText)
                    FLPeakText(levels: state(.flStudioSelected)?.levels ?? [])
                    Text("dB").foregroundStyle(DeckStyle.secondaryText)
                }
                .font(.subheadline)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(DeckStyle.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(DeckStyle.well))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .frame(height: Self.headerHeight)
    }

    /// Volume, pan and stereo width. An old script in FL Studio knows only the first.
    private var main: some View {
        VStack(spacing: 0) {
            slider(.volume, title: "Volume", normal: FLStudioMixer.unity) { "\(Int(($0 * 125).rounded()))%" }
            if known {
                slider(.pan, title: DynamicText.pan, normal: 0.5, centred: true) { Self.sides($0, "Left", "Right", "Center") }
                slider(.width, title: DynamicText.stereoWidth, normal: 0.5, centred: true) {
                    Self.sides($0, "Merged", "Separated", "Default")
                }
            } else {
                Text("""
                    FL Studio has not sent this track's details. If this stays, install the script again on \
                    the Mac: deckOS Settings, Integrations, FL Studio. Then restart FL Studio.
                    """)
                    .font(.footnote)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 2 * FLSlider.height, alignment: .leading)
            }
        }
    }

    private static func sides(_ value: Double, _ low: String, _ high: String, _ middle: String) -> String {
        let percent = Int((abs(value * 2 - 1) * 100).rounded())
        return percent == 0 ? middle : "\(percent)% \(value < 0.5 ? low : high)"
    }

    private func slider(_ slot: FLStudioDetailSlot, title: String, normal: Double, centred: Bool = false,
                        text: @escaping (Double) -> String) -> some View {
        let state = state(slot)
        return FLSlider(name: title, value: state?.value ?? normal, normal: normal, centred: centred,
                        enabled: connected && state?.enabled == true, text: text, sliding: $sliding,
                        onChange: { onFader(.flStudioDetail(slot), $0, $1) }).equatable()
    }

    private func title(_ text: String, _ count: Int) -> some View {
        HStack(spacing: 6) {
            Text(text).foregroundStyle(DeckStyle.text)
            if count > 0 { Text("\(count)").foregroundStyle(DeckStyle.secondaryText) }
            Spacer()
        }
        .font(.body.weight(.semibold))
        .frame(height: Self.titleHeight)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var noEffects: some View {
        Text(known ? "No effects" : "")
            .font(.subheadline)
            .foregroundStyle(DeckStyle.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func switcher(_ effects: Int, _ sends: Int) -> some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { isSends in
                let selected = showsSends == isSends
                Button { showsSends = isSends } label: {
                    HStack(spacing: 6) {
                        Text(isSends ? "Sends" : "Effects")
                        Text("\(isSends ? sends : effects)").foregroundStyle(DeckStyle.secondaryText)
                    }
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(selected ? DeckStyle.well : .clear).padding(.vertical, 4))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(Capsule().fill(DeckStyle.well.opacity(0.6)))
    }

    private func list(@ViewBuilder _ rows: () -> some View) -> some View {
        ScrollView { VStack(spacing: 0) { rows() } }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(sliding)
    }

    private func effectRows(_ rows: [Row]) -> some View {
        ForEach(rows) { row in
            FLEffectRow(name: row.state.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Effect \(row.index + 1)",
                        on: state(.effect(row.index))?.active == true, mix: row.state.value ?? 1,
                        enabled: connected && row.state.enabled == true, sliding: $sliding,
                        onToggle: { onPress(.flStudioDetail(.effect(row.index))) },
                        onMix: { onFader(.flStudioDetail(.mix(row.index)), $0, $1) }).equatable()
        }
    }

    private func sendRows(_ rows: [Row]) -> some View {
        ForEach(rows) { row in
            FLSendRow(name: row.state.title ?? "", color: row.state.color, level: row.state.value ?? 0,
                      enabled: connected && row.state.enabled == true, sliding: $sliding,
                      onLevel: { onFader(.flStudioDetail(.send(row.index)), $0, $1) }).equatable()
                // A send may be removed in FL Studio and another take its place.
                .id("\(row.index).\(row.state.title ?? "")")
        }
    }
}

private struct FLEffectRow: View, Equatable {
    static let height: CGFloat = 60

    let name: String
    let on: Bool
    let mix: Double
    let enabled: Bool
    @Binding var sliding: Bool
    let onToggle: () -> Void
    let onMix: (FaderPhase, Double) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.on == b.on && a.mix == b.mix && a.enabled == b.enabled
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: "power")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(on ? Color.white : DeckStyle.secondaryText)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(on ? DeckStyle.accent : DeckStyle.well))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name) Power")
            .accessibilityValue(on ? "On" : "Off")
            FLSlider(name: name, value: mix, normal: 1, enabled: enabled, text: { "\(Int(($0 * 100).rounded()))%" },
                     sliding: $sliding, onChange: onMix)
                .opacity(on ? 1 : 0.5)
        }
        .frame(height: Self.height)
        .disabled(!enabled)
    }
}

private struct FLSendRow: View, Equatable {
    static let height: CGFloat = 48

    let name: String
    let color: UInt32?
    let level: Double
    let enabled: Bool
    @Binding var sliding: Bool
    let onLevel: (FaderPhase, Double) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.color == b.color && a.level == b.level && a.enabled == b.enabled
    }

    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(color.map { Color(rgb: $0) } ?? DeckStyle.well).frame(width: 4, height: 24)
            FLSlider(name: name, value: level, normal: FLStudioMixer.unity, inline: true, enabled: enabled,
                     text: { "\(Int(($0 * 125).rounded()))%" }, sliding: $sliding, onChange: onLevel)
        }
        .frame(height: Self.height)
    }
}

/// A horizontal slider under its name and value, or in one line with them. The knob moves with the
/// finger and never jumps to it; a vertical drag scrolls the list instead.
struct FLSlider: View, Equatable {
    static let height: CGFloat = 60

    let name: String
    let value: Double
    /// Where a double tap goes back to; the knob catches there.
    let normal: Double
    /// Filled from the middle, for pan and width.
    var centred = false
    var inline = false
    let enabled: Bool
    let text: (Double) -> String
    /// Text from the app that `text` captures (Live's own value text): compared, so a new one is drawn.
    var liveText: String? = nil
    @Binding var sliding: Bool
    let onChange: (FaderPhase, Double) -> Void
    @State private var drag: (start: Double, now: Double)?
    /// The value just sent, shown until the Mac reports it.
    @State private var sent: Double?
    /// This touch moves the knob (true) or scrolls (false); nil before the first move.
    @State private var horizontal: Bool?
    /// False again also when the system takes the touch away.
    @GestureState private var touching = false

    private static let knob = CGSize(width: 38, height: 26)
    private var shown: Double { drag?.now ?? sent ?? value }

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.value == b.value && a.enabled == b.enabled && a.liveText == b.liveText
    }

    var body: some View {
        Group {
            if inline {
                HStack(spacing: 10) {
                    label.frame(width: 96, alignment: .leading)
                    track.frame(height: 44)
                    number.frame(width: 46, alignment: .trailing)
                }
            } else {
                VStack(spacing: 0) {
                    HStack {
                        label
                        Spacer(minLength: 8)
                        number
                    }
                    track.frame(height: 34)
                }
                .frame(height: Self.height)
            }
        }
        .opacity(enabled ? 1 : 0.5)
        .allowsHitTesting(enabled || drag != nil)
        .onChange(of: touching) { if !touching { finish() } }
        // Closed or scrolled away mid-drag: finish with the last value (protocol.md 6.2).
        .onDisappear(perform: finish)
        .onChange(of: value) { sent = nil }
        .task(id: sent) {
            guard sent != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            sent = nil
        }
        // Only under the finger: automation or the Mac's mouse passing the default stays silent.
        .sensoryFeedback(.selection, trigger: shown == normal) { _, new in new && drag != nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(text(shown))
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            set(shown + (direction == .increment ? 0.05 : -0.05))
        }
    }

    private var label: some View {
        Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(DeckStyle.text).lineLimit(1)
    }

    private var number: some View {
        Text(text(shown)).font(.subheadline).monospacedDigit().foregroundStyle(DeckStyle.secondaryText).lineLimit(1)
    }

    private var track: some View {
        GeometryReader { geo in
            let travel = max(geo.size.width - Self.knob.width, 1)
            let half = Self.knob.width / 2
            let x = shown * travel + half
            let from = centred ? travel / 2 + half : 0
            ZStack(alignment: .leading) {
                Capsule().fill(DeckStyle.well).frame(height: 6)
                Capsule()
                    .fill(DeckStyle.accent)
                    .frame(width: abs(x - from), height: 6)
                    .offset(x: min(x, from))
                if normal < 1 {
                    Capsule()
                        .fill(Color(uiColor: .systemGray2))
                        .frame(width: 2, height: 16)
                        .offset(x: normal * travel + half - 1)
                }
                Capsule()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: Self.knob.width, height: Self.knob.height)
                    .offset(x: x - half)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { set(normal) }
            // Beside the list's own scrolling, not instead of it.
            .simultaneousGesture(DragGesture(minimumDistance: 6)
                .updating($touching) { _, touching, _ in touching = true }
                .onChanged { g in
                    if horizontal == nil { horizontal = abs(g.translation.width) > abs(g.translation.height) }
                    guard horizontal == true else { return }
                    let start = drag?.start ?? shown
                    let first = drag == nil
                    var v = min(1, max(0, start + g.translation.width / travel))
                    if abs(v - normal) < 0.015 { v = normal }
                    drag = (start, v)
                    if !sliding { sliding = true }
                    onChange(first ? .begin : .change, v)
                })
        }
    }

    private func finish() {
        horizontal = nil
        guard let v = drag?.now else { return }
        sent = v
        drag = nil
        sliding = false
        onChange(.end, v)
    }

    /// One whole move at once (double tap, VoiceOver).
    private func set(_ v: Double) {
        let v = min(1, max(0, v))
        sent = v
        onChange(.begin, v)
        onChange(.end, v)
    }
}
