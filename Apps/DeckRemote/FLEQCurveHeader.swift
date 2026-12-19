import DeckCore
import SwiftUI

/// Top toolbar of the wide EQ curve card (protocol.md 7.5): Full / Focus range toggle,
/// Fine 1/4x drag-precision toggle, and the selected band's live readout (frequency, note,
/// gain or slope, Q and dynamic range). Display only (security.md K1).
struct FLEQCurveHeader: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo?
    @Binding var focuses: Bool
    @Binding var fine: Bool
    let window: ClosedRange<Double>?
    let availableWidth: CGFloat

    private var stacksRows: Bool { availableWidth < (window == nil ? 720 : 860) }

    var body: some View {
        Group {
            if stacksRows {
                VStack(alignment: .leading, spacing: 6) {
                    controlsRow
                    if let band {
                        ScrollView(.horizontal) {
                            readout(band)
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    controlsRow
                    Spacer(minLength: 8)
                    if let band {
                        ScrollView(.horizontal) {
                            readout(band)
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                        .defaultScrollAnchor(.trailing)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private var controlsRow: some View {
        HStack(spacing: 8) {
            rangeToggle
            fineToggle
            if let window {
                Text("\(Self.hzText(window.lowerBound)) – \(Self.hzText(window.upperBound))")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    /// Full (10 Hz - 30 kHz) vs Focus (4 octaves around the selected band).
    private var rangeToggle: some View {
        HStack(spacing: 2) {
            rangeButton(title: "Full", active: !focuses, enabled: true,
                        label: "Full range, 10 Hz to 30 kHz") {
                focuses = false
            }
            rangeButton(title: "Focus", active: focuses, enabled: band != nil,
                        label: "Focus range, 4 octaves around selected band") {
                focuses = true
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
    }

    private func rangeButton(title: String, active: Bool, enabled: Bool, label: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(active ? Color.white : DeckStyle.secondaryText)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 9).fill(active ? DeckStyle.accent : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 9))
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
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(fine ? Color.black : DeckStyle.text)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 11).fill(fine ? Color.cyan : DeckStyle.well))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.cyan, lineWidth: fine ? 1.5 : 0))
                .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Fine precision, one quarter speed")
        .accessibilityValue(fine ? "On" : "Off")
    }

    private func readout(_ band: FLEQBandInfo) -> some View {
        let shape = band.values[.shape].flatMap(template.shape(value:))
        let freqText = FLStudioEQ.text(template, .frequency, band.values[.frequency])
        let noteText = FLEQCompare.note(template, band.values[.frequency])
        let qText = FLStudioEQ.text(template, .q, band.values[.q])
        let hasDynamicField = template.fields[.dynamicRange] != nil
        let dynActive = band.dynamics && shape?.hasGain != false
        let dynText = dynActive
            ? FLStudioEQ.text(template, .dynamicRange, band.values[.dynamicRange])
            : "Off"

        return HStack(spacing: 10) {
            Text("\(band.id + 1)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.black)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(band.color.opacity(band.enabled ? 1 : 0.4)))
                .accessibilityLabel("Band \(band.id + 1)")

            metric(label: "FREQ", value: freqText.isEmpty ? "—" : freqText, detail: noteText, tint: DeckStyle.text)

            if shape?.hasGain != false {
                let gainText = FLStudioEQ.text(template, .gain, band.values[.gain])
                metric(label: "GAIN", value: gainText.isEmpty ? "—" : gainText, detail: "", tint: band.color)
            } else if shape?.hasSlope == true {
                let slopeText = FLStudioEQ.text(template, .slope, band.values[.slope])
                metric(label: "SLOPE", value: slopeText.isEmpty ? "—" : slopeText, detail: "", tint: band.color)
            }

            metric(label: "Q", value: qText.isEmpty ? "—" : qText, detail: "", tint: DeckStyle.text)

            if hasDynamicField {
                metric(label: "DYN", value: dynText.isEmpty ? "—" : dynText, detail: "",
                       tint: dynActive ? .cyan : DeckStyle.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func metric(label: String, value: String, detail: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(DeckStyle.secondaryText)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private static func hzText(_ hz: Double) -> String {
        hz >= 1000
            ? String(format: hz >= 10000 ? "%.0f kHz" : "%.1f kHz", hz / 1000)
            : String(format: "%.0f Hz", hz)
    }
}
