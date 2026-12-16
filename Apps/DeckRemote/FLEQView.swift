import DeckCore
import SwiftUI

/// The EQ page of FL Studio's Plugin area (FLStudioEQ.swift, protocol.md 7.5): when the plug-in in front has a
/// template (Pro-Q 4), a large curve to drag, and the selected band's shape, slope, stereo placement, on/off and
/// three knobs. Display only: every part sends the page's own control IDs (security.md K1).
///
/// iPad: the curve fills the area, the band controls in one row under it. iPhone upright: a shorter curve, the
/// controls stacked under it and scrolled.
struct FLEQView: View {
    let view: RemoteViewState
    let connected: Bool
    let onFader: (DynamicSlot, FaderPhase, Double) -> Void
    let press: (DynamicSlot) -> Void
    let narrow: Bool
    /// Back to the plug-in's eight knobs.
    let showKnobs: () -> Void

    @State private var selected: Int?
    /// Values moved here, shown until the host's report catches up.
    @State private var live: [LiveKey: Double] = [:]
    @State private var ended: Set<LiveKey> = []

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
                    ScrollView {
                        VStack(spacing: 10) {
                            header(t)
                            curve(t, shown, current).frame(height: 300)
                            chips(shown, current)
                            if let current { controls(t, current) }
                        }
                    }
                    .scrollIndicators(.hidden)
                } else {
                    VStack(spacing: 12) {
                        header(t)
                        curve(t, shown, current).frame(maxHeight: .infinity)
                        HStack(alignment: .center, spacing: 16) {
                            chips(shown, current)
                            if let current { controls(t, current) }
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
                    }
                }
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
            Button("Knobs", systemImage: "dial.medium", action: showKnobs)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(DeckStyle.well))
                .buttonStyle(.plain)
        }
    }

    private func curve(_ t: FLEQTemplate, _ bands: [FLEQBandInfo], _ current: FLEQBandInfo?) -> some View {
        let scale = state(.eqScale)?.value.flatMap(t.gainScale.scale.real) ?? 1
        let output = state(.eqOutput)?.value.map(t.outputDB) ?? 0
        return FLEQCurveView(template: t, bands: bands, gainScale: scale, outputDB: output, selected: current?.id,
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
        .frame(maxWidth: narrow ? .infinity : 360)
    }

    @ViewBuilder private func controls(_ t: FLEQTemplate, _ band: FLEQBandInfo) -> some View {
        let shape = band.values[.shape].flatMap { t.fields[.shape]?.scale.real($0) }.flatMap { FLEQShape(rawValue: Int($0)) }
        if narrow {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Band \(band.id + 1) · \(shape?.title ?? "")").font(.headline)
                    Spacer()
                    onOff(band)
                }
                shapes(t, band, shape)
                HStack {
                    stereo(t, band)
                    if shape?.hasSlope == true { slope(t, band) }
                }
                knobs(t, band, shape, size: 64)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    shapes(t, band, shape)
                    if shape?.hasSlope == true { slope(t, band) }
                }
                HStack(spacing: 10) {
                    stereo(t, band)
                    onOff(band)
                }
            }
            Spacer(minLength: 0)
            knobs(t, band, shape, size: 60)
        }
    }

    private func shapes(_ t: FLEQTemplate, _ band: FLEQBandInfo, _ shape: FLEQShape?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(FLEQShape.allCases, id: \.self) { s in
                    let on = s == shape
                    Button {
                        if let scale = t.fields[.shape]?.scale { pick(band.id, .shape, scale.value(ofChoice: s.rawValue)) }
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
        }
        .scrollIndicators(.hidden)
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
