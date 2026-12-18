import DeckCore
import SwiftUI

/// Reusable dark-console menu controls for EQ band Shape, Slope and Stereo Placement.
/// Shared by Variant A's band card and Variant B's floating panel; every menu has a >= 44 pt touch target.
struct FLEQBandShapeMenu: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let shape: FLEQShape?
    let enabled: Bool
    var compact = false
    let onPick: (FLEQField, Double) -> Void

    var body: some View {
        Menu {
            Section("Shape") {
                ForEach(template.shapes, id: \.self) { candidate in
                    Button {
                        if let value = template.value(of: candidate) {
                            onPick(.shape, value)
                        }
                    } label: {
                        if candidate == shape {
                            Label(candidate.title, systemImage: "checkmark")
                        } else {
                            Text(candidate.title)
                        }
                    }
                }
            }
            if shape?.hasSlope == true, let param = template.fields[.slope] {
                Section("Slope") {
                    ForEach(FLEQChoiceOption.options(from: param.labels)) { option in
                        Button {
                            onPick(.slope, param.scale.value(ofChoice: option.index))
                        } label: {
                            let label = option.label == "Brickwall" ? "Brickwall" : "\(option.label) dB/oct"
                            if option.index == currentSlopeIndex {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                if let shape {
                    FLEQShapeIcon(shape: shape)
                        .foregroundStyle(band.color)
                        .frame(width: 24, height: 14)
                }
                if !compact, let shape {
                    Text(shape.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(FLEQTheme.textPrimary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.bold())
                    .foregroundStyle(FLEQTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                    .fill(FLEQTheme.control)
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
            .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel("Filter shape")
        .accessibilityValue(shape?.title ?? "")
    }

    private var currentSlopeIndex: Int? {
        guard let param = template.fields[.slope], let v = band.values[.slope] else { return nil }
        let count = param.labels.count
        guard count > 1 else { return nil }
        return Int((v * Double(count - 1)).rounded())
    }
}

/// Direct one-tap menu pill for filter slope (shown when the band's shape supports slope).
struct FLEQBandSlopeMenu: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let enabled: Bool
    let onPick: (FLEQField, Double) -> Void

    var body: some View {
        let param = template.fields[.slope]
        let text = FLStudioEQ.text(template, .slope, band.values[.slope])
        let options = FLEQChoiceOption.options(from: param?.labels ?? [])
        Menu {
            if let param {
                ForEach(options) { option in
                    Button {
                        onPick(.slope, param.scale.value(ofChoice: option.index))
                    } label: {
                        let title = option.label == "Brickwall" ? "Brickwall" : "\(option.label) dB/oct"
                        if option.index == currentIndex {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(text.isEmpty ? "Slope" : text)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(FLEQTheme.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.bold())
                    .foregroundStyle(FLEQTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                    .fill(FLEQTheme.control)
                    .stroke(FLEQTheme.border, lineWidth: 1)
            }
            .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel("Filter slope")
        .accessibilityValue(text)
    }

    private var currentIndex: Int? {
        guard let param = template.fields[.slope], let v = band.values[.slope] else { return nil }
        let count = param.labels.count
        guard count > 1 else { return nil }
        return Int((v * Double(count - 1)).rounded())
    }
}

/// Direct menu pill for stereo placement (Left, Right, Stereo, Mid, Side).
struct FLEQBandStereoMenu: View {
    let template: FLEQTemplate
    let band: FLEQBandInfo
    let enabled: Bool
    let onPick: (FLEQField, Double) -> Void

    var body: some View {
        let param = template.fields[.stereo]
        let current = band.values[.stereo].flatMap { param?.scale.real($0) }.map(Int.init)
        let labels = param?.labels ?? []
        let options = FLEQChoiceOption.options(from: labels)
        let label = current.flatMap { labels.indices.contains($0) ? labels[$0] : nil } ?? "Stereo"
        Menu {
            if let param {
                ForEach(options) { option in
                    Button {
                        onPick(.stereo, param.scale.value(ofChoice: option.index))
                    } label: {
                        if option.index == current {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(label == "Stereo" ? FLEQTheme.textSecondary : band.color)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.bold())
                    .foregroundStyle(FLEQTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
            .background {
                RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                    .fill(FLEQTheme.control)
                    .stroke(label == "Stereo" ? FLEQTheme.border : band.color.opacity(0.45), lineWidth: 1)
            }
            .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel("Stereo placement")
        .accessibilityValue(label)
    }
}

/// Stable `Identifiable` wrapper for static choice lists in EQ menus.
private struct FLEQChoiceOption: Identifiable {
    let id: String
    let index: Int
    let label: String

    static func options(from labels: [String]) -> [FLEQChoiceOption] {
        labels.enumerated().map { FLEQChoiceOption(id: "\($0.offset):\($0.element)", index: $0.offset, label: $0.element) }
    }
}
