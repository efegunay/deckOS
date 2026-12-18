import DeckCore
import SwiftUI

/// The EQ page of FL Studio's Plugin area (FLStudioEQ.swift, protocol.md 7.5): when the plug-in in front has a
/// template (Pro-Q 4 so far, FLEQProQ4.swift), presents a dark studio plug-in interface in two switchable iPad
/// layouts stored in `@AppStorage("flEQDesign")`:
/// - Variant A ("Classic", default): overview strip, focused zoomed curve, band chips, selected band card and
///   compare/globals bar.
/// - Variant B ("Full Curve"): full-range curve filling the page, compact floating band HUD near the selected
///   node (repositioning so it never hides the node) and a slim bottom edge bar for compare + globals.
/// iPhone (`narrow`) uses the stacked layout with the same dark plug-in look.
/// Display only: every part sends the page's own `eq.*` control IDs (security.md K1).
struct FLEQView<AreaSwitch: View>: View {
    let view: RemoteViewState
    let connected: Bool
    let onFader: (DynamicSlot, FaderPhase, Double) -> Void
    let press: (DynamicSlot) -> Void
    let hold: (DynamicSlot, Bool) -> Void
    let narrow: Bool
    /// Back to the plug-in's eight knobs.
    let showKnobs: () -> Void
    /// The page's Mixer | Plugin switch, at the start of this page's header on iPad (one row).
    let areaSwitch: AreaSwitch?

    @State private var selected: Int?
    /// FL Studio's spectrum behind the curve; remembered on this device. While on and shown, the page holds
    /// its header, which is how the Mac knows to ask Mixr for it (protocol.md 7.5).
    @AppStorage("flEQSpectrum") private var showsSpectrum = true
    /// User-selectable iPad layout design (A = Classic, B = Full Curve).
    @AppStorage("flEQDesign") private var design: FLEQDesign = .classic
    /// Values moved here, shown until the host's report catches up.
    @State private var live: [LiveKey: Double] = [:]
    @State private var ended: Set<LiveKey> = []
    /// Gain scale and output level moved here, shown until the host's report catches up.
    @State private var liveGlobal: [FLPluginSlot: Double] = [:]
    @State private var endedGlobal: Set<FLPluginSlot> = []
    /// Compare and undo, for the plug-in shown now (reset when another one comes to the front).
    @State private var ab = PluginAB<FLEQParamKey>()
    @State private var history = PluginHistory<FLEQParamKey>()
    /// Values when a drag began, and a drag's finished changes until every finger is up: one undo step.
    @State private var dragStart: [FLEQParamKey: Double] = [:]
    @State private var pending: [PluginChange<FLEQParamKey>] = []
    /// Bypass was turned on by the hold key, so its release turns it off again.
    @State private var holdingOriginal = false
    /// Focus: the curve shows two octaves each side of the selected band in Classic and iPhone layouts.
    private let focuses = true
    @State private var focusCenter: Double?
    /// A band soloed by holding its point (only if it was not soloed already).
    @State private var listening: Int?

    private struct LiveKey: Hashable {
        var band: Int
        var field: FLEQField
    }

    private func state(_ part: FLPluginSlot) -> ControlState? {
        view.states[DynamicSlot.flStudioPlugin(part).controlID]
    }

    private var template: FLEQTemplate? {
        state(.eqHeader)?.title.flatMap(FLEQTemplate.titled)
    }

    private var activeSlotSubtitle: String? {
        (0..<FLStudioPlugin.maxChips).lazy
            .compactMap { view.states[DynamicSlot.flStudioPlugin(.chip($0)).controlID] }
            .first { $0.active == true && $0.hidden != true }?
            .subtitle
    }

    private func bands(_ t: FLEQTemplate) -> [FLEQBandInfo] {
        FLEQBandInfo.bands(view.states, t).map { band in
            var band = band
            for (key, v) in live where key.band == band.id { band.values[key.field] = v }
            return band
        }
    }

