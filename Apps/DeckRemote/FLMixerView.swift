import DeckCore
import SwiftUI

/// The slots of a mixer page, FL Studio's, Ableton Live's or Logic Pro's (integrations-design.md "Channel strip"):
/// the same view draws them; Logic's strips are in its own order (`LogicMixerStrip`).
struct MixerSlots {
    enum App { case flStudio, ableton, logic }

    let app: App
    let master: DynamicSlot
    /// Nil: the master strip cannot be selected (Logic's Stereo Out over Mackie Control).
    let masterSelect: DynamicSlot?
    let masterSwitch: (FLStudioSwitch) -> DynamicSlot?
    let volume: (Int) -> DynamicSlot
    let trackSwitch: (FLStudioSwitch, Int) -> DynamicSlot
    let select: (Int) -> DynamicSlot
    let selected: DynamicSlot
    let group: (Int) -> DynamicSlot
    let groups: Int
    let perGroup: Int
    /// The app's 0 dB on its 0...1 fader.
    let unity: Double
    /// A pan knob on each strip (Logic).
    var pan: ((Int) -> DynamicSlot)? = nil

    // Master has no solo in FL Studio: there is nothing else to silence. Live's Master has no switches.
    static let flStudio = MixerSlots(
        app: .flStudio, master: .flStudioMaster, masterSelect: .flStudioMasterSelect,
        masterSwitch: { $0 == .solo ? nil : .flStudioMasterSwitch($0) }, volume: { .flStudioVolume($0) },
        trackSwitch: { .flStudioSwitch($0, $1) }, select: { .flStudioSelect($0) }, selected: .flStudioSelected,
        group: { .flStudioGroup($0) }, groups: FLStudioMixer.groups, perGroup: FLStudioMixer.perGroup,
        unity: FLStudioMixer.unity)

    static let ableton = MixerSlots(
        app: .ableton, master: .abletonMaster, masterSelect: .abletonMasterSelect,
        masterSwitch: { _ in nil }, volume: { .abletonVolume($0) },
        trackSwitch: { .abletonSwitch($0, $1) }, select: { .abletonSelect($0) }, selected: .abletonSelected,
        group: { .abletonGroup($0) }, groups: AbletonLive.groups, perGroup: AbletonLive.perGroup,
        unity: AbletonLive.unity)

    static let logic = MixerSlots(
        app: .logic, master: .logicMaster, masterSelect: nil, masterSwitch: { _ in nil }, volume: { .logicVolume($0) },
        trackSwitch: { .logicSwitch($0, $1) }, select: { .logicSelect($0) }, selected: .logicSelected,
        group: { .logicGroup($0) }, groups: LogicPro.groups, perGroup: LogicPro.perGroup, unity: LogicPro.unity,
        pan: { .logicPan($0) })

    static func of(_ page: PageLayout) -> MixerSlots? {
        for slots in [flStudio, ableton, logic] where page.controls.contains(where: { $0.controlID == slots.master.controlID }) {
            return slots
        }
        return nil
    }
}

