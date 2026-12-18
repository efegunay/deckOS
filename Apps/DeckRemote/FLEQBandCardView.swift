import DeckCore
import SwiftUI

/// Selected-band console strip for Variant A ("Classic") and iPhone (`narrow`).
/// Uses the band's distinct color consistently across its badge, border accent and value readouts.
struct FLEQBandCardView: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let enabled: Bool
    let canSolo: Bool
    let narrow: Bool
    let onMove: (Int, FLEQField, FaderPhase, Double) -> Void
    let onPick: (Int, FLEQField, Double) -> Void
    let onToggleBand: (FLEQBandInfo, FLEQField) -> Void
    let onToggleSolo: (Int) -> Void

    private var shape: FLEQShape? {
        band.values[.shape].flatMap(template.shape(value:))
    }

    private var hasDynamicRange: Bool { template.fields[.dynamicRange] != nil }
    private var hasDynamicsToggle: Bool { template.fields[.dynamics] != nil }
    private var gainUsable: Bool { enabled && shape?.hasGain != false }

    var body: some View {
        Group {
            if narrow {
                narrowLayout
            } else {
                // Single-row studio deck on wide iPad; falls back cleanly to two rows or stacked in Split View.
                ViewThatFits(in: .horizontal) {
                    wideLayout
                    mediumLayout
                    narrowLayout
                }
            }
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.panelRadius)
                .fill(FLEQTheme.panel)
                .stroke(band.color.opacity(band.enabled ? 0.38 : 0.16), lineWidth: 1)
        }
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(band.enabled ? band.color : FLEQTheme.textMuted.opacity(0.35))
                .frame(width: 3.5)
                .padding(.vertical, 10)
                .padding(.leading, 2)
                .accessibilityHidden(true)
        }
    }

    // MARK: Layouts

    private var wideLayout: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    bandBadge
                    FLEQBandShapeMenu(template: template, band: band, shape: shape, enabled: enabled) { field, value in
                        onPick(band.id, field, value)
                    }
                    if shape?.hasSlope == true {
                        FLEQBandSlopeMenu(template: template, band: band, enabled: enabled) { field, value in
                            onPick(band.id, field, value)
                        }
                    }
                }
                HStack(spacing: 6) {
                    FLEQBandStereoMenu(template: template, band: band, enabled: enabled) { field, value in
                        onPick(band.id, field, value)
                    }
                    toggleCluster(compact: true)
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            HStack(spacing: 8) {
                fieldView(.frequency, usable: enabled, large: true)
                    .frame(minWidth: 196)
                fieldView(.gain, usable: gainUsable, large: true)
                    .frame(minWidth: 164)
                fieldView(.q, usable: enabled, large: false)
                    .frame(minWidth: 132)
                if hasDynamicRange {
                    fieldView(.dynamicRange, usable: gainUsable, large: false)
                        .frame(minWidth: 158)
                }
            }
        }
    }

    private var mediumLayout: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                bandBadge
                FLEQBandShapeMenu(template: template, band: band, shape: shape, enabled: enabled) { field, value in
                    onPick(band.id, field, value)
                }
                if shape?.hasSlope == true {
                    FLEQBandSlopeMenu(template: template, band: band, enabled: enabled) { field, value in
                        onPick(band.id, field, value)
                    }
                }
                FLEQBandStereoMenu(template: template, band: band, enabled: enabled) { field, value in
                    onPick(band.id, field, value)
                }
                Spacer(minLength: 4)
                toggleCluster(compact: false)
            }
            HStack(spacing: 8) {
                fieldView(.frequency, usable: enabled, large: false)
                fieldView(.gain, usable: gainUsable, large: false)
                fieldView(.q, usable: enabled, large: false)
                if hasDynamicRange {
                    fieldView(.dynamicRange, usable: gainUsable, large: false)
                }
            }
        }
    }

    private var narrowLayout: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                bandBadge
                FLEQBandShapeMenu(template: template, band: band, shape: shape, enabled: enabled) { field, value in
                    onPick(band.id, field, value)
                }
                if shape?.hasSlope == true {
                    FLEQBandSlopeMenu(template: template, band: band, enabled: enabled) { field, value in
                        onPick(band.id, field, value)
                    }
                }
                Spacer(minLength: 0)
                FLEQBandStereoMenu(template: template, band: band, enabled: enabled) { field, value in
                    onPick(band.id, field, value)
                }
            }
            HStack(spacing: 6) {
                toggleCluster(compact: false)
                Spacer(minLength: 0)
            }
            fieldView(.frequency, usable: enabled, large: true)
            HStack(spacing: 8) {
                fieldView(.gain, usable: gainUsable, large: false)
                fieldView(.q, usable: enabled, large: false)
            }
            if hasDynamicRange {
                fieldView(.dynamicRange, usable: gainUsable, large: false)
            }
        }
    }

    // MARK: Parts

    private var bandBadge: some View {
        Text("\(band.id + 1)")
            .font(.headline.weight(.heavy))
            .monospacedDigit()
            .foregroundStyle(band.enabled ? FLEQTheme.darkInk : band.color.opacity(0.85))
            .frame(width: 40, height: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                    .fill(band.enabled ? band.color : FLEQTheme.well)
                    .stroke(band.enabled ? Color.clear : band.color.opacity(0.55), lineWidth: 1.25)
            }
            .accessibilityLabel("Band \(band.id + 1)")
    }

    @ViewBuilder
    private func toggleCluster(compact: Bool) -> some View {
        FLEQToggleButton(
            title: "ON",
            symbol: "power",
            iconOnly: compact,
            isOn: band.enabled,
            tint: FLEQTheme.powerOn,
            showsLED: !compact,
            enabled: enabled,
            accessibilityTitle: "Band \(band.id + 1) power"
        ) {
            onToggleBand(band, .enabled)
        }
        if canSolo {
            FLEQToggleButton(
                title: "Solo",
                symbol: "headphones",
                iconOnly: compact,
                isOn: band.solo,
                tint: FLEQTheme.dynamic,
                showsLED: false,
                enabled: enabled,
                accessibilityTitle: "Listen to band \(band.id + 1) alone"
            ) {
                onToggleSolo(band.id)
            }
        }
        if hasDynamicsToggle {
            FLEQToggleButton(
                title: "DYN",
                symbol: compact ? "waveform.path" : nil,
                iconOnly: false,
                isOn: band.dynamics,
                tint: FLEQTheme.dynamic,
                showsLED: true,
                enabled: enabled,
                accessibilityTitle: "Band \(band.id + 1) dynamics"
            ) {
                onToggleBand(band, .dynamics)
            }
        }
    }

    private func fieldView(_ field: FLEQField, usable: Bool, large: Bool) -> some View {
        FLEQBandFieldView(
            template: template,
            band: band,
            field: field,
            enabled: usable,
            large: large
        ) { phase, value in
            onMove(band.id, field, phase, value)
        }
    }
}
