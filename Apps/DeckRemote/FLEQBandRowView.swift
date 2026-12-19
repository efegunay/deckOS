import DeckCore
import SwiftUI

/// One row of the wide EQ page's Active Bands panel (FLStudioEQ.swift, protocol.md 7.5):
/// band number badge, frequency, gain or slope, shape icon and name, stereo tag, plus per-row
/// DYN and ON toggles. Display only: every press sends the page's own control ID (security.md K1).
struct FLEQBandRowView: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let isSelected: Bool
    let enabled: Bool
    /// Full-width stacked layout (portrait / Split View) puts info on a single spacious row.
    let wideRow: Bool
    let onSelect: () -> Void
    let onToggleDynamics: () -> Void
    let onToggleEnabled: () -> Void

    var body: some View {
        let shape = band.values[.shape].flatMap(template.shape(value:))
        let hasDynamics = template.fields[.dynamics] != nil

        HStack(spacing: 6) {
            Button(action: onSelect) {
                HStack(spacing: 8) {
                    numberBadge
                    if wideRow {
                        wideInfo(shape: shape)
                    } else {
                        compactInfo(shape: shape)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(band.enabled ? 1 : 0.5)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(rowAccessibilityLabel(shape: shape))
            .accessibilityValue(band.enabled ? "On" : "Off")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if hasDynamics {
                togglePill(title: "DYN", active: band.dynamics, activeColor: .cyan,
                           label: "Band \(band.id + 1) dynamics", action: onToggleDynamics)
            }
            togglePill(title: band.enabled ? "ON" : "OFF", active: band.enabled, activeColor: DeckStyle.ok,
                       label: "Band \(band.id + 1)", action: onToggleEnabled)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isSelected ? band.color.opacity(0.14) : DeckStyle.well.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(band.color, lineWidth: isSelected ? 2 : 0)
        )
    }

    private var numberBadge: some View {
        Text("\(band.id + 1)")
            .font(.subheadline.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(Color.black)
            .frame(width: 26, height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(band.color))
            .accessibilityHidden(true)
    }

    /// Two-line info block for the sidebar column, avoiding truncation at any supported Dynamic Type size.
    private func compactInfo(shape: FLEQShape?) -> some View {
        let freq = FLStudioEQ.text(template, .frequency, band.values[.frequency])
        let valueText = gainOrSlopeText(shape: shape)
        let stereo = FLStudioEQ.text(template, .stereo, band.values[.stereo])

        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(freq.isEmpty ? "—" : freq)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.text)
                    .fixedSize(horizontal: true, vertical: false)
                if !valueText.isEmpty {
                    Text(valueText)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(band.color)
                        .fixedSize(horizontal: true, vertical: false)
                }
                if band.solo {
                    Image(systemName: "headphones")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.cyan)
                        .accessibilityLabel("Solo")
                }
            }
            HStack(spacing: 5) {
                if let shape {
                    FLEQShapeIcon(shape: shape)
                        .foregroundStyle(band.color)
                        .frame(width: 15, height: 10)
                    Text(shape.title)
                        .font(.caption)
                        .foregroundStyle(DeckStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !stereo.isEmpty {
                    stereoBadge(stereo)
                }
            }
        }
    }

    /// One-line info block when the Active Bands panel spans the full width above the band editor.
    private func wideInfo(shape: FLEQShape?) -> some View {
        let freq = FLStudioEQ.text(template, .frequency, band.values[.frequency])
        let valueText = gainOrSlopeText(shape: shape)
        let stereo = FLStudioEQ.text(template, .stereo, band.values[.stereo])

        return HStack(spacing: 10) {
            Text(freq.isEmpty ? "—" : freq)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DeckStyle.text)
                .fixedSize(horizontal: true, vertical: false)
            if !valueText.isEmpty {
                Text(valueText)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(band.color)
                    .fixedSize(horizontal: true, vertical: false)
            }
            if let shape {
                HStack(spacing: 5) {
                    FLEQShapeIcon(shape: shape)
                        .foregroundStyle(band.color)
                        .frame(width: 16, height: 11)
                    Text(shape.title)
                        .font(.footnote)
                        .foregroundStyle(DeckStyle.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if !stereo.isEmpty {
                stereoBadge(stereo)
            }
            if band.solo {
                Image(systemName: "headphones")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.cyan)
                    .accessibilityLabel("Solo")
            }
        }
    }

    private func stereoBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(DeckStyle.secondaryText)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5).fill(DeckStyle.surface))
            .fixedSize(horizontal: true, vertical: false)
    }

    private func togglePill(title: String, active: Bool, activeColor: Color, label: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(active ? Color.black : DeckStyle.secondaryText)
                .padding(.horizontal, 6)
                .frame(minWidth: 44, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(active ? activeColor : DeckStyle.well))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(label)
        .accessibilityValue(active ? "On" : "Off")
    }

    private func gainOrSlopeText(shape: FLEQShape?) -> String {
        if shape?.hasGain == true {
            return FLStudioEQ.text(template, .gain, band.values[.gain])
        }
        if shape?.hasSlope == true {
            return FLStudioEQ.text(template, .slope, band.values[.slope])
        }
        return ""
    }

    private func rowAccessibilityLabel(shape: FLEQShape?) -> String {
        let parts = [
            "Band \(band.id + 1)",
            shape?.title ?? "",
            FLStudioEQ.text(template, .frequency, band.values[.frequency]),
            gainOrSlopeText(shape: shape),
            FLStudioEQ.text(template, .stereo, band.values[.stereo]),
        ].filter { !$0.isEmpty }
        return parts.joined(separator: ", ")
    }
}