/// A mixer page (protocol.md 7.5): Master and eight tracks as channel strips, with the
/// cards, round keys and colours of the Audio page, and the transport bar. Display only: every part sends the page's
/// own control IDs, the same `down`/`up` and fader phases as a grid (security.md K1).
///
/// The host updates it about 20 times a second, so sizes are worked out once from the page's width
/// (no `ViewThatFits`) and the parts that rarely change are `Equatable`: an update draws the meters only.
struct FLMixerView: View {
    let controller: RemoteController
    let view: RemoteViewState
    let slots: MixerSlots
    /// iPhone in portrait: the half of the host's group of eight on screen (four strips fit).
    @State private var secondHalf = false
    /// The selected track's effects, sends and pan (`FLDetailView`) are open.
    @State private var showsDetail = false
    /// The page's second area instead of the strips (remote only, the page has both): Live's clip grid, FL
    /// Studio's plug-in knobs.
    #if DEBUG
    @State private var showsArea = DemoDeck.showsFLPlugin
    #else
    @State private var showsArea = false
    #endif
    /// FL Studio's Pads area instead of the strips or the plug-in (FLPadView).
    @State private var showsPads = false
    /// A finger is on the strips: the Plugin area waits for it to lift (`openPlugin`).
    @GestureState private var touchingStrips = false
    @State private var pluginWaiting = false
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.horizontalSizeClass) private var widthClass

    static func isMixer(_ page: PageLayout) -> Bool { MixerSlots.of(page) != nil }

    /// iPhone upright or a narrow iPad window: eight strips and master do not fit, four do.
    private var halves: Bool { heightClass != .compact && (DeckStyle.isPhone || widthClass == .compact) }
    /// iPhone in landscape: no height for a bar of its own, so the transport sits next to the ranges.
    private var short: Bool { DeckStyle.isPhone && heightClass == .compact }

    private func state(_ slot: DynamicSlot) -> ControlState? { view.states[slot.controlID] }

    private var strips: [Int] {
        // The second half only while there is one (the app may have lost tracks 5-8).
        let all = !halves ? 0..<slots.perGroup : secondHalf && ranges.contains(where: \.second) ? 4..<8 : 0..<4
        return all.filter { state(slots.volume($0))?.hidden != true }
    }

    var body: some View {
        GeometryReader { geo in
            let places = halves ? 4 : slots.perGroup
            let metrics = FLStripMetrics(width: geo.size.width, tracks: places, phone: DeckStyle.isPhone, short: short)
            VStack(spacing: DeckStyle.isPhone ? 10 : 14) {
                if short {
                    HStack(spacing: 10) {
                        header(geo.size.width)
                        transport(.compact)
                    }
                } else if !inlineSwitch(geo.size.width) {
                    header(geo.size.width)
                }
                if clips {
                    AbletonClipsView(view: view, strips: strips, places: places, connected: controller.connected,
                                     press: tap)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if pads {
                    FLPadView(view: view, connected: controller.connected,
                              press: { controller.press($0.controlID, $1, velocity: $2, pad: true) }, tap: tap)
                } else if plugin {
                    FLPluginView(view: view, connected: controller.connected,
                                 onFader: { controller.fader($0.controlID, $1, $2) }, press: tap,
                                 hold: { controller.holdSpectrum($0.controlID, $1) }, narrow: halves,
                                 areaSwitch: inlineSwitch(geo.size.width) ? switchAndNote : nil)
                } else {
                    HStack(spacing: metrics.spacing) {
                        if metrics.panel { panel }
                        strip(slots.master, slots.masterSelect, nil, metrics, slots.masterSwitch)
                        // Master stands apart from the tracks.
                        Capsule()
                            .fill(DeckStyle.separator)
                            .frame(width: 2)
                            .padding(.vertical, 24)
                            .padding(.horizontal, (metrics.divider - 2) / 2)
                            .accessibilityHidden(true)
                        let shownGroup = group
                        ForEach(strips, id: \.self) { i in
                            strip(slots.volume(i), slots.select(i), shownGroup * slots.perGroup + i + 1, metrics) {
                                slots.trackSwitch($0, i)
                            }
                        }
                        // Strips keep their width when FL Studio has fewer tracks.
                        ForEach(strips.count..<max(strips.count, places), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .simultaneousGesture(DragGesture(minimumDistance: 0)
                        .updating($touchingStrips) { _, touching, _ in touching = true })
                }
                // The EQ curve page needs the height more than the transport (it is on the Mixer side).
                if !short && !(plugin && showsEQ) { transport(FLTransportBar.Style(width: geo.size.width)) }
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
        // A plug-in window brought to the front in FL Studio opens its knobs (FLStudioPlugin.swift).
        .onChange(of: pluginFocused) { if pluginFocused { openPlugin() } }
        .onChange(of: touchingStrips) { if !touchingStrips, pluginWaiting { openPlugin() } }
        // A sideways drag on the window is not a page swipe.
        // A finger sliding over the pads is not a page swipe either.
        .onChange(of: showsDetail || pads, initial: true) { controller.pageSwipeBlocked = showsDetail || pads }
        .onDisappear { controller.pageSwipeBlocked = false }
    }

    /// Never while a finger is on a fader or the detail window is open.
    private func openPlugin() {
        pluginWaiting = touchingStrips
        // Not over the pads either: the page never changes under a playing hand.
        guard !touchingStrips, !showsDetail, !pads, pluginFocused else { return }
        showsArea = true
    }

    @ViewBuilder private func detail(_ size: CGSize?) -> some View {
        switch slots.app {
        case .flStudio:
            FLDetailView(view: view, selected: selectedID, connected: controller.connected, available: size,
                         wideSheet: short, onFader: { controller.fader($0.controlID, $1, $2) }, onPress: tap,
                         onClose: { showsDetail = false })
        case .ableton:
            AbletonDetailView(view: view, selected: selectedID, connected: controller.connected, available: size,
                              wideSheet: short, onFader: { controller.fader($0.controlID, $1, $2) }, onPress: tap,
                              onClose: { showsDetail = false })
        case .logic:
            // Sends and inserts come in a later version; the page offers no details yet.
            EmptyView()
        }
    }

    /// The strip of the selected track: two tracks may have the same name.
    private var selectedID: String {
        "\(group)." + (0..<slots.perGroup).filter { state(slots.select($0))?.active == true }.map(String.init).joined()
    }

    @ViewBuilder private func transport(_ style: FLTransportBar.Style) -> some View {
        switch slots.app {
        case .flStudio: FLTransportBar(view: view, connected: controller.connected, style: style, press: tap)
        case .ableton: AbletonTransportBar(view: view, connected: controller.connected, style: style, press: tap)
        case .logic: LogicTransportBar(view: view, connected: controller.connected, style: style, press: tap)
        }
    }

    private var clips: Bool { slots.app == .ableton && showsArea }

    /// FL Studio's Plugin area: only while the script reports a plug-in.
    private var hasPlugin: Bool {
        slots.app == .flStudio && view.states[DynamicSlot.flStudioPlugin(.header).controlID].map { $0.hidden != true } == true
    }
    private var plugin: Bool { hasPlugin && showsArea && !pads }

    /// FL Studio's Pads area: only while the script reports pads.
    private var hasPads: Bool {
        slots.app == .flStudio && view.states[DynamicSlot.flStudioPad(.pad(0)).controlID].map { $0.hidden != true } == true
    }
    private var pads: Bool { hasPads && showsPads }
    private var showsEQ: Bool {
        state(.flStudioPlugin(.eqHeader)).map { $0.hidden != true } == true
    }
    private var pluginFocused: Bool {
        hasPlugin && view.states[DynamicSlot.flStudioPlugin(.header).controlID]?.active == true
    }

    /// The strips' detail window; not over Live's clip grid.
    private var hasDetail: Bool { !clips && !plugin && !pads && slots.app != .logic }

    /// The app's selected track, like the large meter at the left of FL Studio's own mixer.
    private var panel: some View {
        let state = state(slots.selected)
        return FLPeakPanel(name: state?.title ?? "", levels: state?.levels ?? [],
                           onDetails: hasDetail ? { showsDetail = true } : nil)
    }

    /// `number`: Live's track activator shows the track's number.
    @ViewBuilder private func strip(_ volume: DynamicSlot, _ select: DynamicSlot?, _ number: Int?,
                                    _ metrics: FLStripMetrics, _ slot: (FLStudioSwitch) -> DynamicSlot?) -> some View {
        if slots.app == .logic {
            logicStrip(volume, select, number, metrics, slot)
        } else if let select {
            mixerStrip(volume, select, number, metrics, slot)
        }
    }

    /// Layout B: Logic's own order. `number`: the track's place, nil for Stereo Out.
    private func logicStrip(_ volume: DynamicSlot, _ select: DynamicSlot?, _ number: Int?, _ metrics: FLStripMetrics,
                            _ slot: (FLStudioSwitch) -> DynamicSlot?) -> some View {
        let state = state(volume)
        let selected = select.flatMap(self.state)?.active == true
        let name = state?.title ?? ""
        let index = number.map { ($0 - 1) % slots.perGroup }
        let pan = index.flatMap { i in slots.pan.map { $0(i) } }.flatMap { slot -> LogicPanKnob.Model? in
            guard let s = self.state(slot), s.hidden != true else { return nil }
            return LogicPanKnob.Model(value: s.value ?? LogicPanKnob.centre, text: s.subtitle ?? "", name: name,
                                      enabled: controller.connected && state?.enabled == true,
                                      onChange: { controller.fader(slot.controlID, $0, $1) })
        }
        return LogicMixerStrip(
            metrics: metrics, name: name, volume: state?.value ?? slots.unity, unity: slots.unity,
            valueText: state?.subtitle ?? "", peakText: state?.note, levels: state?.levels ?? [], selected: selected,
            pan: pan,
            switches: number == nil ? [] : switches(slot),
            enabled: controller.connected && state?.enabled == true,
            onVolume: { controller.fader(volume.controlID, $0, $1) },
            onSelect: select.map { select in { if !selected { tap(select) } } })
            // Another bank's strip is another channel: a drag never carries over.
            .id("\(volume.controlID).\(group)")
    }

    private func mixerStrip(_ volume: DynamicSlot, _ select: DynamicSlot, _ number: Int?, _ metrics: FLStripMetrics,
                            _ slot: (FLStudioSwitch) -> DynamicSlot?) -> some View {
        let state = state(volume)
        let selected = self.state(select)?.active == true
        return FLMixerStrip(
            metrics: metrics, name: state?.title ?? "", color: state?.color, volume: state?.value ?? slots.unity,
            unity: slots.unity, valueText: slots.app == .ableton ? state?.subtitle ?? "" : nil,
            levels: state?.levels ?? [], selected: selected,
            switches: switches(slot),
            activator: slots.app == .ableton ? number : nil,
            enabled: controller.connected && state?.enabled == true,
            onVolume: { controller.fader(volume.controlID, $0, $1) },
            // The selected track's name opens its details.
            onSelect: { if !selected { tap(select) } else if hasDetail { showsDetail = true } })
            // Another group's track is another fader: a drag never carries over.
            .id("\(volume.controlID).\(group)")
    }

    /// Mute, solo and arm of a strip. A switch the track does not have (Live: no arm on a group
    /// track) has no press, so its place stays empty.
    private func switches(_ slot: (FLStudioSwitch) -> DynamicSlot?) -> [FLStripSwitch] {
        FLStudioSwitch.allCases.map { s in
            let slot = slot(s).flatMap { self.state($0)?.hidden == true ? nil : $0 }
            return FLStripSwitch(kind: s, on: slot.flatMap(self.state)?.active == true,
                                 press: slot.map { slot in { tap(slot) } })
        }
    }

    private func tap(_ slot: DynamicSlot) {
        controller.press(slot.controlID, .down)
        controller.press(slot.controlID, .up)
    }

    // MARK: Track groups

    private var group: Int {
        (0..<slots.groups).first { state(slots.group($0))?.active == true } ?? 0
    }

    private struct Range: Identifiable {
        let group: Int
        let second: Bool
        let title: String
        var id: String { title }
    }

    private var ranges: [Range] {
        let groups = (0..<slots.groups).flatMap { g -> [Range] in
            guard let s = state(slots.group(g)), s.hidden != true else { return [] }
            let first = g * slots.perGroup + 1
            guard halves else { return [Range(group: g, second: false, title: s.title ?? "")] }
            return [Range(group: g, second: false, title: "\(first)-\(first + 3)"),
                    Range(group: g, second: true, title: "\(first + 4)-\(first + 7)")]
        }
        // One group of five to eight tracks: the host shows no group keys, but an iPhone in portrait still needs
        // the two halves to reach tracks 5-8.
        guard groups.isEmpty, halves, (4..<8).contains(where: { state(slots.volume($0))?.hidden != true }) else {
            return groups
        }
        return [Range(group: 0, second: false, title: "1-4"), Range(group: 0, second: true, title: "5-8")]
    }

    /// iPad's Plugin area draws the Mixer | Plugin switch in its own header: the plug-in page then has one header
    /// row and the curve gets the height (design "A · Odak"). The Plugin area has no track groups to show.
    private func inlineSwitch(_ width: CGFloat) -> Bool { plugin && !short && !halves && width >= 560 }

    @ViewBuilder private func header(_ width: CGFloat) -> some View {
        if halves || width < 560 {
            VStack(spacing: 6) {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        areaSwitch
                        rangeButtons
                    }
                }
                .scrollIndicators(.hidden)
                silentNote
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 14) {
                areaSwitch
                rangeButtons
                silentNote
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// Track groups: not over the plug-in knobs.
    @ViewBuilder private var rangeButtons: some View {
        if !plugin && !pads { groupButtons }
    }

    private var groupButtons: some View {
        HStack(spacing: 2) {
            ForEach(ranges) { range in
                let selected = range.group == group && (!halves || range.second == secondHalf)
                Button {
                    secondHalf = range.second
                    if range.group != group { tap(slots.group(range.group)) }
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

    private enum Area: Hashable { case mixer, second, pads }

    /// The areas this page has now: Ableton Live's Clips; FL Studio's Plugin and Pads while FL Studio reports them.
    private var areas: [Area] {
        if slots.app == .ableton { return [.mixer, .second] }
        return [.mixer] + (hasPlugin ? [.second] : []) + (hasPads ? [.pads] : [])
    }

    private var area: Area { pads ? .pads : (clips || plugin) ? .second : .mixer }

    /// Ableton Live: Mixer or Clips, like the two views of Live itself. FL Studio: Mixer, Plugin, Pads.
    @ViewBuilder private var areaSwitch: some View {
        if areas.count > 1 {
            HStack(spacing: 2) {
                ForEach(areas, id: \.self) { item in
                    let selected = area == item
                    Button {
                        showsPads = item == .pads
                        showsArea = item == .second
                    } label: {
                        Text(item == .pads ? "Pads" : item == .mixer ? "Mixer" : slots.app == .ableton ? "Clips" : "Plugin")
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(selected ? DeckStyle.well : .clear).padding(.vertical, 4))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4)
            .background(Capsule().fill(DeckStyle.surface))
        }
    }

    /// The app sends nothing back: closed, or its "deckOS" output is not set up.
    /// The switch and the note, for the Plugin area's own header row.
    private var switchAndNote: some View {
        HStack(spacing: 10) {
            areaSwitch
            silentNote
        }
    }

    @ViewBuilder private var silentNote: some View {
        if let badge = state(slots.master)?.badge { BadgePill(text: badge) }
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
    /// The app's 0...1, where `unity` is 0 dB (FL Studio's 100%).
    let volume: Double
    let unity: Double
    /// Live's own text for the volume, such as "-3.2 dB"; nil: FL Studio's percent.
    let valueText: String?
    let levels: [Double]
    /// Selected in FL Studio.
    let selected: Bool
    /// Mute, solo, arm.
    let switches: [FLStripSwitch]
    /// Live's track activator instead of a mute key: the track's number, lit while the track plays.
    let activator: Int?
    let enabled: Bool
    let onVolume: (FaderPhase, Double) -> Void
    let onSelect: () -> Void
    /// Volume at the start of a drag and now: the knob moves with the finger, never jumps to it.
    @State private var drag: (start: Double, now: Double)?
    /// The value just sent, shown until the Mac reports it.
    @State private var sent: Double?
    /// False again also when the system takes the touch away, which skips `onEnded`.
    @GestureState private var touching = false
    /// Set by the touch's first move and kept until it ends: a swipe that turns later never
    /// takes the control (like `FLSlider`).
    @State private var vertical: Bool?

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
            FLStripKeys(name: name, switches: switches, activator: activator, sideBySide: metrics.sideBySide,
                        short: metrics.short).equatable()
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
        // Only under the finger: automation or the Mac's mouse passing 0 dB stays silent.
        .sensoryFeedback(.selection, trigger: shown == unity) { _, new in new && drag != nil }
    }

    /// Percent, dB and the track's colour; a tap selects the track, like its name.
    private var values: some View {
        VStack(spacing: metrics.short ? 1 : 4) {
            Text(valueText ?? "\(percent)%")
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
        vertical = nil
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
                    .fill(muted ? DeckStyle.offFill : DeckStyle.accent)
                    .frame(width: 6, height: max(0, geo.size.height - y - metrics.knob.height / 2))
                    .offset(y: y + metrics.knob.height / 2)
                // The 100% notch.
                Capsule()
                    .fill(Color(uiColor: .systemGray2))
                    .frame(width: 22, height: 2)
                    .offset(y: (1 - unity) * travel + metrics.knob.height / 2 - 1)
                Capsule()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: metrics.knob.width, height: metrics.knob.height)
                    .offset(y: y)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { set(unity) }
            // A touch without a move sends nothing, so a rest on the fader never changes the mix.
            .gesture(DragGesture(minimumDistance: 4)
                .updating($touching) { _, touching, _ in touching = true }
                .onChanged { g in
                    // A sideways swipe turns the page; it does not move the fader.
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
        .accessibilityValue(valueText ?? "\(percent)%")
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
struct FLMeter: View {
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
    /// Nil: the app has no detail window.
    let onDetails: (() -> Void)?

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
            if let onDetails {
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
    let activator: Int?
    let sideBySide: Bool
    let short: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.activator == b.activator && a.sideBySide == b.sideBySide && a.short == b.short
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

    @ViewBuilder private func key(_ kind: FLStudioSwitch) -> some View {
        let on = switches.contains { $0.kind == kind && $0.on }
        if let press = switches.first(where: { $0.kind == kind })?.press {
            Button(action: press) {
                Group {
                    switch kind {
                    case .mute:
                        if let activator { Text("\(activator)").fontWeight(.bold).monospacedDigit() }
                        else { Image(systemName: on ? "speaker.slash.fill" : "speaker.wave.2.fill") }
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
            .accessibilityLabel("\(kind.title(on: on)) \(name)")
            .accessibilityAddTraits(on ? .isSelected : [])
        } else {
            // Not on this track: its place stays empty, so the strips line up.
            Color.clear.frame(maxWidth: .infinity).frame(height: short ? 36 : 44)
        }
    }

    private func foreground(_ kind: FLStudioSwitch, _ on: Bool) -> Color {
        switch kind {
        // Live's activator is lit (yellow) while the track plays, dark when muted.
        case .mute where activator != nil: return on ? DeckStyle.secondaryText : .black
        case .mute: return on ? .white : DeckStyle.text
        case .solo: return on ? .black : DeckStyle.text
        case .arm: return on ? DeckStyle.danger : DeckStyle.secondaryText
        }
    }

    private func fill(_ kind: FLStudioSwitch, _ on: Bool) -> Color {
        if kind == .mute, activator != nil { return on ? DeckStyle.well : .yellow }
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
