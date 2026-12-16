import DeckCore
import SwiftUI

/// The EQ page of FL Studio's Plugin area (FLStudioEQ.swift, protocol.md 7.5): when the plug-in in front has a
/// template (Pro-Q 4 so far, FLEQProQ4.swift), a large curve to drag, and the selected band's shape, slope,
/// stereo placement, on/off and three knobs. Display only: every part sends the page's own control IDs (security.md K1).
///
/// iPad: the curve fills the height, the band controls in a column beside it. iPhone: the curve takes most of
/// the height, the controls scroll under it. Both: the compare bar (hold for the original, A/B, undo) at the
/// bottom, kept on this device (`PluginCompareBar`, `FLEQCompare`).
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
                    // iPhone upright: the curve takes most of the height, the band's controls scroll under it.
                    VStack(spacing: 10) {
                        header(t)
                        curve(t, shown, current).frame(maxHeight: .infinity).layoutPriority(1)
                        chips(shown, current)
                        ScrollView {
                            VStack(spacing: 10) {
                                if let current { controls(t, current) }
                                globals(t)
                            }
                        }
                        .scrollIndicators(.hidden)
                        .frame(maxHeight: 250)
                        compareBar(t, shown)
                    }
                } else {
                    // iPad: the curve uses the whole height; the band's controls stand beside it.
                    VStack(spacing: 10) {
                        HStack(alignment: .top, spacing: 14) {
                            curve(t, shown, current).frame(maxWidth: .infinity, maxHeight: .infinity)
                            VStack(alignment: .leading, spacing: 12) {
                                header(t)
                                chips(shown, current)
                                // Scrolls on a short iPad in landscape: the band, then the whole plug-in.
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 12) {
                                        if let current { controls(t, current) }
                                        globals(t)
                                    }
                                }
                                .scrollIndicators(.hidden)
                            }
                            .frame(width: 300)
                        }
                        .frame(maxHeight: .infinity)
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
                // A hold on the plug-in that went away: its release must not bypass the new one.
                holdingOriginal = false
            }
            .onDisappear { holdOriginal(false) }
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
            if state(.eqHeader)?.active == true {
                Text("Bypassed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DeckStyle.warn)
            }
            Spacer()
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
            Button("Spectrum", systemImage: "waveform.path.ecg") { showsSpectrum.toggle() }
                .labelStyle(.iconOnly)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(showsSpectrum ? Color.white : DeckStyle.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(showsSpectrum ? DeckStyle.accent : DeckStyle.well))
                .buttonStyle(.plain)
                .accessibilityValue(showsSpectrum ? "On" : "Off")
            Button("Knobs", systemImage: "dial.medium", action: showKnobs)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(DeckStyle.well))
                .buttonStyle(.plain)
        }
    }

    private func curve(_ t: FLEQTemplate, _ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        let scale = globalValue(.eqScale).flatMap(t.gainScale.scale.real) ?? 1
        let output = globalValue(.eqOutput).map(t.outputDB) ?? 0
        let spectrum = showsSpectrum ? state(.eqHeader)?.levels : nil
        return FLEQCurveView(template: t, bands: bands, gainScale: scale, outputDB: output, spectrum: spectrum,
                             selected: current?.id,
                             enabled: enabled, select: { selected = $0 }, move: move)
    }

    private func chips(_ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(bands) { band in
                    let isCurrent = band.id == current?.id
                    Button { selected = band.id } label: {
                        Text("\(band.id + 1)")
                            .font(.headline)
                            .foregroundStyle(Color.black)
                            .frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 10).fill(band.color.opacity(band.enabled ? 1 : 0.35)))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white, lineWidth: isCurrent ? 3 : 0))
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

    @ViewBuilder private func controls(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let shape = band.values[.shape].flatMap(t.shape(value:))
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Band \(band.id + 1) · \(shape?.title ?? "")").font(.headline)
                Spacer()
                bandSolo(band)
                onOff(band)
            }
            shapes(t, band, shape)
            stereo(t, band)
            if shape?.hasSlope == true { slope(t, band) }
            knobs(t, band, shape)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    /// iPhone: one row to scroll; iPad's side column: two rows of five.
    @ViewBuilder private func shapes(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ shape: FLEQShape?) -> some View {
        if narrow {
            ScrollView(.horizontal) {
                HStack(spacing: 4) { shapeButtons(t, band, shape) }
            }
            .scrollIndicators(.hidden)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 6), count: 5), spacing: 6) {
                shapeButtons(t, band, shape)
            }
        }
    }

    private func shapeButtons(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ shape: FLEQShape?) -> some View {
        ForEach(t.shapes, id: \.self) { s in
            let on = s == shape
            Button {
                if let value = t.value(of: s) { pick(band.id, .shape, value) }
            } label: {
                FLEQShapeIcon(shape: s)
                    .foregroundStyle(on ? Color.white : DeckStyle.text)
                    .frame(width: 26, height: 16)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10).fill(on ? DeckStyle.accent : DeckStyle.well))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel(s.title)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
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
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Capsule().fill(DeckStyle.well))
        }
        .disabled(!enabled)
        .accessibilityLabel("Slope")
    }

    private func stereo(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let param = t.fields[.stereo]
        let current = band.values[.stereo].flatMap { param?.scale.real($0) }.map(Int.init)
        let labels = param?.labels ?? []
        return HStack(spacing: 2) {
            ForEach(labels.indices, id: \.self) { i in
                let label = labels[i]
                let on = i == current
                Button {
                    if let param { pick(band.id, .stereo, param.scale.value(ofChoice: i)) }
                } label: {
                    Text(label)
                        .font(.footnote.weight(on ? .semibold : .regular))
                        .foregroundStyle(on ? DeckStyle.text : DeckStyle.secondaryText)
                        .padding(.horizontal, narrow ? 7 : 10)
                        .frame(minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? DeckStyle.surface : .clear))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 10).fill(DeckStyle.well))
        .accessibilityElement(children: .contain)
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

    /// The whole plug-in: bypass and auto gain keys, gain scale and output level knobs.
    private func globals(_ t: FLEQTemplate) -> some View {
        HStack(spacing: narrow ? 8 : 14) {
            VStack(spacing: 8) {
                globalKey(.eqBypass, "Bypass", "power")
                globalKey(.eqAutoGain, "Auto Gain", "a.circle")
            }
            ForEach([FLPluginSlot.eqScale, .eqOutput], id: \.self) { slot in
                let s = state(slot)
                let v = globalValue(slot)
                let text = slot == .eqScale
                    ? v.flatMap(t.gainScale.scale.real).map { String(format: "%.0f %%", $0 * 100) } ?? ""
                    : v.map { t.outputDB($0) }.map { $0.isFinite ? String(format: "%+.1f dB", $0) : "-inf dB" } ?? ""
                VStack(spacing: 2) {
                    FLKnobDial(value: v, text: text, name: s?.title ?? "", enabled: enabled && s?.enabled == true,
                               size: narrow ? 56 : 52, onChange: { moveGlobal(slot, $0, $1) })
                        .id("eq.global.\(slot)")
                    Text(text).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text(s?.title ?? "").font(.caption).foregroundStyle(DeckStyle.secondaryText)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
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
