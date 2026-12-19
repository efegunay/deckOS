import DeckCore
import SwiftUI

/// Right/bottom parameter controls of the wide EQ band editor (variant A, FLStudioEQ.swift, protocol.md 7.5):
/// all filter shapes with icons, slope grid (enabled only where the template's shape allows slope),
/// stereo placement segmented control, and Normal 1x / Fine 1/4x fader precision.
/// Display only: every pick sends the page's own control ID (security.md K1).
struct FLEQBandParametersView: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let enabled: Bool
    @Binding var fine: Bool
    let panelWidth: CGFloat
    let onPick: (FLEQField, Double) -> Void

    private struct Choice: Identifiable {
        let id: String
        let index: Int
        let label: String
    }

    var body: some View {
        let shape = band.values[.shape].flatMap(template.shape(value:))
        VStack(alignment: .leading, spacing: 6) {
            shapeSection(current: shape)
            if let slopeParam = template.fields[.slope], !slopeParam.labels.isEmpty {
                slopeSection(param: slopeParam, allowsSlope: shape?.hasSlope == true)
            }
            if panelWidth >= 600 {
                HStack(alignment: .top, spacing: 10) {
                    if let stereoParam = template.fields[.stereo], !stereoParam.labels.isEmpty {
                        stereoSection(param: stereoParam)
                    }
                    precisionSection
                        .frame(width: 244)
                }
            } else {
                if let stereoParam = template.fields[.stereo], !stereoParam.labels.isEmpty {
                    stereoSection(param: stereoParam)
                }
                precisionSection
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Filter shape

    private func shapeSection(current: FLEQShape?) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4),
                            count: panelWidth >= 350 ? 5 : 3)
        return VStack(alignment: .leading, spacing: 4) {
            sectionHeader("FILTER SHAPE",
                          hint: panelWidth >= 320 ? "1-tap · \(template.shapes.count) shapes" : nil)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(template.shapes, id: \.self) { shape in
                    let selected = shape == current
                    Button {
                        if let v = template.value(of: shape) { onPick(.shape, v) }
                    } label: {
                        VStack(spacing: 3) {
                            FLEQShapeIcon(shape: shape)
                                .foregroundStyle(selected ? band.color : DeckStyle.text)
                                .frame(width: 22, height: 12)
                            Text(shape.title)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? DeckStyle.text : DeckStyle.secondaryText)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(selected ? band.color.opacity(0.2) : DeckStyle.well)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(band.color, lineWidth: selected ? 1.5 : 0)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .opacity(enabled ? 1 : 0.45)
                    .accessibilityLabel(shape.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Slope

    private func slopeSection(param: FLEQParam, allowsSlope: Bool) -> some View {
        let choices = param.labels.enumerated().map { Choice(id: $0.element, index: $0.offset, label: $0.element) }
        let selectedIndex = band.values[.slope].map { v in
            min(max(Int((v * Double(param.labels.count - 1)).rounded()), 0), param.labels.count - 1)
        }
        let usable = enabled && allowsSlope

        return VStack(alignment: .leading, spacing: 4) {
            sectionHeader("SLOPE (DB/OCT)", hint: "Active on Cut / Band Pass")
            if choices.count == 11 && panelWidth >= 288 {
                // Six-column two-row grid: 0..30 on top, 36..96 + 2-column Brickwall below.
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    GridRow {
                        ForEach(choices.prefix(6)) { choice in
                            slopeButton(choice, param: param, selected: choice.index == selectedIndex, usable: usable)
                        }
                    }
                    GridRow {
                        ForEach(choices.dropFirst(6).prefix(4)) { choice in
                            slopeButton(choice, param: param, selected: choice.index == selectedIndex, usable: usable)
                        }
                        if let brickwall = choices.last {
                            slopeButton(brickwall, param: param, selected: brickwall.index == selectedIndex, usable: usable)
                                .gridCellColumns(2)
                        }
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 4)], spacing: 4) {
                    ForEach(choices) { choice in
                        slopeButton(choice, param: param, selected: choice.index == selectedIndex, usable: usable)
                    }
                }
            }
        }
        .opacity(allowsSlope ? 1 : 0.45)
    }

    private func slopeButton(_ choice: Choice, param: FLEQParam, selected: Bool, usable: Bool) -> some View {
        let label = choice.label == "Brickwall" ? "Brickwall" : "\(choice.label) dB per octave"
        return Button {
            onPick(.slope, param.scale.value(ofChoice: choice.index))
        } label: {
            Text(choice.label)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(selected && usable ? Color.black : DeckStyle.text)
                .padding(.horizontal, 4)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(selected && usable ? band.color : DeckStyle.well)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(selected && !usable ? DeckStyle.secondaryText.opacity(0.6) : Color.clear, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!usable)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected && usable ? .isSelected : [])
    }

    // MARK: Stereo placement

    private func stereoSection(param: FLEQParam) -> some View {
        let choices = param.labels.enumerated().map { Choice(id: $0.element, index: $0.offset, label: $0.element) }
        let selectedIndex = band.values[.stereo].flatMap { param.scale.real($0) }.map { Int($0.rounded()) }

        return VStack(alignment: .leading, spacing: 4) {
            sectionHeader("STEREO PLACEMENT", hint: panelWidth >= 300 ? "1-tap" : nil)
            HStack(spacing: 2) {
                ForEach(choices) { choice in
                    let selected = choice.index == selectedIndex
                    Button {
                        onPick(.stereo, param.scale.value(ofChoice: choice.index))
                    } label: {
                        Text(choice.label)
                            .font(.caption.weight(.semibold))
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(selected ? Color.white : DeckStyle.secondaryText)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 9).fill(selected ? DeckStyle.accent : .clear))
                            .contentShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .accessibilityLabel("Stereo placement, \(choice.label)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
            .opacity(enabled ? 1 : 0.45)
        }
    }

    // MARK: Fader precision

    private var precisionSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionHeader("FADER PRECISION", hint: nil)
            HStack(spacing: 2) {
                precisionButton(title: "Normal · 1×", active: !fine, activeFill: DeckStyle.surface,
                                activeText: DeckStyle.text, inactiveText: DeckStyle.secondaryText,
                                label: "Normal precision, 1x speed") {
                    fine = false
                }
                precisionButton(title: "Fine · 1/4×", active: fine, activeFill: Color.yellow,
                                activeText: .black, inactiveText: .yellow,
                                label: "Fine precision, one quarter speed") {
                    fine = true
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 11).fill(DeckStyle.well))
        }
    }

    private func precisionButton(title: String, active: Bool, activeFill: Color, activeText: Color,
                                 inactiveText: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(active ? activeText : inactiveText)
                .padding(.horizontal, 8)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 9).fill(active ? activeFill : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func sectionHeader(_ title: String, hint: String?) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(DeckStyle.secondaryText)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityAddTraits(.isHeader)
            if let hint {
                Spacer(minLength: 4)
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(DeckStyle.secondaryText.opacity(0.75))
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}