    private func canSoloBand(_ band: FLEQBandInfo) -> Bool {
        guard let s = state(.eq(band.id, .solo)) else { return false }
        return s.hidden != true
    }

    var body: some View {
        if let t = template {
            let shown = bands(t)
            let current = shown.first { $0.id == selected } ?? shown.first
            Group {
                if narrow {
                    narrowLayout(t, shown, current)
                } else if design == .fullCurve {
                    fullCurveLayout(t, shown, current)
                } else {
                    classicLayout(t, shown, current)
                }
            }
            .padding(narrow ? 6 : 8)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.chassisRadius)
                    .fill(FLEQTheme.chassis)
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
            .environment(\.colorScheme, .dark)
            // The curve needs the height: the page title goes to one line on iPad.
            .preference(key: CompactPageHeaderKey.self, value: true)
            .task(id: showsSpectrum && enabled) {
                guard showsSpectrum && enabled else { return }
                let header = DynamicSlot.flStudioPlugin(.eqHeader)
                hold(header, true)
                // Until the page goes away, the switch turns off or the connection drops (protocol.md 7.5).
                while (try? await Task.sleep(for: .seconds(3600))) != nil {}
                hold(header, false)
            }
            .task(id: endedGlobal) {
                guard !endedGlobal.isEmpty, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                for slot in endedGlobal { liveGlobal[slot] = nil }
                endedGlobal = []
            }
            .onChange(of: instance) {
                ab = PluginAB()
                history.clear()
                dragStart = [:]
                pending = []
                // A hold on the plug-in that went away: its release must not bypass or solo the new one.
                holdingOriginal = false
                listening = nil
            }
            .onDisappear {
                holdOriginal(false)
                if let b = listening { listen(b, false) }
            }
            .onChange(of: current?.id, initial: true) { recenter(current, t, force: true) }
            .onChange(of: current?.values[.frequency]) { recenter(current, t, force: false) }
            .task(id: ended) {
                guard !ended.isEmpty, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                for key in ended { live[key] = nil }
                ended = []
            }
        }
    }

    // MARK: Layouts

    /// Variant A ("Classic"): overview strip, zoomed curve, band chips, selected band card, compare + globals bar.
    private func classicLayout(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        VStack(spacing: 6) {
            header(t, showSoloTrack: true)
            overview(t, shown, current)
            focusedCurve(t, shown, current)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            if !shown.isEmpty {
                FLEQBandChipsView(template: t, bands: shown, selectedID: current?.id, narrow: false) {
                    selected = $0
                }
            }
            if let current {
                FLEQBandCardView(
                    template: t,
                    band: current,
                    enabled: enabled,
                    canSolo: canSoloBand(current),
                    narrow: false,
                    onMove: { move($0, $1, $2, $3) },
                    onPick: pick,
                    onToggleBand: toggleBand,
                    onToggleSolo: toggleBandSolo
                )
            }
            compareBar(t, shown, slim: false, includeSolo: false)
        }
    }

    /// Variant B ("Full Curve"): full-range curve fills the page, compact floating panel moves clear of the
    /// selected node, and compare + globals live in a slim edge bar.
    private func fullCurveLayout(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        VStack(spacing: 6) {
            header(t, showSoloTrack: false)
            fullCurve(t, shown, current)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            compareBar(t, shown, slim: true, includeSolo: true)
        }
    }

    /// iPhone stacked layout with the studio plug-in styling (variant switch hidden).
    private func narrowLayout(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        VStack(spacing: 8) {
            header(t, showSoloTrack: true)
            overview(t, shown, current)
            focusedCurve(t, shown, current)
                .frame(maxHeight: .infinity)
                .layoutPriority(1)
            if !shown.isEmpty {
                FLEQBandChipsView(template: t, bands: shown, selectedID: current?.id, narrow: true) {
                    selected = $0
                }
            }
            ScrollView {
                VStack(spacing: 8) {
                    if let current {
                        FLEQBandCardView(
                            template: t,
                            band: current,
                            enabled: enabled,
                            canSolo: canSoloBand(current),
                            narrow: true,
                            onMove: { move($0, $1, $2, $3) },
                            onPick: pick,
                            onToggleBand: toggleBand,
                            onToggleSolo: toggleBandSolo
                        )
                    }
                    globalsStrip(t, stacked: true, includeSolo: false)
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 300)
            compareBar(t, shown, slim: false, includeSolo: false)
        }
    }

    // MARK: Sending (security.md K1: only the page's own eq.* control IDs)

    private var enabled: Bool { connected && state(.eqHeader)?.enabled == true }

    private func move(_ band: Int, _ field: FLEQField, _ phase: FaderPhase, _ value: Double) {
        move(band, field, phase, value, record: true)
    }

    private func move(_ band: Int, _ field: FLEQField, _ phase: FaderPhase, _ value: Double, record: Bool) {
        let key = LiveKey(band: band, field: field)
        if record { track(.band(band, field), phase, value, now: live[key] ?? state(.eq(band, field))?.value) }
        live[key] = value
        if phase == .end { ended.insert(key) } else { ended.remove(key) }
        onFader(.flStudioPlugin(.eq(band, field)), phase, value)
    }

    /// A choice: shape, slope or stereo placement.
    private func pick(_ band: Int, _ field: FLEQField, _ value: Double) {
        move(band, field, .begin, value)
        move(band, field, .end, value)
    }

    /// Band on/off or dynamics toggle: records one undo step, then presses the page's own key (security.md K1).
    private func toggleBand(_ band: FLEQBandInfo, _ field: FLEQField) {
        let on = field == .dynamics ? band.dynamics : band.enabled
        history.record([PluginChange(key: .band(band.id, field), old: on ? 1 : 0, new: on ? 0 : 1)])
        press(.flStudioPlugin(.eq(band.id, field)))
    }

    private func toggleBandSolo(_ bandID: Int) {
        press(.flStudioPlugin(.eq(bandID, .solo)))
    }

    private func globalValue(_ slot: FLPluginSlot) -> Double? {
        liveGlobal[slot] ?? state(slot)?.value
    }

    private func moveGlobal(_ slot: FLPluginSlot, _ phase: FaderPhase, _ value: Double, record: Bool = true) {
        if record, let g = Self.global(slot) { track(.global(g), phase, value, now: globalValue(slot)) }
        liveGlobal[slot] = value
        if phase == .end { endedGlobal.insert(slot) } else { endedGlobal.remove(slot) }
        onFader(.flStudioPlugin(slot), phase, value)
    }

    private func pressGlobal(_ slot: FLPluginSlot) {
        press(.flStudioPlugin(slot))
    }

    // MARK: Shared Subview Wiring

    private func header(_ t: FLEQTemplate, showSoloTrack: Bool) -> some View {
        let solo = state(.eqSolo)
        return FLEQHeaderView(
            title: t.title,
            slotSubtitle: activeSlotSubtitle,
            bypassed: state(.eqHeader)?.active == true,
            narrow: narrow,
            design: $design,
            showSoloTrack: showSoloTrack && solo != nil && solo?.hidden != true,
            soloTrackOn: solo?.active == true,
            soloTrackEnabled: connected && solo?.enabled == true,
            soloTrackSubtitle: solo?.subtitle ?? "",
            showsSpectrum: showsSpectrum,
            onSoloTrack: { pressGlobal(.eqSolo) },
            onToggleSpectrum: { showsSpectrum.toggle() },
            onShowKnobs: showKnobs
        ) {
            if let areaSwitch { areaSwitch }
        }
    }

    // MARK: Focus

    /// Two octaves each side of the focus, kept inside the curve's range.
    private var window: ClosedRange<Double>? {
        guard focuses, let c = focusCenter else { return nil }
        let full = FLEQTheme.fullLowHz...FLEQTheme.fullHighHz
        var lo = c / 4, hi = c * 4
        if lo < full.lowerBound { hi *= full.lowerBound / lo; lo = full.lowerBound }
        if hi > full.upperBound { lo *= full.upperBound / hi; hi = full.upperBound }
        return lo...hi
    }

    /// Centre on the band: when another one is picked, or when its point leaves the window.
    private func recenter(_ band: FLEQBandInfo?, _ t: FLEQTemplate, force: Bool) {
        guard let hz = band?.values[.frequency].flatMap({ t.fields[.frequency]?.scale.real($0) }) else { return }
        if force || window.map({ !(($0.lowerBound * 1.2)...($0.upperBound / 1.2)).contains(hz) }) ?? true {
            focusCenter = hz
        }
    }

    @ViewBuilder
    private func overview(_ t: FLEQTemplate, _ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        if let window {
            FLEQOverview(template: t, bands: bands, gainScale: scale(t), window: window,
                         selected: current?.id, select: { selected = $0 })
                .frame(height: narrow ? 30 : 38)
        }
    }

    // MARK: Listen (band solo while a point is held)

    private func listen(_ band: Int, _ on: Bool) {
        let slot = FLPluginSlot.eq(band, .solo)
        let s = state(slot)
        if on {
            guard enabled, listening == nil, let s, s.hidden != true, s.active != true else { return }
            listening = band
            press(.flStudioPlugin(slot))
        } else {
            guard listening == band else { return }
            listening = nil
            if let s, s.hidden != true { press(.flStudioPlugin(slot)) }
        }
    }

    private func scale(_ t: FLEQTemplate) -> Double {
        globalValue(.eqScale).flatMap(t.gainScale.scale.real) ?? 1
    }

    /// Zoomed curve for Variant A ("Classic") and iPhone.
    private func focusedCurve(_ t: FLEQTemplate, _ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        let output = globalValue(.eqOutput).map(t.outputDB) ?? 0
        let spectrum = showsSpectrum ? state(.eqHeader)?.levels : nil
        return FLEQCurveView(
            template: t, bands: bands, gainScale: scale(t), outputDB: output, spectrum: spectrum,
            selected: current?.id, enabled: enabled, window: window,
            select: { selected = $0 }, move: move, listen: listen, listening: listening
        )
        .overlay(alignment: .topLeading) {
            if let window, !narrow {
                let lo = Self.hzText(window.lowerBound)
                let hi = Self.hzText(window.upperBound)
                hudTag("Focus · \(lo) – \(hi) · Hold point to listen", color: FLEQTheme.textSecondary)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let b = listening {
                hudTag("Band \(b + 1) solo · Slide to sweep", color: FLEQTheme.dynamic)
            }
        }
        .overlay {
            if bands.isEmpty { emptyBandsNotice(t) }
        }
    }

    /// Full-range curve with floating band HUD for Variant B ("Full Curve").
    private func fullCurve(_ t: FLEQTemplate, _ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        let output = globalValue(.eqOutput).map(t.outputDB) ?? 0
        let spectrum = showsSpectrum ? state(.eqHeader)?.levels : nil
        return FLEQCurveView(
            template: t, bands: bands, gainScale: scale(t), outputDB: output, spectrum: spectrum,
            selected: current?.id, enabled: enabled, window: nil,
            select: { selected = $0 }, move: move, listen: listen, listening: listening
        ) {
            if let current {
                FLEQFloatingBandPanel(
                    template: t,
                    band: current,
                    bands: bands,
                    enabled: enabled,
                    canSolo: canSoloBand(current),
                    onSelectBand: { selected = $0 },
                    onMove: { move($0, $1, $2, $3) },
                    onPick: pick,
                    onToggleBand: toggleBand,
                    onToggleSolo: toggleBandSolo
                )
            }
        }
        .overlay(alignment: .topTrailing) {
            if let b = listening {
                hudTag("Band \(b + 1) solo · Slide to sweep", color: FLEQTheme.dynamic)
            }
        }
        .overlay {
            if bands.isEmpty { emptyBandsNotice(t) }
        }
    }

    private func hudTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(FLEQTheme.panel.opacity(0.88))
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
            .padding(10)
            .allowsHitTesting(false)
    }

    private func emptyBandsNotice(_ t: FLEQTemplate) -> some View {
        Text("No active bands in \(t.title)")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(FLEQTheme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                Capsule()
                    .fill(FLEQTheme.panel.opacity(0.9))
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
            .allowsHitTesting(false)
    }

    private static func hzText(_ hz: Double) -> String {
        hz >= 1000
            ? String(format: hz >= 10000 ? "%.0f kHz" : "%.1f kHz", hz / 1000)
            : String(format: "%.0f Hz", hz)
    }

    private func globalsStrip(_ t: FLEQTemplate, stacked: Bool, includeSolo: Bool) -> some View {
        FLEQGlobalsStrip(
            template: t,
            scaleState: state(.eqScale),
            scaleValue: globalValue(.eqScale),
            outputState: state(.eqOutput),
            outputValue: globalValue(.eqOutput),
            soloState: state(.eqSolo),
            autoGainState: state(.eqAutoGain),
            bypassState: state(.eqBypass),
            connected: connected,
            enabled: enabled,
            stacked: stacked,
            includeSolo: includeSolo,
            onMoveGlobal: { moveGlobal($0, $1, $2) },
            onPressGlobal: pressGlobal
        )
    }

    // MARK: Compare and undo (PluginCompareBar, FLEQCompare)

    /// The plug-in shown now: compare and undo start afresh for another one.
    private var instance: String {
        let header = view.states[DynamicSlot.flStudioPlugin(.header).controlID]
        // The chip of the plug-in shown says which track and slot it is on: two Pro-Qs differ by it.
        let place = (0..<FLStudioPlugin.maxChips).lazy
            .compactMap { view.states[DynamicSlot.flStudioPlugin(.chip($0)).controlID] }
            .first { $0.active == true && $0.hidden != true }
        return [header?.title, header?.subtitle, place?.title, place?.subtitle, state(.eqSolo)?.subtitle,
                template?.title].map { $0 ?? "" }.joined(separator: "|")
    }

    private static func global(_ slot: FLPluginSlot) -> FLEQGlobal? {
        switch slot {
        case .eqScale: return .gainScale
        case .eqOutput: return .output
        default: return nil
        }
    }

    private static func slot(_ g: FLEQGlobal) -> FLPluginSlot? {
        switch g {
        case .gainScale: return .eqScale
        case .output: return .eqOutput
        default: return nil
        }
    }

    /// A drag's start and end: changes that end while another finger still moves join it in one undo step.
    private func track(_ key: FLEQParamKey, _ phase: FaderPhase, _ value: Double, now: Double?) {
        switch phase {
        case .begin:
            if dragStart[key] == nil { dragStart[key] = now ?? value }
        case .change:
            break
        case .end:
            guard let old = dragStart.removeValue(forKey: key) else { return }
            pending.append(PluginChange(key: key, old: old, new: value))
            if dragStart.isEmpty {
                history.record(pending)
                pending = []
            }
        }
    }

    private func current(_ t: FLEQTemplate, _ shown: [FLEQBandInfo]) -> [FLEQParamKey: Double] {
        let bands = Dictionary(uniqueKeysWithValues: shown.map {
            ($0.id, FLEQBand(used: true, enabled: $0.enabled, dynamics: $0.dynamics, values: $0.values))
        })
        return FLEQCompare.values(t, bands: bands, gainScale: globalValue(.eqScale), output: globalValue(.eqOutput))
    }

    /// Sends values back through the page's own controls; on/off goes as the band's key when it differs.
    private func apply(_ writes: [FLEQParamKey: Double], _ t: FLEQTemplate, _ shown: [FLEQBandInfo]) {
        let now = current(t, shown)
        let sendable = FLEQCompare.sendable(writes, t, used: Set(shown.map(\.id)))
        for (key, v) in sendable {
            let old = now[key] ?? v
            switch key {
            case .band(let b, let field) where field == .enabled || field == .dynamics:
                guard (old >= 0.5) != (v >= 0.5) else { continue }
                press(.flStudioPlugin(.eq(b, field)))
            case .band(let b, let field):
                move(b, field, .begin, v, record: false)
                move(b, field, .end, v, record: false)
            case .global(let g):
                guard let slot = Self.slot(g) else { continue }
                moveGlobal(slot, .begin, v, record: false)
                moveGlobal(slot, .end, v, record: false)
            }
        }
    }

    private func compareBar(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], slim: Bool, includeSolo: Bool) -> some View {
        let bypass = state(.eqBypass)
        return PluginCompareBar(
            compact: narrow,
            enabled: enabled,
            canBypass: bypass != nil && bypass?.hidden != true,
            onB: ab.active == .b,
            otherDiffers: ab.otherDiffers(current: current(t, shown)),
            canUndo: history.canUndo,
            canRedo: history.canRedo,
            original: holdOriginal,
            select: { slot in
                guard slot != ab.active else { return }
                settle()
                apply(ab.switchTo(slot, current: current(t, shown)), t, shown)
                // Undo is per setting: undoing across a switch would write one slot's past into the other.
                history.clear()
            },
            copy: { ab.copyToOther(current: current(t, shown)) },
            undo: {
                settle()
                if let w = history.undo() { apply(w, t, shown) }
            },
            redo: {
                settle()
                if let w = history.redo() { apply(w, t, shown) }
            },
            slim: slim
        ) {
            // iPad: the whole plug-in's settings at the end of the bar; iPhone has them under the band.
            if !narrow {
                globalsStrip(t, stacked: false, includeSolo: includeSolo)
            }
        }
    }

    /// Ends any drag still open (a gesture the system cancelled without an end) before compare or undo.
    private func settle() {
        if !pending.isEmpty { history.record(pending) }
        dragStart = [:]
        pending = []
    }

    /// Hold for the original: bypass on while held, unless it was already on.
    private func holdOriginal(_ down: Bool) {
        if down {
            guard enabled, !holdingOriginal, let s = state(.eqBypass), s.hidden != true, s.enabled == true,
                  s.active != true else { return }
            holdingOriginal = true
            press(.flStudioPlugin(.eqBypass))
        } else {
            guard holdingOriginal else { return }
            holdingOriginal = false
            press(.flStudioPlugin(.eqBypass))
        }
    }
}

