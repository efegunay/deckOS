import SwiftUI

/// Top bar of the FL Studio EQ plug-in page: area switch (iPad), plug-in identity badge with live LED,
/// layout design switcher (iPad), optional track solo, spectrum analyzer toggle and knobs switch.
struct FLEQHeaderView<AreaSwitch: View>: View {
    let title: String
    let slotSubtitle: String?
    let bypassed: Bool
    let narrow: Bool
    @Binding var design: FLEQDesign
    let showSoloTrack: Bool
    let soloTrackOn: Bool
    let soloTrackEnabled: Bool
    let soloTrackSubtitle: String
    let showsSpectrum: Bool
    let onSoloTrack: () -> Void
    let onToggleSpectrum: () -> Void
    let onShowKnobs: () -> Void
    @ViewBuilder let areaSwitch: AreaSwitch

    var body: some View {
        HStack(spacing: narrow ? 6 : 8) {
            areaSwitch
            pluginBadge
            if bypassed {
                bypassBadge
            }
            Spacer(minLength: 4)
            if !narrow {
                FLEQDesignSwitch(design: $design)
            }
            if showSoloTrack {
                FLEQToggleButton(
                    title: narrow ? "S" : "Solo",
                    symbol: nil,
                    isOn: soloTrackOn,
                    tint: FLEQTheme.soloAmber,
                    showsLED: !narrow,
                    enabled: soloTrackEnabled,
                    accessibilityTitle: soloTrackSubtitle.isEmpty ? "Solo track" : "Solo \(soloTrackSubtitle)",
                    action: onSoloTrack
                )
            }
            FLEQToggleButton(
                title: "Spectrum",
                symbol: "waveform.path.ecg",
                iconOnly: narrow,
                isOn: showsSpectrum,
                tint: FLEQTheme.accent,
                showsLED: false,
                action: onToggleSpectrum
            )
            Button(action: onShowKnobs) {
                HStack(spacing: 5) {
                    Image(systemName: "dial.medium")
                        .font(.footnote.bold())
                        .accessibilityHidden(true)
                    if !narrow {
                        Text("Knobs")
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(FLEQTheme.textSecondary)
                .padding(.horizontal, narrow ? 0 : 11)
                .frame(minWidth: FLEQTheme.minimumTouchTarget, minHeight: FLEQTheme.minimumTouchTarget)
                .background {
                    RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius)
                        .fill(FLEQTheme.control)
                        .stroke(FLEQTheme.border, lineWidth: 1)
                }
                .contentShape(.rect(cornerRadius: FLEQTheme.buttonRadius))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Knobs")
            .accessibilityHint("Switch to the eight plug-in knobs")
        }
    }

    private var pluginBadge: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(bypassed ? FLEQTheme.bypassCoral : FLEQTheme.powerOn)
                .frame(width: 8, height: 8)
                .shadow(color: (bypassed ? FLEQTheme.bypassCoral : FLEQTheme.powerOn).opacity(0.75), radius: 4)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(FLEQTheme.textPrimary)
                .lineLimit(1)
            if !narrow, let slotSubtitle, !slotSubtitle.isEmpty {
                Text("· \(slotSubtitle)")
                    .font(.footnote)
                    .foregroundStyle(FLEQTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, narrow ? 10 : 13)
        .frame(minHeight: FLEQTheme.minimumTouchTarget)
        .background {
            RoundedRectangle(cornerRadius: FLEQTheme.buttonRadius + 1)
                .fill(FLEQTheme.panel)
                .stroke(bypassed ? FLEQTheme.bypassCoral.opacity(0.5) : FLEQTheme.borderStrong, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(badgeAccessibilityLabel)
    }

    private var bypassBadge: some View {
        Text("BYPASSED")
            .font(.caption2.bold())
            .tracking(0.8)
            .foregroundStyle(FLEQTheme.bypassCoral)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background {
                Capsule()
                    .fill(FLEQTheme.bypassCoral.opacity(0.16))
                    .stroke(FLEQTheme.bypassCoral.opacity(0.55), lineWidth: 1)
            }
            .lineLimit(1)
    }

    private var badgeAccessibilityLabel: String {
        var parts = [title]
        if let slotSubtitle, !slotSubtitle.isEmpty { parts.append(slotSubtitle) }
        if bypassed { parts.append("Bypassed") }
        return parts.joined(separator: ", ")
    }
}
