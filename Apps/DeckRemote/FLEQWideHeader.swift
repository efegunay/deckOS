import SwiftUI

/// Wide (iPad) header row of the FL Studio EQ page (FLStudioEQ.swift, protocol.md 7.5):
/// Mixer | Plugin area switch, plug-in title pill, then Solo track, Spectrum, Bypass and Knobs.
/// Display only: every switch sends the page's own control ID (security.md K1).
struct FLEQWideHeader<AreaSwitch: View>: View {
    let areaSwitch: AreaSwitch?
    let pluginTitle: String
    let placeSubtitle: String?
    let soloVisible: Bool
    let soloActive: Bool
    let soloEnabled: Bool
    let soloTrackName: String
    let showsSpectrum: Bool
    let bypassVisible: Bool
    let bypassActive: Bool
    let bypassEnabled: Bool
    let headerBypassed: Bool
    let availableWidth: CGFloat
    let onSolo: () -> Void
    let onToggleSpectrum: () -> Void
    let onBypass: () -> Void
    let onShowKnobs: () -> Void

    /// Wraps into two rows when narrow enough that one row could truncate text or buttons.
    private var stacksRows: Bool { availableWidth < 900 }

    var body: some View {
        if stacksRows {
            VStack(alignment: .leading, spacing: 6) {
                leadingItems
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        trailingButtons
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        } else {
            HStack(spacing: 10) {
                leadingItems
                Spacer(minLength: 4)
                trailingButtons
            }
        }
    }

    private var leadingItems: some View {
        HStack(spacing: 10) {
            if let areaSwitch { areaSwitch }
            pluginPill
            if !bypassVisible && headerBypassed {
                Text("Bypassed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DeckStyle.warn)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    /// Plug-in title and active mixer/channel slot in an outlined pill.
    private var pluginPill: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.orange)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)
            Text(pluginTitle)
                .font(.headline)
                .fixedSize(horizontal: true, vertical: false)
            if let placeSubtitle, !placeSubtitle.isEmpty {
                Text("· \(placeSubtitle)")
                    .font(.subheadline)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DeckStyle.accent, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var trailingButtons: some View {
        // Solo of the plug-in's mixer track: the spectrum is FL Studio's whole output, so soloed it shows
        // this track (FLStudioEQ.swift). Yellow like the mixer's solo key.
        if soloVisible {
            switchButton("Solo track", on: soloActive, onColor: .yellow, onText: .black,
                         enabled: soloEnabled, action: onSolo)
                .accessibilityLabel(soloTrackName.isEmpty ? "Solo track" : "Solo \(soloTrackName)")
        }
        switchButton("Spectrum", on: showsSpectrum, onColor: DeckStyle.accent, onText: .white,
                     enabled: true, action: onToggleSpectrum)
        if bypassVisible {
            switchButton("Bypass", on: bypassActive, onColor: DeckStyle.warn, onText: .black,
                         enabled: bypassEnabled, action: onBypass)
        }
        switchButton("Knobs", on: false, onColor: DeckStyle.accent, onText: .white,
                     enabled: true, action: onShowKnobs)
    }

    private func switchButton(_ title: String, on: Bool, onColor: Color, onText: Color,
                              enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 44)
                .foregroundStyle(on ? onText : DeckStyle.text)
                .background(Capsule().fill(on ? onColor : DeckStyle.well))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "On" : "Off")
    }
}
