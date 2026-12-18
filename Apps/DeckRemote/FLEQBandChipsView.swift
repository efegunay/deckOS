import DeckCore
import SwiftUI

/// Horizontal scrollable strip of active EQ band chips used in Variant A ("Classic") and iPhone.
struct FLEQBandChipsView: View {
    let template: FLEQTemplate
    let bands: [FLEQBandInfo]
    let selectedID: Int?
    let narrow: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(bands) { band in
                    FLEQBandChip(
                        band: band,
                        shape: band.values[.shape].flatMap(template.shape(value:)),
                        frequencyText: FLStudioEQ.text(template, .frequency, band.values[.frequency]),
                        gainText: FLStudioEQ.text(template, .gain, band.values[.gain]),
                        isSelected: band.id == selectedID,
                        narrow: narrow,
                        onSelect: { onSelect(band.id) }
                    )
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity)
    }
}
