import DeckCore
import SwiftUI

/// The EQ page of FL Studio's Plugin area (FLStudioEQ.swift, protocol.md 7.5): when the plug-in in front has a
/// template (Pro-Q 4 so far, FLEQProQ4.swift), a large curve to drag, and the selected band's shape, slope,
/// stereo placement, on/off and value controls. Display only: every part sends the page's own control IDs (K1).
///
/// Wide (iPad, variant A): full-width curve with Full/Focus and Fine 1/4x toggles plus selected band readout,
/// Active bands list on the left, vertical-fader band editor on the right, and compare bar at the bottom.
/// Narrow (iPhone): focus layout ("A · Odak") kept as-is for a separate pass. Both keep compare and undo on
/// this device (`PluginCompareBar`, `FLEQCompare`).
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
    /// Wide iPad: Full (10 Hz - 30 kHz) by default, toggleable to 4-octave Focus around the selected band.
    /// Narrow iPhone keeps its fixed Focus layout (`usesFocus`).
    @State private var focuses = false
    /// Fine 1/4x drag precision shared by the wide curve and vertical faders.
    @State private var fine = false
    @State private var focusCenter: Double?
    /// A band soloed by holding its point (only if it was not soloed already).
    @State private var listening: Int?

    private var usesFocus: Bool { narrow || focuses }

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
                        ScrollView {
                            VStack(spacing: 8) {
                                if let current { bandCard(t, current) }
                                globals(t)
                            }
                        }
                        .scrollIndicators(.hidden)
                        .frame(maxHeight: 300)
                        compareBar(t, shown)
                    }
                } else {
                    // Wide iPad (variant A): header, full-width curve with Full/Focus & Fine 1/4x,
                    // Active bands panel + vertical-fader band editor, and compare bar at the bottom.
                    wideLayout(t, shown, current)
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
            .onChange(of: focuses) { if focuses { recenter(current, t, force: true) } }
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

    /// Toggles a band's enabled or dynamics key, recording one undo step (security.md K1).
    private func toggleBand(_ band: Int, _ field: FLEQField, currentlyOn: Bool) {
        history.record([PluginChange(key: .band(band, field), old: currentlyOn ? 1 : 0, new: currentlyOn ? 0 : 1)])
        press(.flStudioPlugin(.eq(band, field)))
    }

    // MARK: Wide iPad layout (variant A)

    private func wideLayout(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let spacing: CGFloat = h < 720 ? 6 : 8
            let sideBySide = w >= 880
            // 0.30 leaves room for the whole parameter column (down to Fader precision) on a 13" iPad.
            let curveRatio: CGFloat = sideBySide ? (h < 720 ? 0.29 : 0.30) : 0.26
            let curveMin: CGFloat = sideBySide ? (h < 720 ? 200 : 220) : 204
            let curveHeight = min(max(h * curveRatio, curveMin), 310)
            let listWidth: CGFloat = w >= 1240 ? 296 : 288

            VStack(spacing: spacing) {
                wideHeader(t, width: w)
                wideCurveCard(t, shown, current, width: w)
                    .frame(height: curveHeight)
                GeometryReader { ws in
                    if sideBySide {
                        HStack(spacing: spacing) {
                            bandList(t, shown, current, wideRows: false)
                                .frame(width: listWidth)
                            bandEditorSlot(t, current,
                                           size: CGSize(width: max(ws.size.width - listWidth - spacing, 0),
                                                        height: ws.size.height),
                                           unboundedHeight: false)
                        }
                    } else if ws.size.height < 640 {
                        // Compact stacked window (11" portrait, Split View / Stage Manager): scroll Active
                        // bands and the full Band editor together so faders and parameter grids never get
                        // crushed (below ~640 pt the fixed split left the faders ~25 pt of travel).
                        ScrollView {
                            VStack(spacing: spacing) {
                                bandList(t, shown, current, wideRows: true)
                                    .frame(height: 150)
                                bandEditorSlot(t, current,
                                               size: CGSize(width: ws.size.width, height: ws.size.height),
                                               unboundedHeight: true)
                            }
                        }
                        .scrollIndicators(.visible)
                        .scrollBounceBehavior(.basedOnSize)
                    } else {
                        let listHeight = min(max(ws.size.height * 0.26, 136), 160)
                        VStack(spacing: spacing) {
                            bandList(t, shown, current, wideRows: true)
                                .frame(height: listHeight)
                            bandEditorSlot(t, current,
                                           size: CGSize(width: ws.size.width,
                                                        height: max(ws.size.height - listHeight - spacing, 0)),
                                           unboundedHeight: false)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                compareBar(t, shown, width: w)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func wideHeader(_ t: FLEQTemplate, width: CGFloat) -> some View {
        let place = (0..<FLStudioPlugin.maxChips).lazy
            .compactMap { view.states[DynamicSlot.flStudioPlugin(.chip($0)).controlID] }
            .first { $0.active == true && $0.hidden != true }
        let solo = state(.eqSolo)
        let bypass = state(.eqBypass)

        return FLEQWideHeader(
            areaSwitch: areaSwitch,
            pluginTitle: t.title,
            placeSubtitle: place?.subtitle,
            soloVisible: solo != nil && solo?.hidden != true,
            soloActive: solo?.active == true,
            soloEnabled: connected && solo?.enabled == true,
            soloTrackName: solo?.subtitle ?? "",
            showsSpectrum: showsSpectrum,
            bypassVisible: bypass != nil && bypass?.hidden != true,
            bypassActive: bypass?.active == true,
            bypassEnabled: enabled && bypass?.enabled == true,
            headerBypassed: state(.eqHeader)?.active == true,
            availableWidth: width,
            onSolo: { press(.flStudioPlugin(.eqSolo)) },
            onToggleSpectrum: { showsSpectrum.toggle() },
            onBypass: { press(.flStudioPlugin(.eqBypass)) },
            onShowKnobs: showKnobs
        )
    }

    private func wideCurveCard(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], _ current: FLEQBandInfo?,
                               width: CGFloat) -> some View {
        let output = globalValue(.eqOutput).map(t.outputDB) ?? 0
        let spectrum = showsSpectrum ? state(.eqHeader)?.levels : nil
        let overlaysHeader = FLEQCurveHeader.overlaysCurve(width: width)

        return VStack(spacing: 0) {
            if !overlaysHeader {
                FLEQCurveHeader(template: t, band: current, focuses: $focuses, fine: $fine,
                                window: window, availableWidth: width)
                Divider().overlay(DeckStyle.separator.opacity(0.4))
            }
            if let window {
                FLEQOverview(template: t, bands: shown, gainScale: scale(t), window: window,
                             select: { selected = $0 })
                    .frame(height: 30)
                    .padding(.horizontal, 8)
                    .padding(.top, 6)
            }
            FLEQCurveView(template: t, bands: shown, gainScale: scale(t), outputDB: output,
                          spectrum: spectrum, selected: current?.id, enabled: enabled, window: window,
                          select: { selected = $0 }, move: move, listen: listen, listening: listening,
                          fine: fine, framed: false, topInset: overlaysHeader ? 58 : 0)
                .overlay(alignment: .top) {
                    if overlaysHeader {
                        FLEQCurveHeader(template: t, band: current, focuses: $focuses, fine: $fine,
                                        window: window, availableWidth: width)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let b = listening {
                        tag("Band \(b + 1) solo while held · slide to sweep", color: .cyan)
                            .padding(.top, overlaysHeader ? 54 : 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius))
    }

    private func bandList(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], _ current: FLEQBandInfo?,
                          wideRows: Bool) -> some View {
        FLEQBandListView(
            template: t,
            bands: shown,
            selectedID: current?.id,
            enabled: enabled,
            wideRows: wideRows,
            onSelect: { selected = $0 },
            onToggleDynamics: { toggleBand($0.id, .dynamics, currentlyOn: $0.dynamics) },
            onToggleEnabled: { toggleBand($0.id, .enabled, currentlyOn: $0.enabled) }
        )
    }

    @ViewBuilder
    private func bandEditorSlot(_ t: FLEQTemplate, _ current: FLEQBandInfo?, size: CGSize,
                                unboundedHeight: Bool) -> some View {
        if let current {
            let soloState = state(.eq(current.id, .solo))
            FLEQBandEditorView(
                template: t,
                band: current,
                enabled: enabled,
                soloVisible: soloState != nil && soloState?.hidden != true,
                fine: $fine,
                availableSize: size,
                unboundedHeight: unboundedHeight,
                onMove: { move(current.id, $0, $1, $2) },
                onPick: { pick(current.id, $0, $1) },
                onToggleEnabled: { toggleBand(current.id, .enabled, currentlyOn: current.enabled) },
                onToggleListen: { press(.flStudioPlugin(.eq(current.id, .solo))) },
                onToggleDynamics: { toggleBand(current.id, .dynamics, currentlyOn: current.dynamics) }
            )
        } else {
            ContentUnavailableView(
                "No Band Selected",
                systemImage: "slider.vertical.3",
                description: Text("Add a band in \(t.title) on your Mac to edit it here.")
            )
            .frame(maxWidth: .infinity, minHeight: unboundedHeight ? 220 : nil,
                   maxHeight: unboundedHeight ? nil : .infinity)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        }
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
        guard usesFocus, let c = focusCenter else { return nil }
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
                             select: { selected = $0 }, move: move, listen: listen, listening: listening)
            .overlay(alignment: .topLeading) {
                if let window, !narrow {
                    tag("Focus · \(Self.hzText(window.lowerBound)) – \(Self.hzText(window.upperBound)) · "
                        + "hold a point to listen", color: DeckStyle.secondaryText)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let b = listening {
                    tag("Band \(b + 1) solo while held · slide to sweep", color: .cyan)
                }
            }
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

    /// The selected band (design "A · Odak"): its number, shape, placement and on/off, large frequency, gain
    /// and Q fields, then the shape menu and Listen. iPhone: stacked.
    @ViewBuilder private func bandCard(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let shape = band.values[.shape].flatMap(t.shape(value:))
        let name = HStack(spacing: 10) {
            Text("\(band.id + 1)")
                .font(.title3.weight(.heavy))
                .foregroundStyle(Color.black)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(band.color.opacity(band.enabled ? 1 : 0.4)))
            VStack(alignment: .leading, spacing: 0) {
                Text(shape?.title ?? "").font(.headline).lineLimit(1)
                HStack(spacing: 4) {
                    stereo(t, band)
                    Text("·").foregroundStyle(DeckStyle.secondaryText)
                    onOff(band)
                    dynOnOff(t, band)
                }
            }
        }
        let side = Group {
            shapeMenu(t, band, shape)
            listenButton(band)
        }
        if narrow {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    name
                    Spacer(minLength: 0)
                    side
                }
                field(t, band, .frequency, usable: enabled, large: true)
                HStack(spacing: 8) {
                    field(t, band, .gain, usable: enabled && shape?.hasGain != false, large: false)
                    field(t, band, .q, usable: enabled, large: false)
                }
                if t.fields[.dynamicRange] != nil {
                    field(t, band, .dynamicRange, usable: enabled && shape?.hasGain != false, large: false)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        } else {
            HStack(alignment: .center, spacing: 10) {
                name.frame(width: 170, alignment: .leading)
                field(t, band, .frequency, usable: enabled, large: true)
                field(t, band, .gain, usable: enabled && shape?.hasGain != false, large: true)
                field(t, band, .q, usable: enabled, large: false)
                if t.fields[.dynamicRange] != nil {
                    field(t, band, .dynamicRange, usable: enabled && shape?.hasGain != false, large: false)
                }
                VStack(spacing: 6) { side }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        }
    }

    /// Band solo as a latch ("Listen"); holding a point on the curve does the same while held.
    @ViewBuilder private func listenButton(_ band: FLEQBandInfo) -> some View {
        let slot = FLPluginSlot.eq(band.id, .solo)
        if let s = state(slot), s.hidden != true {
            Button { press(.flStudioPlugin(slot)) } label: {
                Label("Listen", systemImage: "headphones")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(band.solo ? Color.black : Color.cyan)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(band.solo ? Color.cyan : DeckStyle.well))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cyan, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel("Listen to band \(band.id + 1) alone")
            .accessibilityValue(band.solo ? "On" : "Off")
        }
    }

    /// Shape (and slope for cuts) in one menu; the label is the shape's curve.
    private func shapeMenu(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ shape: FLEQShape?) -> some View {
        Menu {
            Section("Shape") {
                ForEach(t.shapes, id: \.self) { s in
                    Button {
                        if let value = t.value(of: s) { pick(band.id, .shape, value) }
                    } label: {
                        if s == shape { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                    }
                }
            }
            if shape?.hasSlope == true, let param = t.fields[.slope] {
                Section("Slope") {
                    ForEach(param.labels.indices, id: \.self) { i in
                        Button(param.labels[i] == "Brickwall" ? "Brickwall" : "\(param.labels[i]) dB/oct") {
                            pick(band.id, .slope, param.scale.value(ofChoice: i))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let shape {
                    FLEQShapeIcon(shape: shape).frame(width: 26, height: 16)
                }
                if shape?.hasSlope == true {
                    Text(FLStudioEQ.text(t, .slope, band.values[.slope])).font(.caption.weight(.semibold))
                }
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .foregroundStyle(DeckStyle.text)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .frame(minWidth: 96)
            .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.well))
        }
        .disabled(!enabled)
        .accessibilityLabel("Shape")
        .accessibilityValue(shape?.title ?? "")
    }

    private func slope(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        Menu {
            if let param = t.fields[.slope] {
                ForEach(param.labels.indices, id: \.self) { i in
                    Button(param.labels[i] == "Brickwall" ? "Brickwall" : "\(param.labels[i]) dB/oct") {
                        pick(band.id, .slope, param.scale.value(ofChoice: i))
                    }
                }
            }
        } label: {
            Text(FLStudioEQ.text(t, .slope, band.values[.slope]))
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.well))
        }
        .disabled(!enabled)
        .accessibilityLabel("Slope")
    }

    private func stereo(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let param = t.fields[.stereo]
        let current = band.values[.stereo].flatMap { param?.scale.real($0) }.map(Int.init)
        let labels = param?.labels ?? []
        return Menu {
            ForEach(labels.indices, id: \.self) { i in
                Button {
                    if let param { pick(band.id, .stereo, param.scale.value(ofChoice: i)) }
                } label: {
                    if i == current { Label(labels[i], systemImage: "checkmark") } else { Text(labels[i]) }
                }
            }
        } label: {
            Text(current.flatMap { labels.indices.contains($0) ? labels[$0] : nil } ?? "Stereo")
                .font(.caption)
                .foregroundStyle(DeckStyle.secondaryText)
                .lineLimit(1)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityLabel("Stereo placement")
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

    /// Gain scale ("how much EQ") and output level as value fields; one line each in the compare bar.
    private func globalFields(_ t: FLEQTemplate, compact: Bool = false) -> some View {
        HStack(spacing: 8) {
            ForEach([FLPluginSlot.eqScale, .eqOutput], id: \.self) { slot in
                let s = state(slot)
                let v = globalValue(slot)
                let text = slot == .eqScale
                    ? v.flatMap(t.gainScale.scale.real).map { String(format: "%.0f %%", $0 * 100) } ?? ""
                    : v.map { t.outputDB($0) }.map { $0.isFinite ? String(format: "%+.1f dB", $0) : "-inf dB" } ?? ""
                PluginValueField(name: s?.title ?? "", text: text, value: v, enabled: enabled && s?.enabled == true,
                                 tint: .yellow, compact: compact,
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

    /// On/off as a small word under the shape; a tap turns the band on or off.
    private func onOff(_ band: FLEQBandInfo) -> some View {
        word(band, .enabled, on: band.enabled, title: band.enabled ? "on" : "off", onColor: DeckStyle.ok,
             label: "Band \(band.id + 1)")
    }

    /// Dynamic EQ on/off as a small word beside on/off (only if the template has it).
    @ViewBuilder private func dynOnOff(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        if t.fields[.dynamics] != nil {
            Text("·").foregroundStyle(DeckStyle.secondaryText)
            word(band, .dynamics, on: band.dynamics, title: "dyn", onColor: .cyan,
                 label: "Band \(band.id + 1) dynamics")
        }
    }

    /// A band key as a word: records one undo step, then presses the page's own key (K1).
    private func word(_ band: FLEQBandInfo, _ field: FLEQField, on: Bool, title: String, onColor: Color,
                      label: String) -> some View {
        Button {
            history.record([PluginChange(key: .band(band.id, field), old: on ? 1 : 0, new: on ? 0 : 1)])
            press(.flStudioPlugin(.eq(band.id, field)))
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(on ? onColor : DeckStyle.secondaryText)
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "On" : "Off")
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

    private func compareBar(_ t: FLEQTemplate, _ shown: [FLEQBandInfo], width: CGFloat? = nil) -> some View {
        let bypass = state(.eqBypass)
        let stackTrailing = !narrow && (width ?? 1200) < 1100
        let narrowActions = !narrow && (width ?? 1200) < 570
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
            stackTrailing: stackTrailing,
            narrowActions: narrowActions,
            trailing: {
                // iPad: the whole plug-in's settings at the end of the bar; iPhone has them under the band.
                if !narrow {
                    if stackTrailing {
                        globalFields(t, compact: true)
                    } else {
                        globalFields(t, compact: true).frame(width: 380)
                    }
                    autoGainSwitch
                }
            })
    }

    /// Auto Gain as a switch, as in the design.
    @ViewBuilder private var autoGainSwitch: some View {
        if let s = state(.eqAutoGain), s.hidden != true {
            let on = s.active == true
            Button { press(.flStudioPlugin(.eqAutoGain)) } label: {
                HStack(spacing: 8) {
                    Text("Auto Gain")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DeckStyle.text)
                        .fixedSize(horizontal: true, vertical: false)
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
