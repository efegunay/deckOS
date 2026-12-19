import DeckCore
import SwiftUI

/// Left panel of the wide EQ page (FLStudioEQ.swift, protocol.md 7.5): lists every used band
/// reported by the host ("Active bands N / 24") with selection, per-row DYN and ON toggles.
/// Does not add or remove bands because `FLEQField.used` is not writable (FLStudioEQ.swift, security.md K1).
struct FLEQBandListView: View {
    let template: FLEQTemplate
    let bands: [FLEQBandInfo]
    let selectedID: Int?
    let enabled: Bool
    /// True when stacked full-width above the band editor on narrower iPad windows.
    let wideRows: Bool
    let onSelect: (Int) -> Void
    let onToggleDynamics: (FLEQBandInfo) -> Void
    let onToggleEnabled: (FLEQBandInfo) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Active bands")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DeckStyle.text)
                Spacer(minLength: 4)
                Text("\(bands.count) / \(template.bands)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if bands.isEmpty {
                VStack(spacing: 4) {
                    Text("No active bands")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DeckStyle.text)
                    Text("Add bands in \(template.title) on your Mac.")
                        .font(.caption)
                        .foregroundStyle(DeckStyle.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(12)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(bands) { band in
                            FLEQBandRowView(
                                template: template,
                                band: band,
                                isSelected: band.id == selectedID,
                                enabled: enabled,
                                wideRow: wideRows,
                                onSelect: { onSelect(band.id) },
                                onToggleDynamics: { onToggleDynamics(band) },
                                onToggleEnabled: { onToggleEnabled(band) }
                            )
                        }
                    }
                }
                .scrollIndicators(.visible)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: DeckStyle.keyRadius).fill(DeckStyle.surface))
    }
}
