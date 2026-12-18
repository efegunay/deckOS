import DeckCore
import SwiftUI

/// Compact floating band HUD for Variant B ("Full curve"), positioned near the selected band node
/// by `FLEQCurveView` via `FLEQFloatingPlacement` so it never hides the node or its DYN handle.
struct FLEQFloatingBandPanel: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let bands: [FLEQBandInfo]
    let enabled: Bool
    let canSolo: Bool
    let onSelectBand: (Int) -> Void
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
        VStack(spacing: 8) {
            topRow
            fieldsRow
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.panelRadius)
                .fill(FLEQTheme.panelFloating.opacity(0.95))
                .stroke(band.color.opacity(band.enabled ? 0.65 : 0.3), lineWidth: 1.25)
        }
        .overlay(alignment: .top) {
            Capsule()
                .fill(band.enabled ? band.color : FLEQTheme.textMuted.opacity(0.4))
                .frame(height: 2.5)
                .padding(.horizontal, 16)
                .padding(.top, 1.5)
                .accessibilityHidden(true)
        }
        .shadow(color: Color.black.opacity(0.55), radius: 18, y: 6)
    }

    // MARK: Header Row

    private var topRow: some View {
        HStack(spacing: 6) {
            bandPickerBadge
            ViewThatFits(in: .horizontal) {
                FLEQBandShapeMenu(template: template, band: band, shape: shape, enabled: enabled, compact: false) {
                    onPick(band.id, $0, $1)
                }
                FLEQBandShapeMenu(template: template, band: band, shape: shape, enabled: enabled, compact: true) {
                    onPick(band.id, $0, $1)
                }
            }
            if shape?.hasSlope == true {
                FLEQBandSlopeMenu(template: template, band: band, enabled: enabled) {
                    onPick(band.id, $0, $1)
                }
            }
            FLEQBandStereoMenu(template: template, band: band, enabled: enabled) {
                onPick(band.id, $0, $1)
            }
            Spacer(minLength: 2)
            FLEQToggleButton(
                title: "ON",
                symbol: "power",
                iconOnly: true,
                isOn: band.enabled,
                tint: FLEQTheme.powerOn,
                showsLED: false,
                enabled: enabled,
                accessibilityTitle: "Band \(band.id + 1) power"
            ) {
                onToggleBand(band, .enabled)
            }
            if canSolo {
                FLEQToggleButton(
                    title: "Solo",
                    symbol: "headphones",
                    iconOnly: true,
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
                    symbol: nil,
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
    }

    /// Band number badge that also offers quick switching among active used bands if nodes overlap.
    private var bandPickerBadge: some View {
        Menu {
            Section("Active Bands") {
                ForEach(bands) { item in
                    let itemShape = item.values[.shape].flatMap(template.shape(value:))?.title ?? "EQ"
                    let freq = FLStudioEQ.text(template, .frequency, item.values[.frequency])
                    Button {
                        onSelectBand(item.id)
                    } label: {
                        let label = "Band \(item.id + 1) · \(itemShape) · \(freq)"
                        if item.id == band.id {
                            Label(label, systemImage: "checkmark")
                        } else {
                            Text(label)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("\(band.id + 1)")
                    .font(.subheadline.weight(.heavy))
                    .monospacedDigit()
                if bands.count > 1 {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(band.enabled ? FLEQTheme.darkInk : band.color)
            .padding(.horizontal, 9)
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                    .fill(band.enabled ? band.color : FLEQTheme.well)
                    .stroke(band.enabled ? Color.clear : band.color.opacity(0.6), lineWidth: 1.25)
            }
            .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
        }
        .accessibilityLabel("Band \(band.id + 1), switch band")
    }

    // MARK: Value Readouts

    private var fieldsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                denseField(.frequency, usable: enabled)
                    .frame(minWidth: 130)
                denseField(.gain, usable: gainUsable)
                    .frame(minWidth: 96)
                denseField(.q, usable: enabled)
                    .frame(minWidth: 84)
                if hasDynamicRange {
                    denseField(.dynamicRange, usable: gainUsable)
                        .frame(minWidth: 100)
                }
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    denseField(.frequency, usable: enabled)
                    denseField(.gain, usable: gainUsable)
                }
                HStack(spacing: 6) {
                    denseField(.q, usable: enabled)
                    if hasDynamicRange {
                        denseField(.dynamicRange, usable: gainUsable)
                    }
                }
            }
        }
    }

    private func denseField(_ field: FLEQField, usable: Bool) -> some View {
        FLEQBandFieldView(
            template: template,
            band: band,
            field: field,
            enabled: usable,
            dense: true
        ) { phase, value in
            onMove(band.id, field, phase, value)
        }
    }
}
