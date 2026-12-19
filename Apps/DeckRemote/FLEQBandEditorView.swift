import DeckCore
import SwiftUI

/// Right / main panel of the wide EQ page (variant A, FLStudioEQ.swift, protocol.md 7.5):
/// band title and Band ON / Listen / DYN ON toggles, vertical faders for FREQ, GAIN, Q and RANGE
/// with step buttons, plus filter shape, slope, stereo placement and precision controls.
/// Display only: every move or tap sends the page's own control ID (security.md K1).
struct FLEQBandEditorView: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let enabled: Bool
    let soloVisible: Bool
    @Binding var fine: Bool
    let availableSize: CGSize
    /// True when the parent already scrolls the workspace vertically (Split View / short stacked layouts).
    var unboundedHeight = false
    let onMove: (FLEQField, FaderPhase, Double) -> Void
    let onPick: (FLEQField, Double) -> Void
    let onToggleEnabled: () -> Void
    let onToggleListen: () -> Void
    let onToggleDynamics: () -> Void

    private var innerWidth: CGFloat { max(availableSize.width - 16, 0) }
    /// Side-by-side faders + parameters in landscape; stacked in portrait and Split View.
    private var sideBySide: Bool { innerWidth >= 800 }

    var body: some View {
        let shape = band.values[.shape].flatMap(template.shape(value:))
        let hasDynamicRange = template.fields[.dynamicRange] != nil

        VStack(alignment: .leading, spacing: 8) {
            editorHeader(shape: shape)

            if sideBySide {
                let paramsWidth: CGFloat = innerWidth >= 940 ? 364 : 292
                let fadersWidth = max(innerWidth - paramsWidth - 10, 0)
                let compactButtons = fadersWidth < (hasDynamicRange ? 596 : 460)

                HStack(alignment: .top, spacing: 10) {
                    fadersStrip(shape: shape, hasDynamicRange: hasDynamicRange,
                                compactButtons: compactButtons, inVerticalScroll: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        FLEQBandParametersView(template: template, band: band, enabled: enabled,
                                               fine: $fine, panelWidth: paramsWidth, onPick: onPick)
                    }
                    .scrollIndicators(.visible)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: paramsWidth)
                }
                .frame(maxHeight: .infinity)
            } else {
                let wrapFaders = innerWidth < (hasDynamicRange ? 490 : 370)
                let compactButtons = wrapFaders
                    ? innerWidth < 370
                    : innerWidth < (hasDynamicRange ? 596 : 460)
                let inScroll = unboundedHeight || wrapFaders
                // In the outer scroll (11" portrait, half-width window) height is free: give the
                // faders real travel instead of the 204 pt that left ~25 pt of throw.
                let singleRowHeight: CGFloat = unboundedHeight
                    ? (compactButtons ? 340 : 300)
                    : inScroll
                    ? (compactButtons ? 256 : 204)
                    : min(max(availableSize.height * 0.42, compactButtons ? 248 : 204), 276)

                if unboundedHeight {
                    fadersSection(shape: shape, hasDynamicRange: hasDynamicRange,
                                  compactButtons: compactButtons, wrapped: wrapFaders,
                                  rowHeight: singleRowHeight, inVerticalScroll: true)
                    FLEQBandParametersView(template: template, band: band, enabled: enabled,
                                           fine: $fine, panelWidth: innerWidth, onPick: onPick)
                } else if wrapFaders {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            fadersSection(shape: shape, hasDynamicRange: hasDynamicRange,
                                          compactButtons: compactButtons, wrapped: true,
                                          rowHeight: singleRowHeight, inVerticalScroll: true)
                            FLEQBandParametersView(template: template, band: band, enabled: enabled,
                                                   fine: $fine, panelWidth: innerWidth, onPick: onPick)
                        }
                    }
                    .scrollIndicators(.visible)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: .infinity)
                } else {
                    fadersStrip(shape: shape, hasDynamicRange: hasDynamicRange,
                                compactButtons: compactButtons, inVerticalScroll: false)
                        .frame(height: singleRowHeight)

                    ScrollView {
                        FLEQBandParametersView(template: template, band: band, enabled: enabled,
                                               fine: $fine, panelWidth: innerWidth, onPick: onPick)
                    }
                    .scrollIndicators(.visible)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: unboundedHeight ? nil : .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }

    // MARK: Band title & toggles

    @ViewBuilder private func editorHeader(shape: FLEQShape?) -> some View {
        let wraps = innerWidth < 580
        if wraps {
            VStack(alignment: .leading, spacing: 6) {
                titleBlock(shape: shape)
                ScrollView(.horizontal) {
                    togglesRow
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        } else {
            HStack(spacing: 10) {
                titleBlock(shape: shape)
                Spacer(minLength: 8)
                togglesRow
            }
        }
    }

    private func titleBlock(shape: FLEQShape?) -> some View {
        let stereoText = FLStudioEQ.text(template, .stereo, band.values[.stereo])
        let hasDynamics = template.fields[.dynamics] != nil
        let dynRangeText = FLStudioEQ.text(template, .dynamicRange, band.values[.dynamicRange])
        let dynStatus = band.dynamics
            ? (dynRangeText.isEmpty ? "Dynamic EQ Active" : "Dynamic EQ Active (\(dynRangeText))")
            : "Dynamic EQ Off"

        return HStack(spacing: 10) {
            Text("\(band.id + 1)")
                .font(.headline.weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(Color.black)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10).fill(band.color.opacity(band.enabled ? 1 : 0.4)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Band \(band.id + 1)")
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(DeckStyle.text)
                    if let shape {
                        Text("· \(shape.title)")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(DeckStyle.text)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                HStack(spacing: 5) {
                    if !stereoText.isEmpty {
                        Text(stereoText)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DeckStyle.secondaryText)
                    }
                    if hasDynamics {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(DeckStyle.secondaryText)
                        Text(dynStatus)
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(band.dynamics ? Color.cyan : DeckStyle.secondaryText)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var togglesRow: some View {
        HStack(spacing: 6) {
            Button(action: onToggleEnabled) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(band.enabled ? DeckStyle.ok : DeckStyle.secondaryText)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(band.enabled ? "Band ON" : "Band OFF")
                }
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(band.enabled ? DeckStyle.ok : DeckStyle.secondaryText)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 11)
                        .fill(band.enabled ? DeckStyle.ok.opacity(0.18) : DeckStyle.well)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(band.enabled ? DeckStyle.ok : Color.clear, lineWidth: 1.5)
                )
                .contentShape(RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
            .accessibilityLabel("Band \(band.id + 1)")
            .accessibilityValue(band.enabled ? "On" : "Off")

            if soloVisible {
                Button(action: onToggleListen) {
                    Label("Listen", systemImage: "headphones")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(band.solo ? Color.black : Color.cyan)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 11)
                                .fill(band.solo ? Color.cyan : Color.cyan.opacity(0.14))
                        )
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.cyan, lineWidth: 1.5))
                        .contentShape(RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.45)
                .accessibilityLabel("Listen to band \(band.id + 1) alone")
                .accessibilityValue(band.solo ? "On" : "Off")
            }

            if template.fields[.dynamics] != nil {
                Button(action: onToggleDynamics) {
                    Text(band.dynamics ? "DYN ON" : "DYN OFF")
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(band.dynamics ? Color.black : DeckStyle.secondaryText)
                        .padding(.horizontal, 14)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 11)
                                .fill(band.dynamics ? Color.cyan : DeckStyle.well)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.45)
                .accessibilityLabel("Band \(band.id + 1) dynamics")
                .accessibilityValue(band.dynamics ? "On" : "Off")
            }
        }
    }

    // MARK: Vertical faders

    @ViewBuilder
    private func fadersSection(shape: FLEQShape?, hasDynamicRange: Bool, compactButtons: Bool,
                               wrapped: Bool, rowHeight: CGFloat, inVerticalScroll: Bool) -> some View {
        if wrapped {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    freqFader(compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
                    gainFader(shape: shape, compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
                }
                .frame(height: rowHeight)
                HStack(spacing: 6) {
                    qFader(compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
                    if hasDynamicRange {
                        rangeFader(shape: shape, compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
                    }
                }
                .frame(height: rowHeight)
            }
        } else {
            fadersStrip(shape: shape, hasDynamicRange: hasDynamicRange,
                        compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
                .frame(height: rowHeight)
        }
    }

    private func fadersStrip(shape: FLEQShape?, hasDynamicRange: Bool, compactButtons: Bool,
                             inVerticalScroll: Bool) -> some View {
        HStack(spacing: 6) {
            freqFader(compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
            gainFader(shape: shape, compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
            qFader(compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
            if hasDynamicRange {
                rangeFader(shape: shape, compactButtons: compactButtons, inVerticalScroll: inVerticalScroll)
            }
        }
    }

    private func freqFader(compactButtons: Bool, inVerticalScroll: Bool) -> some View {
        let v = band.values[.frequency]
        return FLEQVerticalFader(
            title: "FREQ",
            valueText: FLStudioEQ.text(template, .frequency, v),
            detail: FLEQCompare.note(template, v),
            value: v,
            enabled: enabled,
            tint: band.color,
            fine: fine,
            compactButtons: compactButtons,
            inVerticalScroll: inVerticalScroll,
            steps: [
                .init(id: "down", title: "◀½ oct", systemImage: nil,
                      accessibilityLabel: "Down half an octave",
                      target: { v.flatMap { FLEQCompare.nudged(template, .frequency, $0, steps: -6) } }),
                .init(id: "snap", title: "", expandedTitle: "Snap", systemImage: "music.note",
                      accessibilityLabel: "Snap to note", accentTint: band.color,
                      target: { v.flatMap { FLEQCompare.snappedToNote(template, $0) } }),
                .init(id: "up", title: "½ oct▶", systemImage: nil,
                      accessibilityLabel: "Up half an octave",
                      target: { v.flatMap { FLEQCompare.nudged(template, .frequency, $0, steps: 6) } }),
            ],
            onChange: { onMove(.frequency, $0, $1) }
        )
        .id("eq.\(band.id).freq")
    }

    private func gainFader(shape: FLEQShape?, compactButtons: Bool, inVerticalScroll: Bool) -> some View {
        let v = band.values[.gain]
        let hasGain = shape?.hasGain != false
        let zero = template.fields[.gain]?.scale.value(ofReal: 0)
        return FLEQVerticalFader(
            title: "GAIN",
            valueText: hasGain ? FLStudioEQ.text(template, .gain, v) : "—",
            detail: hasGain ? "±30 dB" : "No gain",
            value: hasGain ? v : nil,
            enabled: enabled && hasGain,
            tint: band.color,
            fine: fine,
            bipolarCenter: zero,
            referenceValue: zero,
            compactButtons: compactButtons,
            inVerticalScroll: inVerticalScroll,
            steps: [
                .init(id: "down", title: "−0.5", systemImage: nil,
                      accessibilityLabel: "Down 0.5 dB",
                      target: { v.flatMap { FLEQCompare.nudged(template, .gain, $0, steps: -1) } }),
                .init(id: "zero", title: "0", expandedTitle: "0 dB", systemImage: nil,
                      accessibilityLabel: "Reset gain to 0 dB",
                      target: { zero }),
                .init(id: "up", title: "+0.5", systemImage: nil,
                      accessibilityLabel: "Up 0.5 dB",
                      target: { v.flatMap { FLEQCompare.nudged(template, .gain, $0, steps: 1) } }),
            ],
            onChange: { onMove(.gain, $0, $1) }
        )
        .id("eq.\(band.id).gain")
    }

    private func qFader(compactButtons: Bool, inVerticalScroll: Bool) -> some View {
        let v = band.values[.q]
        let butterworth = template.fields[.q]?.scale.value(ofReal: 1)
        let qDetail: String = {
            guard let q = v.flatMap({ template.fields[.q]?.scale.real($0) }) else { return "" }
            let octaves = 2 * asinh(1 / (2 * max(q * template.qToCurve, 0.025))) / log(2)
            return String(format: "%.2f oct", octaves)
        }()
        return FLEQVerticalFader(
            title: "Q (WIDTH)",
            valueText: FLStudioEQ.text(template, .q, v),
            detail: qDetail,
            value: v,
            enabled: enabled,
            tint: band.color,
            fine: fine,
            referenceValue: butterworth,
            compactButtons: compactButtons,
            inVerticalScroll: inVerticalScroll,
            steps: [
                .init(id: "wide", title: "Wide", systemImage: nil,
                      accessibilityLabel: "Lower Q, wider",
                      target: { v.flatMap { FLEQCompare.nudged(template, .q, $0, steps: -1) } }),
                .init(id: "narrow", title: "Narrow", systemImage: nil,
                      accessibilityLabel: "Higher Q, narrower",
                      target: { v.flatMap { FLEQCompare.nudged(template, .q, $0, steps: 1) } }),
            ],
            onChange: { onMove(.q, $0, $1) }
        )
        .id("eq.\(band.id).q")
    }

    private func rangeFader(shape: FLEQShape?, compactButtons: Bool, inVerticalScroll: Bool) -> some View {
        let v = band.values[.dynamicRange]
        // Dynamic range only works while DYN is on and the filter shape has gain (FLStudioEQ.swift).
        let active = band.dynamics && shape?.hasGain != false
        let usable = enabled && active
        let zero = template.fields[.dynamicRange]?.scale.value(ofReal: 0)
        return FLEQVerticalFader(
            title: "RANGE",
            badgeTitle: band.dynamics ? "DYN ON" : "DYN OFF",
            badgeActive: active,
            valueText: shape?.hasGain != false ? FLStudioEQ.text(template, .dynamicRange, v) : "—",
            detail: shape?.hasGain == false ? "No gain" : "Range",
            value: shape?.hasGain != false ? v : nil,
            enabled: usable,
            tint: .cyan,
            cardOutline: active ? Color.cyan.opacity(0.7) : nil,
            thumbOutline: .cyan,
            fine: fine,
            bipolarCenter: zero,
            referenceValue: zero,
            compactButtons: compactButtons,
            inVerticalScroll: inVerticalScroll,
            steps: [
                .init(id: "down", title: "−0.5", systemImage: nil,
                      accessibilityLabel: "Dynamic range down 0.5 dB",
                      target: { v.flatMap { FLEQCompare.nudged(template, .dynamicRange, $0, steps: -1) } }),
                .init(id: "zero", title: "0", expandedTitle: "0 dB", systemImage: nil,
                      accessibilityLabel: "Reset dynamic range to 0 dB",
                      target: { zero }),
                .init(id: "up", title: "+0.5", systemImage: nil,
                      accessibilityLabel: "Dynamic range up 0.5 dB",
                      target: { v.flatMap { FLEQCompare.nudged(template, .dynamicRange, $0, steps: 1) } }),
            ],
            onChange: { onMove(.dynamicRange, $0, $1) }
        )
        .id("eq.\(band.id).dynRange")
    }
}
