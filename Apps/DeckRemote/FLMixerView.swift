import DeckCore
import SwiftUI

/// The FL Studio Mixer page (protocol.md 7.5): Master and eight tracks as channel strips, with the
/// cards, round keys and colours of the Audio page, and the transport bar. Display only: every part sends the page's
/// own control IDs, the same `down`/`up` and fader phases as a grid (security.md K1).
///
/// The host updates it about 20 times a second, so sizes are worked out once from the page's width
/// (no `ViewThatFits`) and the parts that rarely change are `Equatable`: an update draws the meters only.
struct FLMixerView: View {
    @ObservedObject var controller: RemoteController
    let view: RemoteViewState
    /// iPhone in portrait: the half of the host's group of eight on screen (four strips fit).
    @State private var secondHalf = false
    /// The selected track's effects, sends and pan (`FLDetailView`) are open.
    @State private var showsDetail = false
    @Environment(\.verticalSizeClass) private var heightClass

    static func isMixer(_ page: PageLayout) -> Bool {
        page.controls.contains { $0.controlID == DynamicSlot.flStudioMaster.controlID }
    }

    private var halves: Bool { DeckStyle.isPhone && heightClass != .compact }
    /// iPhone in landscape: no height for a bar of its own, so the transport sits next to the ranges.
    private var short: Bool { DeckStyle.isPhone && heightClass == .compact }

    private func state(_ slot: DynamicSlot) -> ControlState? { view.states[slot.controlID] }

    private var strips: [Int] {
        let all = !halves ? 0..<FLStudioMixer.perGroup : secondHalf ? 4..<8 : 0..<4
        return all.filter { state(.flStudioVolume($0))?.hidden != true }
    }

