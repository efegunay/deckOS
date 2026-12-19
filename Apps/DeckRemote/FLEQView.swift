import DeckCore
import SwiftUI

/// The EQ page of FL Studio's Plugin area (FLStudioEQ.swift, protocol.md 7.5): when the plug-in in front has a
/// template (Pro-Q 4 so far, FLEQProQ4.swift), a large curve to drag, and the selected band's shape, slope,
/// stereo placement, on/off and value fields. Display only: every part sends the page's own control IDs (K1).
///
/// Layout (draft 2, 2026-12-19): what the plug-in keeps in menus is one tap here. The curve shows the whole
/// range; Focus zooms it to two octaves around the selected band, with the whole range above it. Holding a point
/// still solos its band until the finger lifts; a double tap on it sets its gain to 0 dB. iPad: gain scale and
/// output as tall faders beside the curve, under it the band's shapes, slope and placement laid open, then its
/// value fields. iPhone: the same in tabs under the curve. Both: the compare bar (hold for the original, A/B,
/// undo) at the bottom, kept on this device (`PluginCompareBar`, `FLEQCompare`).
struct FLEQView<AreaSwitch: View>: View {
    let view: RemoteViewState
    let connected: Bool
    let onFader: (DynamicSlot, FaderPhase, Double) -> Void
    let press: (DynamicSlot) -> Void
    let hold: (DynamicSlot, Bool) -> Void
    let narrow: Bool
    /// Back to the plug-in's eight knobs.
    let showKnobs: () -> Void
    /// The page's Mixer | Plugin switch, at the start of this page's header on iPad (one row, as in the design).
    let areaSwitch: AreaSwitch?

    @State private var selected: Int?
    /// FL Studio's spectrum behind the curve; remembered on this device. While on and shown, the page holds
    /// its header, which is how the Mac knows to ask Mixr for it (protocol.md 7.5).
    @AppStorage("flEQSpectrum") private var showsSpectrum = true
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
    /// Focus: the curve shows two octaves each side of the selected band (the whole range is above it);
    /// off, the whole range. Remembered on this device.
    @AppStorage("flEQFocus") private var focuses = false
    /// iPhone: which of the band's panels shows under the curve.
    @State private var panel = Panel.band

    private enum Panel: String, CaseIterable, Identifiable {
        case band = "Band", shape = "Shape", dynamics = "Dynamics", global = "Global"
        var id: Self { self }
    }
    @State private var focusCenter: Double?
    /// A band soloed by holding its point (only if it was not soloed already).
    @State private var listening: Int?

    private struct LiveKey: Hashable {
        var band: Int
        var field: FLEQField
    }

    private func state(_ part: FLPluginSlot) -> ControlState? { view.states[DynamicSlot.flStudioPlugin(part).controlID] }

    private var template: FLEQTemplate? { state(.eqHeader)?.title.flatMap(FLEQTemplate.titled) }

    private func bands(_ t: FLEQTemplate) -> [FLEQBandInfo] {
        FLEQBandInfo.bands(view.states, t).map { band in
            var band = band
            for (key, v) in live where key.band == band.id { band.values[key.field] = v }
            return band
        }
    }

