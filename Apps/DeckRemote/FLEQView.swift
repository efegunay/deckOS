import DeckCore
import SwiftUI

/// The EQ page of FL Studio's Plugin area (FLStudioEQ.swift, protocol.md 7.5): when the plug-in in front has a
/// template (Pro-Q 4 so far, FLEQProQ4.swift), a large curve to drag, and the selected band's shape, slope,
/// stereo placement, on/off and value fields. Display only: every part sends the page's own control IDs (K1).
///
/// Focus layout ("A · Odak"): the curve zooms to two octaves around the selected band, with the whole range above
/// it; holding a point still solos its band until the finger lifts. iPad: the band's fields in one strip under the
/// curve; iPhone: stacked under it. Both: the compare bar (hold for the original, A/B, undo) at the bottom, kept on
/// this device (`PluginCompareBar`, `FLEQCompare`).
struct FLEQView: View {
    let view: RemoteViewState
    let connected: Bool
    let onFader: (DynamicSlot, FaderPhase, Double) -> Void
    let press: (DynamicSlot) -> Void
    let hold: (DynamicSlot, Bool) -> Void
    let narrow: Bool
    /// Back to the plug-in's eight knobs.
    let showKnobs: () -> Void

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
    /// Focus: the curve shows two octaves each side of this frequency; remembered on this device.
    @AppStorage("flEQFocus") private var focuses = true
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
                    // iPhone upright: the curve on top, the band's fields under it, compare at the thumb.
                    VStack(spacing: 8) {
                        header(t)
                        overview(t, shown)
                        curve(t, shown, current).frame(maxHeight: .infinity).layoutPriority(1)
                        chips(t, shown, current)
                        ScrollView {
                            VStack(spacing: 8) {
                                if let current { bandStrip(t, current) }
                                globals(t)
                            }
                        }
                        .scrollIndicators(.hidden)
                        .frame(maxHeight: 280)
                        compareBar(t, shown)
                    }
                } else {
                    // iPad: focus layout. The curve across the whole width, the band's fields in a strip under
                    // it, compare at the bottom (design: "A · Odak").
                    VStack(spacing: 8) {
                        header(t)
                        overview(t, shown)
                        curve(t, shown, current).frame(maxWidth: .infinity, maxHeight: .infinity)
                        chips(t, shown, current)
                        if let current { bandStrip(t, current) } else { globalFields(t).frame(maxWidth: 440) }
                        compareBar(t, shown)
                    }
                }
            }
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

    private func header(_ t: FLEQTemplate) -> some View {
        HStack(spacing: 10) {
            Text(t.title)
                .font(.headline)
                .lineLimit(1)
            if state(.eqHeader)?.active == true {
                Text("Bypassed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DeckStyle.warn)
            }
            Spacer(minLength: 4)
            if !narrow {
                globalKey(.eqAutoGain, "Auto Gain", "a.circle")
                globalKey(.eqBypass, "Bypass", "power")
            }
            // Solo of the plug-in's mixer track: the spectrum is FL Studio's whole output, so soloed it shows
            // this track (FLStudioEQ.swift). Yellow like the mixer's solo key.
            if let solo = state(.eqSolo), solo.hidden != true {
                let on = solo.active == true
                Button { press(.flStudioPlugin(.eqSolo)) } label: {
                    Text("S")
                        .font(.headline)
                        .foregroundStyle(on ? Color.black : DeckStyle.text)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(on ? Color.yellow : DeckStyle.well))
                }
                .buttonStyle(.plain)
                .disabled(!connected || solo.enabled != true)
                .accessibilityLabel("Solo \(solo.subtitle ?? "")")
                .accessibilityValue(on ? "On" : "Off")
            }
            roundToggle("Focus", "scope", on: focuses) { focuses.toggle() }
            roundToggle("Spectrum", "waveform.path.ecg", on: showsSpectrum) { showsSpectrum.toggle() }
            Button("Knobs", systemImage: "dial.medium", action: showKnobs)
                .labelStyle(.iconOnly)
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(DeckStyle.well))
                .buttonStyle(.plain)
        }
    }

    private func roundToggle(_ name: String, _ symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(name, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(on ? Color.white : DeckStyle.text)
            .frame(width: 44, height: 44)
            .background(Circle().fill(on ? DeckStyle.accent : DeckStyle.well))
            .buttonStyle(.plain)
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
            HStack(spacing: 6) {
                FLEQOverview(template: t, bands: bands, gainScale: scale(t), window: window, select: { selected = $0 })
                Button("Show all", systemImage: "arrow.up.left.and.arrow.down.right") { focuses = false }
                    .labelStyle(.iconOnly)
                    .font(.footnote.weight(.semibold))
                    .frame(width: 44, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.well))
                    .buttonStyle(.plain)
            }
            .frame(height: narrow ? 30 : 36)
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
                        .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.surface))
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

    /// The selected band: its shape, slope, placement, on/off and listen, then frequency, gain and Q. iPad: one
    /// row under the curve; iPhone: stacked.
    @ViewBuilder private func bandStrip(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let shape = band.values[.shape].flatMap(t.shape(value:))
        let card = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("\(band.id + 1)")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Color.black)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 11).fill(band.color))
                shapeMenu(t, band, shape)
                Spacer(minLength: 0)
                if narrow {
                    bandSolo(band)
                    onOff(band)
                }
            }
            HStack(spacing: 6) {
                stereo(t, band)
                if shape?.hasSlope == true { slope(t, band) }
                if !narrow {
                    bandSolo(band)
                    onOff(band)
                }
            }
        }
        if narrow {
            VStack(spacing: 8) {
                card
                knobs(t, band, shape)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        } else {
            HStack(alignment: .top, spacing: 8) {
                card.frame(width: 250, alignment: .leading)
                field(t, band, .frequency, usable: enabled, large: true).frame(maxWidth: .infinity)
                field(t, band, .gain, usable: enabled && shape?.hasGain != false, large: true)
                    .frame(maxWidth: .infinity)
                field(t, band, .q, usable: enabled, large: false).frame(maxWidth: .infinity)
                globalFields(t).frame(width: 220)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        }
    }

    private func shapeMenu(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ shape: FLEQShape?) -> some View {
        Menu {
            ForEach(t.shapes, id: \.self) { s in
                Button {
                    if let value = t.value(of: s) { pick(band.id, .shape, value) }
                } label: {
                    if s == shape { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let shape {
                    FLEQShapeIcon(shape: shape).frame(width: 24, height: 14)
                }
                Text(shape?.title ?? "Shape").font(.subheadline.weight(.semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .foregroundStyle(DeckStyle.text)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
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
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.well))
        }
        .disabled(!enabled)
        .accessibilityLabel("Stereo placement")
    }

    /// Band solo: only this band's range is heard, as Pro-Q's Alt-click. Yellow like a mixer solo.
    @ViewBuilder private func bandSolo(_ band: FLEQBandInfo) -> some View {
        let slot = FLPluginSlot.eq(band.id, .solo)
        if let s = state(slot), s.hidden != true {
            Button { press(.flStudioPlugin(slot)) } label: {
                Image(systemName: "headphones")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(band.solo ? Color.black : DeckStyle.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(band.solo ? Color.yellow : DeckStyle.well))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel("Solo band \(band.id + 1)")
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

    /// Gain scale ("how much EQ") and output level as value fields.
    private func globalFields(_ t: FLEQTemplate) -> some View {
        HStack(spacing: 8) {
            ForEach([FLPluginSlot.eqScale, .eqOutput], id: \.self) { slot in
                let s = state(slot)
                let v = globalValue(slot)
                let text = slot == .eqScale
                    ? v.flatMap(t.gainScale.scale.real).map { String(format: "%.0f %%", $0 * 100) } ?? ""
                    : v.map { t.outputDB($0) }.map { $0.isFinite ? String(format: "%+.1f dB", $0) : "-inf dB" } ?? ""
                PluginValueField(name: s?.title ?? "", text: text, value: v, enabled: enabled && s?.enabled == true,
                                 tint: .yellow, onChange: { moveGlobal(slot, $0, $1) })
                    .id("eq.global.\(slot)")
            }
        }
    }

    @ViewBuilder private func globalKey(_ slot: FLPluginSlot, _ name: String, _ symbol: String) -> some View {
        if let s = state(slot), s.hidden != true {
            let on = s.active == true
            let onColor = slot == .eqBypass ? DeckStyle.warn : DeckStyle.ok
            Button { press(.flStudioPlugin(slot)) } label: {
                Label(name, systemImage: symbol)
                    .labelStyle(.iconOnly)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(on ? Color.black : DeckStyle.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(on ? onColor : DeckStyle.well))
            }
            .buttonStyle(.plain)
            .disabled(!enabled || s.enabled != true)
            .accessibilityLabel(name)
            .accessibilityValue(on ? "On" : "Off")
        }
    }

    private func onOff(_ band: FLEQBandInfo) -> some View {
        Button {
            history.record([PluginChange(key: .band(band.id, .enabled), old: band.enabled ? 1 : 0,
                                         new: band.enabled ? 0 : 1)])
            press(.flStudioPlugin(.eq(band.id, .enabled)))
        } label: {
            Text(band.enabled ? "On" : "Off")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(band.enabled ? Color.white : DeckStyle.secondaryText)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(band.enabled ? DeckStyle.ok : DeckStyle.well))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("Band \(band.id + 1)")
        .accessibilityValue(band.enabled ? "On" : "Off")
    }

    /// Frequency, gain and Q as large fields: drag sideways, step buttons, the frequency's note.
    private func knobs(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ shape: FLEQShape?) -> some View {
        VStack(spacing: 8) {
            field(t, band, .frequency, usable: enabled, large: true)
            HStack(spacing: 8) {
                field(t, band, .gain, usable: enabled && shape?.hasGain != false, large: false)
                field(t, band, .q, usable: enabled, large: false)
            }
        }
    }

    private func field(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ field: FLEQField, usable: Bool,
                       large: Bool) -> some View {
        let v = band.values[field]
        let labels: (down: String, up: String) = switch field {
        case .frequency: ("Down a semitone", "Up a semitone")
        case .gain: ("Down 0.5 dB", "Up 0.5 dB")
        default: ("Lower Q, wider", "Higher Q, narrower")
        }
        return PluginValueField(
            name: t.fields[field]?.name ?? "", text: FLStudioEQ.text(t, field, v),
            detail: field == .frequency ? FLEQCompare.note(t, v) : "",
            value: v, enabled: usable, tint: band.color, large: large,
            onChange: { move(band.id, field, $0, $1) },
            nudge: { steps in v.flatMap { FLEQCompare.nudged(t, field, $0, steps: steps) } },
            nudgeLabels: labels,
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
            ($0.id, FLEQBand(used: true, enabled: $0.enabled, values: $0.values))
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
            case .band(let b, .enabled):
                guard (old >= 0.5) != (v >= 0.5) else { continue }
                press(.flStudioPlugin(.eq(b, .enabled)))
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
            })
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
