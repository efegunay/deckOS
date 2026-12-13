import DeckCore
import SwiftUI

/// The `mac.topApps` list (protocol.md 7.6 `ControlState.bars`), drawn like Screen Time's "Most
/// used": app icon, name, the share on the right and a bar under them. A bar's full track is the
/// whole Mac (all cores), so the bars are not scaled to the largest app (protocol.md 7.6). The
/// host sends at most 5 rows; more are not drawn.
struct TopAppsList: View {
    let title: String
    /// What an older remote would draw; its first line stands in for an empty list.
    let subtitle: String
    let bars: [TileBar]
    let icons: [String: UIImage]
    var badge: String? = nil
    /// The tile's height, to draw only the rows that fit.
    let height: CGFloat

    /// A row's height, about 46 pt at the default text size.
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 46

    /// The header takes about 34 pt, each row `rowHeight`.
    private var fit: Int { max(1, Int((height - 36 - 34) / rowHeight)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(DeckStyle.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if let badge { BadgePill(text: badge) }
            }
            .padding(.bottom, 8)
            if bars.isEmpty {
                Spacer(minLength: 0)
                Text(subtitle.split(separator: "\n").first.map(String.init) ?? "")
                    .font(.subheadline)
                    .foregroundStyle(DeckStyle.secondaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            } else {
                let shown = Array(bars.prefix(min(fit, TopAppsTracker.maxApps)))
                ForEach(Array(shown.enumerated()), id: \.offset) { i, bar in
                    if i > 0 { Spacer(minLength: 0).frame(maxHeight: 10) }
                    TopAppRow(bar: bar, icon: bar.iconHash.flatMap { icons[$0] })
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// One app: icon, name and share, and a bar over a track that stands for the whole Mac.
private struct TopAppRow: View {
    let bar: TileBar
    let icon: UIImage?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon {
                    Image(uiImage: icon).resizable().scaledToFit()
                } else {
                    // No icon yet (or none): a neutral app-shaped plate.
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(DeckStyle.well)
                        .overlay(Image(systemName: "app.dashed")
                            .font(.footnote)
                            .foregroundStyle(DeckStyle.secondaryText))
                }
            }
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(bar.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DeckStyle.text)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(bar.text)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(DeckStyle.secondaryText)
                        .lineLimit(1)
                }
                GeometryReader { geo in
                    let share = CGFloat(min(max(bar.value, 0), 1))
                    ZStack(alignment: .leading) {
                        Capsule().fill(DeckStyle.well)
                        // A sliver stays visible for a small share, like Screen Time's bars.
                        Capsule().fill(Color.blue)
                            .frame(width: max(geo.size.height, geo.size.width * share))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
