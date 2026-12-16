import DeckCore
import SwiftUI

/// The EQ page of FL Studio's Plugin area (FLStudioEQ.swift, protocol.md 7.5): when the plug-in in front has a
/// template (Pro-Q 4 so far, FLEQProQ4.swift), a large curve to drag, and the selected band's shape, slope,
/// stereo placement, on/off and three knobs. Display only: every part sends the page's own control IDs (security.md K1).
///
/// iPad: the curve fills the height, the band controls in a column beside it. iPhone: the curve takes most of
/// the height, the controls scroll under it.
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
                    }
                } else {
                    // iPad: the curve uses the whole height; the band's controls stand beside it.
                    HStack(alignment: .top, spacing: 14) {
                        curve(t, shown, current).frame(maxWidth: .infinity, maxHeight: .infinity)
                        VStack(alignment: .leading, spacing: 12) {
                            header(t)
                            chips(shown, current)
                            // Scrolls on a short iPad in landscape: the band first, the whole plug-in under it.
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
        let key = LiveKey(band: band, field: field)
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
            knobs(t, band, shape, size: narrow ? 64 : 60)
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

    private func moveGlobal(_ slot: FLPluginSlot, _ phase: FaderPhase, _ value: Double) {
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
        Button { press(.flStudioPlugin(.eq(band.id, .enabled))) } label: {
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

    private func knobs(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ shape: FLEQShape?, size: CGFloat) -> some View {
        HStack(spacing: narrow ? 0 : 18) {
            ForEach([FLEQField.frequency, .gain, .q], id: \.self) { field in
                let usable = enabled && (field != .gain || shape?.hasGain != false)
                VStack(spacing: 2) {
                    FLKnobDial(value: band.values[field], text: FLStudioEQ.text(t, field, band.values[field]),
                               name: t.fields[field]?.name ?? "", enabled: usable, size: size,
                               onChange: { move(band.id, field, $0, $1) })
                        .id("eq.\(band.id).\(field.rawValue)")
                    Text(FLStudioEQ.text(t, field, band.values[field]))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(t.fields[field]?.name ?? "")
                        .font(.caption)
                        .foregroundStyle(DeckStyle.secondaryText)
                }
                .frame(maxWidth: narrow ? .infinity : nil)
            }
        }
    }
}
