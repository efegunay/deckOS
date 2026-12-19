import DeckCore
import SwiftUI

/// Range toggle, Fine 1/4x toggle, and selected band readout for the wide EQ curve card
/// (variant A, protocol.md 7.5): floats inside the top of the curve on wide widths and stacks
/// cleanly above the curve on narrower widths so pills never collide or truncate. Display only (security.md K1).
struct FLEQCurveHeader: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo?
    @Binding var focuses: Bool
    @Binding var fine: Bool
    let window: ClosedRange<Double>?
    let availableWidth: CGFloat

    /// Floats over the top inset of the curve when wide enough for both pills on one row.
    static func overlaysCurve(width: CGFloat) -> Bool { width >= 820 }

    private var stacksRows: Bool { !Self.overlaysCurve(width: availableWidth) }

    var body: some View {
        if stacksRows {
            VStack(alignment: .leading, spacing: 6) {
                controlsRow
                if let band {
                    ScrollView(.horizontal) {
                        readoutPill(band)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        } else {
            HStack(spacing: 10) {
                controlsRow
                Spacer(minLength: 8)
                if let band {
                    ScrollView(.horizontal) {
                        readoutPill(band)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .defaultScrollAnchor(.trailing)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 8) {
            rangeToggle
            fineToggle
        }
    }

    /// Full (10 Hz - 30 kHz) vs Focus (4 octaves around the selected band).
    private var rangeToggle: some View {
        HStack(spacing: 2) {
            rangeButton(title: "Full · 10–30k", active: !focuses, enabled: true,
                        label: "Full range, 10 Hz to 30 kHz") {
                focuses = false
            }
            rangeButton(title: focusTitle, active: focuses, enabled: band != nil,
                        label: "Focus range, 4 octaves around selected band") {
                focuses = true
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 12).fill(DeckStyle.groove.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DeckStyle.separator.opacity(0.45), lineWidth: 1))
    }

    private var focusTitle: String {
        guard focuses, let window else { return "Focus · 4 Oct" }
        return "Focus · \(Self.hzText(window.lowerBound))–\(Self.hzText(window.upperBound))"
    }

    private func rangeButton(title: String, active: Bool, enabled: Bool, label: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(active ? DeckStyle.text : DeckStyle.secondaryText)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(active ? DeckStyle.well : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// Scales drag deltas to 1/4x on both the curve and the vertical faders.
    private var fineToggle: some View {
        Button {
            fine.toggle()
        } label: {
            Text("Fine 1/4×")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(fine ? Color.black : Color.yellow)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(fine ? Color.yellow : DeckStyle.groove.opacity(0.92))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.yellow.opacity(fine ? 1 : 0.65), lineWidth: 1.5)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Fine precision, one quarter speed")
        .accessibilityValue(fine ? "On" : "Off")
    }

    /// Floating selected band readout pill matching variant A.
    private func readoutPill(_ band: FLEQBandInfo) -> some View {
        let shape = band.values[.shape].flatMap(template.shape(value:))
        let freqText = FLStudioEQ.text(template, .frequency, band.values[.frequency])
        let noteText = FLEQCompare.note(template, band.values[.frequency])
        let qText = FLStudioEQ.text(template, .q, band.values[.q])
        let hasDynamicField = template.fields[.dynamicRange] != nil
        let dynActive = band.dynamics && shape?.hasGain != false
        let dynText = dynActive
            ? FLStudioEQ.text(template, .dynamicRange, band.values[.dynamicRange])
            : "Off"

        return HStack(spacing: 6) {
            Circle()
                .fill(band.color.opacity(band.enabled ? 1 : 0.4))
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)

            Text("Band \(band.id + 1)")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DeckStyle.text)

            separatorDot

            Text(freqText.isEmpty ? "—" : freqText)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DeckStyle.text)

            if !noteText.isEmpty {
                Text("(\(noteText))")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
            }

            if shape?.hasGain != false {
                let gainText = FLStudioEQ.text(template, .gain, band.values[.gain])
                separatorDot
                Text(gainText.isEmpty ? "—" : gainText)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.text)
            } else if shape?.hasSlope == true {
                let slopeText = FLStudioEQ.text(template, .slope, band.values[.slope])
                separatorDot
                Text(slopeText.isEmpty ? "—" : slopeText)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.text)
            }

            if !qText.isEmpty {
                separatorDot
                Text("Q \(qText)")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.text)
            }

            if hasDynamicField {
                Text("DYN \(dynText.isEmpty ? "—" : dynText)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(dynActive ? Color.cyan : DeckStyle.secondaryText)
                    .padding(.leading, 4)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 12)
        .frame(minHeight: 38)
        .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.groove.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(band.color.opacity(0.4), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var separatorDot: some View {
        Text("·")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DeckStyle.secondaryText)
            .accessibilityHidden(true)
    }

    private static func hzText(_ hz: Double) -> String {
        hz >= 1000
            ? String(format: hz >= 10000 ? "%.0f kHz" : "%.1f kHz", hz / 1000)
            : String(format: "%.0f Hz", hz)
    }
}