    var body: some View {
        GeometryReader { geo in
            let places = halves ? 4 : FLStudioMixer.perGroup
            let metrics = FLStripMetrics(width: geo.size.width, tracks: places, phone: DeckStyle.isPhone, short: short)
            VStack(spacing: DeckStyle.isPhone ? 10 : 14) {
                if short {
                    HStack(spacing: 10) {
                        header(geo.size.width)
                        transport(.compact)
                    }
                } else {
                    header(geo.size.width)
                }
                HStack(spacing: metrics.spacing) {
                    if metrics.panel { panel }
                    // Master has no solo: there is nothing else to silence.
                    strip(.flStudioMaster, .flStudioMasterSelect, metrics) { $0 == .solo ? nil : .flStudioMasterSwitch($0) }
                    // Master stands apart from the tracks.
                    Capsule()
                        .fill(Color(uiColor: .separator))
                        .frame(width: 2)
                        .padding(.vertical, 24)
                        .padding(.horizontal, (metrics.divider - 2) / 2)
                        .accessibilityHidden(true)
                    ForEach(strips, id: \.self) { i in
                        strip(.flStudioVolume(i), .flStudioSelect(i), metrics) { .flStudioSwitch($0, i) }
                    }
                    // Strips keep their width when FL Studio has fewer tracks.
                    ForEach(strips.count..<max(strips.count, places), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if !short { transport(FLTransportBar.Style(width: geo.size.width)) }
            }
            .accessibilityHidden(showsDetail)
            .overlay {
                if showsDetail, !DeckStyle.isPhone {
                    ZStack {
                        // Past the page's margins.
                        Color.black.opacity(0.45)
                            .padding(-200)
                            .contentShape(Rectangle())
                            .onTapGesture { showsDetail = false }
                            .accessibilityHidden(true)
                        detail(geo.size)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.18), value: showsDetail)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // A permission card comes first: it is under any sheet (protocol.md 7.7).
        .sheet(isPresented: Binding(
            get: { DeckStyle.isPhone && showsDetail && controller.prompts.current == nil },
            set: { shown in if !shown, controller.prompts.current == nil { showsDetail = false } })) {
            detail(nil)
                .presentationDetents(short ? [.large] : [.fraction(0.72), .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(DeckStyle.surface)
        }
        // A sideways drag on the window is not a page swipe.
        .onChange(of: showsDetail) { controller.pageSwipeBlocked = showsDetail }
        .onDisappear { controller.pageSwipeBlocked = false }
    }

    private func detail(_ size: CGSize?) -> some View {
        FLDetailView(view: view, selected: selectedID, connected: controller.connected, available: size, wideSheet: short,
                     onFader: { controller.fader($0.controlID, $1, $2) }, onPress: tap,
                     onClose: { showsDetail = false })
    }

    /// The strip of the selected track: two tracks may have the same name.
    private var selectedID: String {
        "\(group)." + (0..<FLStudioMixer.perGroup).filter { state(.flStudioSelect($0))?.active == true }.map(String.init).joined()
    }

    private func transport(_ style: FLTransportBar.Style) -> some View {
        FLTransportBar(view: view, connected: controller.connected, style: style, press: tap)
    }

    /// FL Studio's selected track, like the large meter at the left of its own mixer.
    private var panel: some View {
        let state = state(.flStudioSelected)
        return FLPeakPanel(name: state?.title ?? "", levels: state?.levels ?? []) { showsDetail = true }
    }

    private func strip(_ volume: DynamicSlot, _ select: DynamicSlot, _ metrics: FLStripMetrics,
                       _ slot: (FLStudioSwitch) -> DynamicSlot?) -> some View {
        let state = state(volume)
        let selected = self.state(select)?.active == true
        return FLMixerStrip(
            metrics: metrics, name: state?.title ?? "", color: state?.color, volume: state?.value ?? FLStudioMixer.unity,
            levels: state?.levels ?? [], selected: selected,
            switches: FLStudioSwitch.allCases.map { s in
                let slot = slot(s)
                return FLStripSwitch(kind: s, on: slot.flatMap(self.state)?.active == true,
                                     press: slot.map { slot in { tap(slot) } })
            },
            enabled: controller.connected && state?.enabled == true,
            onVolume: { controller.fader(volume.controlID, $0, $1) },
            // The selected track's name opens its details.
            onSelect: { if selected { showsDetail = true } else { tap(select) } })
            // Another group's track is another fader: a drag never carries over.
            .id("\(volume.controlID).\(group)")
    }

    private func tap(_ slot: DynamicSlot) {
        controller.press(slot.controlID, .down)
        controller.press(slot.controlID, .up)
    }

    // MARK: Track groups

    private var group: Int {
        (0..<FLStudioMixer.groups).first { state(.flStudioGroup($0))?.active == true } ?? 0
    }

    private struct Range: Identifiable {
        let group: Int
        let second: Bool
        let title: String
        var id: String { title }
    }

    private var ranges: [Range] {
        (0..<FLStudioMixer.groups).flatMap { g -> [Range] in
            guard let s = state(.flStudioGroup(g)), s.hidden != true else { return [] }
            let first = g * FLStudioMixer.perGroup + 1
            guard halves else { return [Range(group: g, second: false, title: s.title ?? "")] }
            return [Range(group: g, second: false, title: "\(first)-\(first + 3)"),
                    Range(group: g, second: true, title: "\(first + 4)-\(first + 7)")]
        }
    }

    @ViewBuilder private func header(_ width: CGFloat) -> some View {
        if halves || width < 560 {
            VStack(spacing: 6) {
                ScrollView(.horizontal) { rangeButtons }.scrollIndicators(.hidden)
                silentNote
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 14) {
                rangeButtons
                silentNote
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var rangeButtons: some View {
        HStack(spacing: 2) {
            ForEach(ranges) { range in
                let selected = range.group == group && (!halves || range.second == secondHalf)
                Button {
                    secondHalf = range.second
                    if range.group != group { tap(.flStudioGroup(range.group)) }
                } label: {
                    Text(range.title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(selected ? DeckStyle.well : .clear).padding(.vertical, 4))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tracks \(range.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(Capsule().fill(DeckStyle.surface))
    }

    /// FL Studio sends nothing back: closed, or its "deckOS" output is not set up.
    @ViewBuilder private var silentNote: some View {
        if let badge = state(.flStudioMaster)?.badge { BadgePill(text: badge) }
    }
}

/// Sizes of the strips on a page of this width.
struct FLStripMetrics: Equatable {
    /// The selected track's large meter is shown; without it each strip has its own number.
    let panel: Bool
    let short: Bool
    let spacing: CGFloat
    let divider: CGFloat
    let padding: CGFloat
    let knob: CGSize
    let meterBar: CGFloat
    /// Mute and solo side by side, arm under them; otherwise one column.
    let sideBySide: Bool

    static let nameWidth: CGFloat = 18
    static let gap: CGFloat = 4
    static let panelWidth: CGFloat = 112

    init(width: CGFloat, tracks: Int, phone: Bool, short: Bool) {
        panel = !phone && width >= 1000
        self.short = short
        spacing = phone ? 5 : panel ? 10 : 6
        divider = phone ? 6 : panel ? 22 : 12
        padding = phone ? 2 : 4
        let gaps = CGFloat(tracks + 1 + (panel ? 1 : 0)) * spacing
        let strip = (width - divider - gaps - (panel ? Self.panelWidth : 0)) / CGFloat(tracks + 1)
        let inner = strip - 2 * padding
        meterBar = inner < 75 ? 4 : 5
        let left = inner - Self.nameWidth - 2 * Self.gap - 2 * meterBar - 2
        knob = CGSize(width: min(40, max(22, left)), height: short ? 22 : phone ? 26 : 30)
        sideBySide = short || inner >= 84
    }
}

struct FLStripSwitch {
    let kind: FLStudioSwitch
    let on: Bool
    /// Nil: this strip does not have it, its place stays empty.
    let press: (() -> Void)?
}

private struct FLMixerStrip: View {
    let metrics: FLStripMetrics
    let name: String
    let color: UInt32?
    /// FL Studio's 0...1, where 0.8 is 100%.
    let volume: Double
    let levels: [Double]
    /// Selected in FL Studio.
    let selected: Bool
    /// Mute, solo, arm.
    let switches: [FLStripSwitch]
    let enabled: Bool
    let onVolume: (FaderPhase, Double) -> Void
    let onSelect: () -> Void
    /// Volume at the start of a drag and now: the knob moves with the finger, never jumps to it.
    @State private var drag: (start: Double, now: Double)?
    /// The value just sent, shown until the Mac reports it.
    @State private var sent: Double?
    /// False again also when the system takes the touch away, which skips `onEnded`.
    @GestureState private var touching = false

    private static let accessibilityStep = 0.04  // 5%
    private var muted: Bool { switches.contains { $0.kind == .mute && $0.on } }
    private var shown: Double { drag?.now ?? sent ?? volume }
    private var percent: Int { Int((shown * 125).rounded()) }

    var body: some View {
        VStack(spacing: metrics.short ? 6 : DeckStyle.isPhone ? 10 : 12) {
            HStack(spacing: FLStripMetrics.gap) {
                FLStripName(name: name, dimmed: muted, selected: selected, select: onSelect).equatable()
                VStack(spacing: metrics.short ? 4 : 10) {
                    values
                    HStack(spacing: FLStripMetrics.gap) {
                        fader
                        FLMeter(levels: muted ? [] : levels, barWidth: metrics.meterBar, spacing: 2)
                            .padding(.vertical, metrics.knob.height / 2)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            FLStripKeys(name: name, switches: switches, sideBySide: metrics.sideBySide, short: metrics.short).equatable()
        }
        .padding(.vertical, metrics.short ? 8 : DeckStyle.isPhone ? 12 : 14)
        .padding(.horizontal, metrics.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous)
            .fill(DeckStyle.surface))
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
        // Left the screen mid-drag (page or group change): finish with the last value (6.2).
        .onDisappear(perform: finish)
        .onChange(of: volume) { sent = nil }
        .task(id: sent) {
            guard sent != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            sent = nil
        }
        .sensoryFeedback(.selection, trigger: shown == FLStudioMixer.unity)
    }

    /// Percent, dB and the track's colour; a tap selects the track, like its name.
    private var values: some View {
        VStack(spacing: metrics.short ? 1 : 4) {
            Text("\(percent)%")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DeckStyle.text)
            if !metrics.panel { FLPeakText(levels: muted ? [] : levels).font(.footnote.weight(.medium)) }
            Capsule()
                .fill(color.map { Color(rgb: $0) } ?? DeckStyle.well)
                .frame(width: 20, height: 4)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .opacity(muted ? 0.5 : 1)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .accessibilityHidden(true)
    }

    private func finish() {
        guard let v = drag?.now else { return }
        sent = v
        drag = nil
        onVolume(.end, v)
    }

    /// One whole move at once (double tap, VoiceOver).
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
                Capsule()
                    .fill(muted ? Color(uiColor: .systemGray3) : DeckStyle.accent)
                    .frame(width: 6, height: max(0, geo.size.height - y - metrics.knob.height / 2))
                    .offset(y: y + metrics.knob.height / 2)
                // The 100% notch.
                Capsule()
                    .fill(Color(uiColor: .systemGray2))
                    .frame(width: 22, height: 2)
                    .offset(y: (1 - FLStudioMixer.unity) * travel + metrics.knob.height / 2 - 1)
                Capsule()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: metrics.knob.width, height: metrics.knob.height)
                    .offset(y: y)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { set(FLStudioMixer.unity) }
            // A touch without a move sends nothing, so a rest on the fader never changes the mix.
            .gesture(DragGesture(minimumDistance: 4)
                .updating($touching) { _, touching, _ in touching = true }
                .onChanged { g in
                    // A sideways swipe turns the page; it does not move the fader.
                    guard drag != nil || abs(g.translation.height) > abs(g.translation.width) else { return }
                    let start = drag?.start ?? shown
                    let first = drag == nil
                    var v = min(1, max(0, start - g.translation.height / travel))
                    if abs(v - FLStudioMixer.unity) < 0.012 { v = FLStudioMixer.unity }
                    drag = (start, v)
                    onVolume(first ? .begin : .change, v)
                })
        }
        .frame(width: metrics.knob.width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) volume")
        .accessibilityValue("\(percent)%")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            set(shown + (direction == .increment ? Self.accessibilityStep : -Self.accessibilityStep))
        }
    }
}

/// The name along the strip, always in the same size: long names have the strip's height.
private struct FLStripName: View, Equatable {
    let name: String
    let dimmed: Bool
    let selected: Bool
    let select: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.dimmed == b.dimmed && a.selected == b.selected
    }

    var body: some View {
        Button(action: select) {
            GeometryReader { geo in
                Text(name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DeckStyle.text)
                    .lineLimit(1)
                    .frame(width: geo.size.height, height: geo.size.width, alignment: .leading)
                    .rotationEffect(.degrees(-90), anchor: .topLeading)
                    .offset(y: geo.size.height)
            }
            .opacity(dimmed ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: FLStripMetrics.nameWidth)
        .accessibilityLabel(selected ? "\(name) details" : "\(DynamicText.select) \(name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Left and right level; 0 dB is at 0.91 of -60...+6 dB.
private struct FLMeter: View {
    let levels: [Double]
    let barWidth: CGFloat
    let spacing: CGFloat

    private static let colors = LinearGradient(
        stops: [.init(color: .green, location: 0.7), .init(color: .yellow, location: 0.84), .init(color: .red, location: 0.93)],
        startPoint: .bottom, endPoint: .top)

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<2, id: \.self) { side in
                let level = levels.indices.contains(side) ? min(1, max(0, levels[side])) : 0
                DeckStyle.well
                    .overlay {
                        Self.colors
                            .mask { Rectangle().scaleEffect(x: 1, y: level, anchor: .bottom) }
                            // A little longer than an update, so the bar never waits for the next one.
                            .animation(.linear(duration: 0.07), value: level)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: min(5, barWidth / 2), style: .continuous))
                    .frame(width: barWidth)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The highest level of the last two seconds in dB, red from 0 dB.
struct FLPeakText: View {
    let levels: [Double]
    @State private var held = 0.0
    @State private var latest = 0.0
    @State private var since = Date.distantPast

    private var level: Double { levels.max() ?? 0 }

    private static func text(_ level: Double) -> String {
        guard level > 0 else { return "-\u{221E}" }
        let db = ((level * 66 - 60) * 10).rounded() / 10
        return (db > 0 ? "+" : "") + String(format: "%.1f", db == 0 ? 0 : db)
    }

    var body: some View {
        Text(Self.text(held))
            .monospacedDigit()
            .foregroundStyle(held * 66 >= 60 ? DeckStyle.danger : DeckStyle.secondaryText)
            .onChange(of: level, initial: true) {
                latest = level
                if level > held { hold(level) }
            }
            .task(id: since) {
                guard held > 0, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                hold(latest)
            }
    }

    private func hold(_ level: Double) {
        held = level
        since = .now
    }
}

/// The selected track's name, peak and a large meter with a dB scale.
private struct FLPeakPanel: View {
    let name: String
    let levels: [Double]
    let onDetails: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(name).font(.footnote.weight(.semibold)).foregroundStyle(DeckStyle.text)
                FLPeakText(levels: levels).font(.title2.weight(.semibold)).id(name)
                Text("dB peak").font(.caption).foregroundStyle(DeckStyle.secondaryText)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                FLScale().equatable()
                FLMeter(levels: levels, barWidth: 18, spacing: 6)
            }
            .padding(.vertical, 6)
            Button(action: onDetails) {
                Text("Details")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DeckStyle.text)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(DeckStyle.well))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .frame(width: FLStripMetrics.panelWidth)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous).fill(DeckStyle.surface))
    }
}

private struct FLScale: View, Equatable {
    var body: some View {
        GeometryReader { geo in
            ForEach([6, 0, -6, -12, -18, -24, -36, -48, -60], id: \.self) { db in
                Text(db > 0 ? "+\(db)" : "\(db)")
                    .font(.caption2.weight(db == 0 ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(db == 0 ? DeckStyle.text : DeckStyle.secondaryText)
                    .fixedSize()
                    .position(x: geo.size.width / 2, y: geo.size.height * (1 - Double(db + 60) / 66))
            }
        }
        .frame(width: 28)
        .accessibilityHidden(true)
    }
}

/// Mute, solo and record arm of a strip.
private struct FLStripKeys: View, Equatable {
    let name: String
    let switches: [FLStripSwitch]
    let sideBySide: Bool
    let short: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.sideBySide == b.sideBySide && a.short == b.short
            && a.switches.map(\.on) == b.switches.map(\.on)
            && a.switches.map { $0.press == nil } == b.switches.map { $0.press == nil }
    }

    var body: some View {
        if sideBySide {
            VStack(spacing: short ? 4 : 6) {
                HStack(spacing: short ? 4 : 6) {
                    key(.mute)
                    if has(.solo) { key(.solo) }
                }
                key(.arm)
            }
            .frame(maxWidth: 94)
        } else {
            VStack(spacing: 6) {
                key(.mute)
                if has(.solo) { key(.solo) } else { Color.clear.frame(height: 44) }
                key(.arm)
            }
            .frame(width: 44)
        }
    }

    private func has(_ kind: FLStudioSwitch) -> Bool { switches.contains { $0.kind == kind && $0.press != nil } }

    private func key(_ kind: FLStudioSwitch) -> some View {
        let on = switches.contains { $0.kind == kind && $0.on }
        return Button { switches.first { $0.kind == kind }?.press?() } label: {
            Group {
                switch kind {
                case .mute: Image(systemName: on ? "speaker.slash.fill" : "speaker.wave.2.fill")
                case .solo: Text("S").fontWeight(.bold)
                case .arm: Image(systemName: on ? "record.circle.fill" : "record.circle")
                }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(foreground(kind, on))
            .frame(maxWidth: .infinity)
            .frame(height: short ? 36 : 44)
            .background(Capsule().fill(fill(kind, on)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label(kind, on)) \(name)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func label(_ kind: FLStudioSwitch, _ on: Bool) -> String {
        switch kind {
        case .mute: return on ? DynamicText.unmute : DynamicText.mute
        case .solo: return DynamicText.solo
        case .arm: return DynamicText.arm
        }
    }

    private func foreground(_ kind: FLStudioSwitch, _ on: Bool) -> Color {
        switch kind {
        case .mute: return on ? .white : DeckStyle.text
        case .solo: return on ? .black : DeckStyle.text
        case .arm: return on ? DeckStyle.danger : DeckStyle.secondaryText
        }
    }

    private func fill(_ kind: FLStudioSwitch, _ on: Bool) -> Color {
        guard on else { return DeckStyle.well }
        switch kind {
        case .mute: return DeckStyle.danger
        case .solo: return .yellow
        case .arm: return DeckStyle.danger.opacity(0.22)
        }
    }
}

/// The page in "All Pages": nine small faders.
struct FLMixerThumbnail: View {
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: geo.size.width * 0.02) {
                ForEach(0..<9, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: geo.size.width * 0.025, style: .continuous)
                        .fill(DeckStyle.surface)
                        .overlay {
                            Capsule().fill(DeckStyle.accent)
                                .frame(width: geo.size.width * 0.012)
                                .padding(.vertical, geo.size.height * 0.15)
                        }
                }
            }
        }
    }
}