#if DEBUG
/// Self-contained Pro-Q 4 sample data for Xcode Previews (Classic, Full Curve and iPhone).
private enum FLEQPreviewSample {
    static var state: RemoteViewState {
        let t = FLEQTemplate.proQ4
        var states: [String: ControlState] = [:]

        func set(_ slot: FLPluginSlot, _ state: ControlState) {
            states[DynamicSlot.flStudioPlugin(slot).controlID] = state
        }

        // Realistic 24-band RTA spectrum contour.
        let spectrum: [Double] = [
            0.35, 0.52, 0.68, 0.74, 0.66, 0.58, 0.54, 0.61,
            0.57, 0.49, 0.44, 0.52, 0.56, 0.51, 0.47, 0.43,
            0.39, 0.36, 0.33, 0.30, 0.25, 0.21, 0.16, 0.12
        ]

        set(.chip(0), ControlState(title: "Pro-Q 4", enabled: true, subtitle: "Vocal Bus · Slot 2", active: true))
        set(.eqHeader, ControlState(title: t.title, enabled: true, active: nil, levels: spectrum))
        set(.eqSolo, ControlState(title: "Solo", enabled: true, subtitle: "Vocal Bus", active: false))
        set(.eqBypass, ControlState(title: "Bypass", enabled: true, active: false))
        set(.eqAutoGain, ControlState(title: "Auto Gain", enabled: true, active: true))
        set(.eqScale, ControlState(title: "Gain Scale", value: 0.5, enabled: true))
        set(.eqOutput, ControlState(title: "Output Level", value: 0.49, enabled: true))

        func addBand(
            _ index: Int,
            enabled: Bool = true,
            solo: Bool = false,
            dynamics: Bool = false,
            hz: Double,
            gain: Double,
            q: Double,
            shape: FLEQShape,
            slopeChoice: Int = 4,
            stereoChoice: Int = 2,
            dynRange: Double = 0
        ) {
            set(.eq(index, .used), ControlState(enabled: true, active: true))
            set(.eq(index, .enabled), ControlState(enabled: true, active: enabled))
            set(.eq(index, .solo), ControlState(enabled: true, active: solo))
            set(.eq(index, .dynamics), ControlState(enabled: true, active: dynamics))
            if let s = t.fields[.frequency]?.scale {
                set(.eq(index, .frequency), ControlState(value: s.value(ofReal: hz), enabled: true))
            }
            if let s = t.fields[.gain]?.scale {
                set(.eq(index, .gain), ControlState(value: s.value(ofReal: gain), enabled: true))
            }
            if let s = t.fields[.q]?.scale {
                set(.eq(index, .q), ControlState(value: s.value(ofReal: q), enabled: true))
            }
            if let v = t.value(of: shape) {
                set(.eq(index, .shape), ControlState(value: v, enabled: true))
            }
            if let s = t.fields[.slope]?.scale {
                set(.eq(index, .slope), ControlState(value: s.value(ofChoice: slopeChoice), enabled: true))
            }
            if let s = t.fields[.stereo]?.scale {
                set(.eq(index, .stereo), ControlState(value: s.value(ofChoice: stereoChoice), enabled: true))
            }
            if let s = t.fields[.dynamicRange]?.scale {
                set(.eq(index, .dynamicRange), ControlState(value: s.value(ofReal: dynRange), enabled: true))
            }
        }

        addBand(0, hz: 75, gain: 0, q: 0.71, shape: .lowCut, slopeChoice: 4)
        addBand(1, hz: 210, gain: -2.4, q: 1.4, shape: .bell)
        addBand(2, dynamics: true, hz: 880, gain: -1.8, q: 2.2, shape: .bell, dynRange: -4.2)
        addBand(3, hz: 3200, gain: 3.4, q: 1.5, shape: .bell)
        addBand(4, hz: 10500, gain: 2.8, q: 0.85, shape: .highShelf, stereoChoice: 4)

        let page = PageLayout(pageID: "fl", title: "FL Studio", controls: [])
        let layout = Layout(grid: Grid(columns: 5, rows: 3), pages: [page], currentPageID: "fl")
        let snapshot = SnapshotBody(epoch: "preview", revision: 1, layoutRevision: 1, layout: layout, states: states)
        return RemoteViewState(snapshot: snapshot)
    }
}

#Preview("Variant A — Classic (iPad)") {
    FLEQView(
        view: FLEQPreviewSample.state,
        connected: true,
        onFader: { _, _, _ in },
        press: { _ in },
        hold: { _, _ in },
        narrow: false,
        showKnobs: {},
        areaSwitch: EmptyView()
    )
    .padding(12)
    .background(Color.black)
}

#Preview("Variant B — Full Curve (iPad)") {
    FLEQPreviewHost(design: .fullCurve, narrow: false)
}

#Preview("iPhone Stacked") {
    FLEQPreviewHost(design: .classic, narrow: true)
}

private struct FLEQPreviewHost: View {
    let design: FLEQDesign
    let narrow: Bool
    @AppStorage("flEQDesign") private var storedDesign: FLEQDesign = .classic

    var body: some View {
        FLEQView(
            view: FLEQPreviewSample.state,
            connected: true,
            onFader: { _, _, _ in },
            press: { _ in },
            hold: { _, _ in },
            narrow: narrow,
            showKnobs: {},
            areaSwitch: EmptyView()
        )
        .padding(narrow ? 6 : 12)
        .background(Color.black)
        .onAppear { storedDesign = design }
    }
}
#endif