    var body: some View {
        if let t = template {
            let shown = bands(t)
            let current = shown.first { $0.id == selected } ?? shown.first
            Group {
                if narrow {
                    // iPhone upright (design "A · Odak", iPhone): the curve on top, the band under it, compare
                    // at the thumb.
                    VStack(spacing: 8) {
                        header(t)
                        overview(t, shown)
                        curve(t, shown, current).frame(maxHeight: .infinity).layoutPriority(1)
                        chips(t, shown, current)
                        Picker("Panel", selection: $panel) {
                            ForEach(Panel.allCases.filter { $0 != .dynamics || t.fields[.dynamics] != nil }) {
                                Text($0.rawValue).tag($0)
                            }
                        }
                        .pickerStyle(.segmented)
                        ScrollView { phonePanel(t, current) }
                            .scrollIndicators(.hidden)
                            .frame(maxHeight: 230)
                        compareBar(t, shown)
                    }
                } else {
                    // iPad: the curve with the whole plug-in's faders beside it, band chips, the selected
                    // band laid open, the compare bar.
                    VStack(spacing: 6) {
                        header(t)
                        overview(t, shown)
                        HStack(spacing: 6) {
                            curve(t, shown, current).frame(maxWidth: .infinity, maxHeight: .infinity)
                            rail(t)
                        }
                        .layoutPriority(1)
                        chips(t, shown, current)
                        if let current { inspector(t, current) }
                        compareBar(t, shown)
                    }
                }
            }
            // The curve needs the height: the page title goes to one line on iPad.
            .preference(key: CompactPageHeaderKey.self, value: true)
            .task(id: showsSpectrum && enabled) {
                guard showsSpectrum && enabled else { return }
                let header = DynamicSlot.flStudioPlugin(.eqHeader)
                hold(header, true)
                // Until the page goes away, the switch turns off or the connection drops.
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

    // MARK: Sending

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

    // MARK: Parts

    /// The page's Mixer | Plugin switch, the plug-in and where it sits, then the page's switches; named on iPad,
    /// symbols on iPhone.
    private func header(_ t: FLEQTemplate) -> some View {
        HStack(spacing: 10) {
            if let areaSwitch { areaSwitch }
            pluginChip(t)
            if state(.eqHeader)?.active == true {
                Text("Bypassed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DeckStyle.warn)
            }
            Spacer(minLength: 4)
            // Solo of the plug-in's mixer track: the spectrum is FL Studio's whole output, so soloed it shows
            // this track (FLStudioEQ.swift). Yellow like the mixer's solo key.
            if let solo = state(.eqSolo), solo.hidden != true {
                switchButton(narrow ? "S" : "Solo track", nil, on: solo.active == true, onColor: .yellow,
                             enabled: connected && solo.enabled == true) { press(.flStudioPlugin(.eqSolo)) }
                    .accessibilityLabel("Solo \(solo.subtitle ?? "")")
            }
            switchButton("Spectrum", "waveform.path.ecg", on: showsSpectrum) { showsSpectrum.toggle() }
            switchButton("Knobs", "dial.medium", on: false, action: showKnobs)
        }
    }

    /// The plug-in and its slot in an outlined capsule, as in the design.
    private func pluginChip(_ t: FLEQTemplate) -> some View {
        let place = (0..<FLStudioPlugin.maxChips).lazy
            .compactMap { view.states[DynamicSlot.flStudioPlugin(.chip($0)).controlID] }
            .first { $0.active == true && $0.hidden != true }
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.orange)
                .frame(width: 12, height: 12)
            Text(t.title)
                .font(.headline)
                .lineLimit(1)
            if !narrow, let at = place?.subtitle, !at.isEmpty {
                Text("· \(at)")
                    .font(.subheadline)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DeckStyle.accent, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }

    /// A switch of the page: a named capsule on iPad, a round symbol on iPhone.
    private func switchButton(_ name: String, _ symbol: String?, on: Bool, onColor: Color = DeckStyle.accent,
                              enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if narrow, let symbol {
                    Image(systemName: symbol).frame(width: 44, height: 44)
                } else {
                    Text(name).lineLimit(1).padding(.horizontal, 14).frame(minWidth: 44, minHeight: 44)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(on ? (onColor == .yellow ? Color.black : Color.white) : DeckStyle.text)
            .background(Capsule().fill(on ? onColor : DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(name)
        .accessibilityValue(on ? "On" : "Off")
    }

    // MARK: Focus

    /// Two octaves each side of the focus, kept inside the curve's range.
    private var window: ClosedRange<Double>? {
        guard focuses, let c = focusCenter else { return nil }
        let full = FLEQCurveView.fullLow...FLEQCurveView.fullHigh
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

    @ViewBuilder private func overview(_ t: FLEQTemplate, _ bands: [FLEQBandInfo]) -> some View {
        if let window {
            FLEQOverview(template: t, bands: bands, gainScale: scale(t), window: window, select: { selected = $0 })
                .frame(height: narrow ? 30 : 40)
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

    private func scale(_ t: FLEQTemplate) -> Double { globalValue(.eqScale).flatMap(t.gainScale.scale.real) ?? 1 }

    private func curve(_ t: FLEQTemplate, _ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        let output = globalValue(.eqOutput).map(t.outputDB) ?? 0
        let spectrum = showsSpectrum ? state(.eqHeader)?.levels : nil
        return FLEQCurveView(template: t, bands: bands, gainScale: scale(t), outputDB: output, spectrum: spectrum,
                             selected: current?.id, enabled: enabled, window: window,
                             select: { selected = $0 }, move: move, listen: listen, listening: listening,
                             reset: { b in
                                 if let band = bands.first(where: { $0.id == b }) { setGain(t, band, toDB: 0) }
                             })
            .overlay(alignment: .topLeading) {
                if let b = listening {
                    tag("Band \(b + 1) solo while held · slide to sweep", color: .cyan)
                } else if !narrow {
                    let focus = window.map { "Focus · \(Self.hzText($0.lowerBound)) – \(Self.hzText($0.upperBound)) · " }
                    tag((focus ?? "") + "two fingers: Q · hold a point to listen · double tap: 0 dB",
                        color: DeckStyle.secondaryText)
                }
            }
            .overlay(alignment: .topTrailing) { focusButton(current) }
    }

    /// Focus on or off: the whole range, or two octaves each side of the selected band.
    private func focusButton(_ current: FLEQBandInfo?) -> some View {
        Button { focuses.toggle() } label: {
            Label(focuses ? "Full range" : "Focus band \(current.map { "\($0.id + 1)" } ?? "")",
                  systemImage: focuses ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .labelStyle(FocusLabel(iconOnly: narrow))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.offFill))
        }
        .buttonStyle(.plain)
        .disabled(current == nil)
        .padding(8)
    }

    private struct FocusLabel: LabelStyle {
        let iconOnly: Bool

        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 6) {
                configuration.icon
                if !iconOnly { configuration.title }
            }
        }
    }

    /// The whole plug-in beside the curve (iPad): gain scale ("how much EQ") and output level as tall faders.
    private func rail(_ t: FLEQTemplate) -> some View {
        HStack(spacing: 4) {
            ForEach([FLPluginSlot.eqScale, .eqOutput], id: \.self) { slot in
                let s = state(slot)
                let v = globalValue(slot)
                FLEQRailFader(name: slot == .eqScale ? "EQ AMT" : "OUT", text: globalText(t, slot, v), value: v,
                              enabled: enabled && s?.enabled == true,
                              mark: slot == .eqScale ? t.gainScale.scale.value(ofReal: 1) : t.output.scale.value(ofReal: 0),
                              onChange: { moveGlobal(slot, $0, $1) })
                    .accessibilityLabel(s?.title ?? "")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .frame(width: 112)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    private func globalText(_ t: FLEQTemplate, _ slot: FLPluginSlot, _ v: Double?) -> String {
        slot == .eqScale
            ? v.flatMap(t.gainScale.scale.real).map { String(format: "%.0f %%", $0 * 100) } ?? ""
            : v.map { t.outputDB($0) }.map { $0.isFinite ? String(format: "%+.1f dB", $0) : "-inf dB" } ?? ""
    }

    /// A band's gain set to `db`, or turned upside down: one undo step, sent as the band's own gain fader (K1).
    private func setGain(_ t: FLEQTemplate, _ band: FLEQBandInfo, toDB db: Double? = nil) {
        guard enabled, band.values[.shape].flatMap(t.shape(value:))?.hasGain != false,
              let scale = t.fields[.gain]?.scale, let now = band.values[.gain].flatMap(scale.real) else { return }
        pick(band.id, .gain, scale.value(ofReal: db ?? -now))
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9).fill(DeckStyle.well))
            .padding(10)
            .allowsHitTesting(false)
    }

    private static func hzText(_ hz: Double) -> String {
        hz >= 1000 ? String(format: hz >= 10000 ? "%.0f kHz" : "%.1f kHz", hz / 1000) : String(format: "%.0f Hz", hz)
    }

    /// The bands as chips: number, shape and frequency.
    private func chips(_ t: FLEQTemplate, _ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(bands) { band in
                    let isCurrent = band.id == current?.id
                    let shape = band.values[.shape].flatMap(t.shape(value:))
                    Button { selected = band.id } label: {
                        HStack(spacing: 6) {
                            Text("\(band.id + 1)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.black)
                                .frame(width: 26, height: 26)
                                .background(RoundedRectangle(cornerRadius: 7).fill(band.color))
                            if let shape {
                                FLEQShapeIcon(shape: shape)
                                    .foregroundStyle(band.color)
                                    .frame(width: 20, height: 12)
                            }
                            if !narrow {
                                Text(FLStudioEQ.text(t, .frequency, band.values[.frequency]))
                                    .font(.footnote.weight(isCurrent ? .semibold : .regular))
                                    .monospacedDigit()
                                if band.dynamics { badge("DYN", .cyan) }
                                // A band outside the main curve (Mid, Side, Left, Right) says which.
                                if !band.inMainCurve(t), let place = placement(t, band).label {
                                    badge(String(place.prefix(1)), band.color)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.white, lineWidth: isCurrent ? 2 : 0))
                        .opacity(band.enabled ? 1 : 0.45)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Band \(band.id + 1)")
                    .accessibilityValue(band.enabled ? "On" : "Off")
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity)
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(DeckStyle.offFill))
    }

    // MARK: The selected band

    private func shape(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> FLEQShape? {
        band.values[.shape].flatMap(t.shape(value:))
    }

    /// The band's stereo placement: its choice and that choice's name.
    private func placement(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> (index: Int?, label: String?) {
        let param = t.fields[.stereo]
        let i = band.values[.stereo].flatMap { param?.scale.real($0) }.map { Int($0) }
        return (i, i.flatMap { i in param.flatMap { $0.labels.indices.contains(i) ? $0.labels[i] : nil } })
    }

    /// The band's number, shape and placement.
    private func name(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        HStack(spacing: 10) {
            Text("\(band.id + 1)")
                .font(.title3.weight(.heavy))
                .foregroundStyle(Color.black)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(band.color.opacity(band.enabled ? 1 : 0.4)))
            VStack(alignment: .leading, spacing: 2) {
                Text(shape(t, band)?.title ?? "").font(.headline).lineLimit(1)
                Text([placement(t, band).label, band.enabled ? "on" : "off"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// A part of the band with its name above it.
    private func labeled<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DeckStyle.secondaryText)
                .lineLimit(1)
            content()
        }
    }

    /// The selected band on iPad: shapes, slope, placement and on/off laid open, then the value fields with
    /// Listen, Flip and Dyn.
    private func inspector(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let hasGain = shape(t, band)?.hasGain != false
        let shapes = labeled("SHAPE") { shapeStrip(t, band) }
        let slope = labeled("SLOPE") { slopeStepper(t, band) }
        let place = labeled("PLACEMENT") { placementBar(t, band, fills: false) }
        let on = labeled("BAND") { onKey(band).frame(width: 64) }
        return VStack(spacing: 8) {
            // Narrow iPad windows: the choices on a line of their own, scrolling sideways.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 10) {
                    name(t, band).frame(width: 150, alignment: .leading)
                    shapes
                    slope
                    place
                    Spacer(minLength: 0)
                    on
                }
                VStack(spacing: 8) {
                    HStack(alignment: .bottom, spacing: 10) {
                        name(t, band)
                        Spacer(minLength: 0)
                        on
                    }
                    ScrollView(.horizontal) {
                        HStack(alignment: .bottom, spacing: 10) {
                            shapes
                            slope
                            place
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            HStack(alignment: .center, spacing: 10) {
                field(t, band, .frequency, usable: enabled, large: true)
                field(t, band, .gain, usable: enabled && hasGain, large: true)
                field(t, band, .q, usable: enabled, large: false)
                if t.fields[.dynamicRange] != nil {
                    field(t, band, .dynamicRange, usable: enabled && hasGain, large: false)
                }
                VStack(spacing: 6) {
                    listenButton(band)
                    HStack(spacing: 6) {
                        flipKey(t, band)
                        dynKey(t, band)
                    }
                }
                .frame(width: 170)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    /// The selected band on iPhone, a panel at a time: values, shape and placement, dynamics, the whole plug-in.
    @ViewBuilder private func phonePanel(_ t: FLEQTemplate, _ band: FLEQBandInfo?) -> some View {
        if panel == .global {
            globals(t)
        } else if let band {
            let hasGain = shape(t, band)?.hasGain != false
            VStack(alignment: .leading, spacing: 8) {
                switch panel {
                case .band, .global:
                    field(t, band, .frequency, usable: enabled, large: true)
                    HStack(spacing: 8) {
                        field(t, band, .gain, usable: enabled && hasGain, large: false)
                        field(t, band, .q, usable: enabled, large: false)
                    }
                    HStack(spacing: 8) {
                        onKey(band)
                        listenButton(band)
                        flipKey(t, band)
                    }
                case .shape:
                    labeled("SHAPE") { shapeGrid(t, band) }
                    if shape(t, band)?.hasSlope == true { labeled("SLOPE") { slopeStepper(t, band) } }
                    labeled("PLACEMENT") { placementBar(t, band, fills: true) }
                case .dynamics:
                    HStack(spacing: 8) {
                        dynKey(t, band).frame(width: 96)
                        if t.fields[.dynamicRange] != nil {
                            field(t, band, .dynamicRange, usable: enabled && hasGain, large: false)
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        }
    }

    /// One shape, a tap to choose it.
    private func shapeButton(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ s: FLEQShape, titled: Bool) -> some View {
        let on = s == shape(t, band)
        return Button {
            if let value = t.value(of: s) { pick(band.id, .shape, value) }
        } label: {
            VStack(spacing: 3) {
                FLEQShapeIcon(shape: s).frame(width: 26, height: 16)
                if titled {
                    Text(s.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(on ? Color.black : DeckStyle.text)
            .frame(minWidth: 42, maxWidth: titled ? .infinity : 42, minHeight: titled ? 50 : 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(on ? band.color : DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(s.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Every shape in a row (iPad).
    private func shapeStrip(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        HStack(spacing: 4) {
            ForEach(t.shapes, id: \.self) { shapeButton(t, band, $0, titled: false) }
        }
    }

    /// Every shape with its name, five to a row (iPhone).
    private func shapeGrid(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
            ForEach(t.shapes, id: \.self) { shapeButton(t, band, $0, titled: true) }
        }
    }

    /// A cut's slope, a step at a time; dimmed for shapes without one.
    private func slopeStepper(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let param = t.fields[.slope]
        let labels = param?.labels ?? []
        let usable = enabled && shape(t, band)?.hasSlope == true && labels.count > 1
        let i = band.values[.slope].map { Int(($0 * Double(max(labels.count - 1, 1))).rounded()) }
        let text = i.flatMap { labels.indices.contains($0) ? labels[$0] : nil }
            .map { $0 == "Brickwall" ? $0 : "\($0) dB/oct" } ?? ""
        func step(_ by: Int, _ title: String, _ symbol: String) -> some View {
            Button(title, systemImage: symbol) {
                if let param, let i { pick(band.id, .slope, param.scale.value(ofChoice: i + by)) }
            }
            .labelStyle(.iconOnly)
            .font(.footnote.weight(.bold))
            .foregroundStyle(DeckStyle.text)
            .frame(width: 38, height: 38)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .disabled(!usable || i.map { !labels.indices.contains($0 + by) } ?? true)
        }
        return HStack(spacing: 2) {
            step(-1, "Gentler slope", "minus")
            Text(text)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .frame(minWidth: 78)
            step(1, "Steeper slope", "plus")
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
        .opacity(usable ? 1 : 0.4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Slope")
        .accessibilityValue(text)
    }

    private func placementBar(_ t: FLEQTemplate, _ band: FLEQBandInfo, fills: Bool) -> some View {
        let param = t.fields[.stereo]
        return FLEQChoiceBar(name: "Stereo placement", labels: param?.labels ?? [], selected: placement(t, band).index,
                             enabled: enabled, fills: fills) { i in
            if let param { pick(band.id, .stereo, param.scale.value(ofChoice: i)) }
        }
    }

    /// A band key as a large key: records one undo step, then presses the page's own key (K1).
    private func bandKey(_ band: FLEQBandInfo, _ field: FLEQField, on: Bool, title: String, onColor: Color,
                         label: String) -> some View {
        Button {
            history.record([PluginChange(key: .band(band.id, field), old: on ? 1 : 0, new: on ? 0 : 1)])
            press(.flStudioPlugin(.eq(band.id, field)))
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Color.black : DeckStyle.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(on ? onColor : DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "On" : "Off")
    }

    private func onKey(_ band: FLEQBandInfo) -> some View {
        bandKey(band, .enabled, on: band.enabled, title: band.enabled ? "On" : "Off", onColor: DeckStyle.ok,
                label: "Band \(band.id + 1)")
    }

    /// Dynamic EQ on or off (only if the template has it).
    @ViewBuilder private func dynKey(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        if t.fields[.dynamics] != nil {
            bandKey(band, .dynamics, on: band.dynamics, title: "Dyn", onColor: .cyan,
                    label: "Band \(band.id + 1) dynamics")
        }
    }

    /// Turns the band's gain upside down (a boost becomes the same cut).
    private func flipKey(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        Button { setGain(t, band) } label: {
            Label("Flip", systemImage: "arrow.up.arrow.down")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DeckStyle.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled || shape(t, band)?.hasGain == false)
        .accessibilityLabel("Flip the gain of band \(band.id + 1)")
    }

    /// Band solo as a latch ("Listen"); holding a point on the curve does the same while held.
    @ViewBuilder private func listenButton(_ band: FLEQBandInfo) -> some View {
        let slot = FLPluginSlot.eq(band.id, .solo)
        if let s = state(slot), s.hidden != true {
            Button { press(.flStudioPlugin(slot)) } label: {
                Label("Listen", systemImage: "headphones")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(band.solo ? Color.black : Color.cyan)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(band.solo ? Color.cyan : DeckStyle.well))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cyan, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel("Listen to band \(band.id + 1) alone")
            .accessibilityValue(band.solo ? "On" : "Off")
        }
    }

    private func globalValue(_ slot: FLPluginSlot) -> Double? { liveGlobal[slot] ?? state(slot)?.value }

    private func moveGlobal(_ slot: FLPluginSlot, _ phase: FaderPhase, _ value: Double, record: Bool = true) {
        if record, let g = Self.global(slot) { track(.global(g), phase, value, now: globalValue(slot)) }
        liveGlobal[slot] = value
        if phase == .end { endedGlobal.insert(slot) } else { endedGlobal.remove(slot) }
        onFader(.flStudioPlugin(slot), phase, value)
    }

    /// The whole plug-in on iPhone: bypass and auto gain keys, gain scale and output level fields.
    private func globals(_ t: FLEQTemplate) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                globalKey(.eqBypass, "Bypass", "power")
                globalKey(.eqAutoGain, "Auto Gain", "a.circle")
                Spacer(minLength: 0)
            }
            globalFields(t)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    /// Gain scale ("how much EQ") and output level as value fields (iPhone; iPad has them beside the curve).
    private func globalFields(_ t: FLEQTemplate) -> some View {
        HStack(spacing: 8) {
            ForEach([FLPluginSlot.eqScale, .eqOutput], id: \.self) { slot in
                let s = state(slot)
                let v = globalValue(slot)
                PluginValueField(name: s?.title ?? "", text: globalText(t, slot, v), value: v,
                                 enabled: enabled && s?.enabled == true, tint: .yellow,
                                 onChange: { moveGlobal(slot, $0, $1) })
                    .id("eq.global.\(slot)")
            }
        }
    }

    @ViewBuilder private func globalKey(_ slot: FLPluginSlot, _ name: String, _ symbol: String) -> some View {
        if let s = state(slot), s.hidden != true {
            switchButton(name, symbol, on: s.active == true, onColor: slot == .eqBypass ? DeckStyle.warn : DeckStyle.ok,
                         enabled: enabled && s.enabled == true) { press(.flStudioPlugin(slot)) }
        }
    }

    private func field(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ field: FLEQField, usable: Bool,
                       large: Bool) -> some View {
        let v = band.values[field]
        let labels: (down: String, up: String) = switch field {
        case .frequency: ("Down a semitone", "Up a semitone")
        case .gain, .dynamicRange: ("Down 0.5 dB", "Up 0.5 dB")
        default: ("Lower Q, wider", "Higher Q, narrower")
        }
        let titles: (down: String, up: String) = switch field {
        case .frequency: ("◀ ½", "½ ▶")
        case .gain, .dynamicRange: ("− 0.5", "+ 0.5")
        default: ("−", "+")
        }
        return PluginValueField(
            name: (field == .frequency ? "Freq" : field == .dynamicRange ? "Dynamic" : t.fields[field]?.name ?? "")
                .uppercased(),
            text: FLStudioEQ.text(t, field, v),
            detail: field == .frequency ? FLEQCompare.note(t, v)
                : field == .dynamicRange ? (band.dynamics ? "dynamics on" : "dynamics off") : "",
            value: v, enabled: usable, tint: field == .dynamicRange ? .cyan : band.color, large: large,
            onChange: { move(band.id, field, $0, $1) },
            nudge: { steps in v.flatMap { FLEQCompare.nudged(t, field, $0, steps: steps) } },
            nudgeLabels: labels, nudgeTitles: titles,
            snap: field == .frequency ? { v.flatMap { FLEQCompare.snappedToNote(t, $0) } } : nil)
            .id("eq.\(band.id).\(field.rawValue)")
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

    private func compareBar(_ t: FLEQTemplate, _ shown: [FLEQBandInfo]) -> some View {
        let bypass = state(.eqBypass)
        return PluginCompareBar(
            compact: narrow, enabled: enabled,
            canBypass: bypass != nil && bypass?.hidden != true,
            onB: ab.active == .b, otherDiffers: ab.otherDiffers(current: current(t, shown)),
            canUndo: history.canUndo, canRedo: history.canRedo,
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
            trailing: {
                // iPad: auto gain at the end of the bar; iPhone has it in the Global panel.
                if !narrow { autoGainSwitch }
            })
    }

    /// Auto Gain as a switch, as in the design.
    @ViewBuilder private var autoGainSwitch: some View {
        if let s = state(.eqAutoGain), s.hidden != true {
            let on = s.active == true
            Button { press(.flStudioPlugin(.eqAutoGain)) } label: {
                HStack(spacing: 8) {
                    Text("Auto Gain").font(.footnote).foregroundStyle(DeckStyle.text)
                    Capsule()
                        .fill(on ? DeckStyle.ok : DeckStyle.offFill)
                        .frame(width: 40, height: 24)
                        .overlay(alignment: on ? .trailing : .leading) {
                            Circle().fill(Color.white).frame(width: 20, height: 20).padding(2)
                        }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled || s.enabled != true)
            .accessibilityLabel("Auto Gain")
            .accessibilityValue(on ? "On" : "Off")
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
