import DeckCore
import SwiftUI

/// The clock tile (protocol.md 7.6 `clock`), drawn like the iPadOS Lock Screen: the date with
/// the host's short summary on one line, then a big time. Time and date come from the iPad's
/// own clock and time zone; the host only sends the summary. Display only (K1).
struct ClockTileView: View {
    let clock: ClockCard
    let connected: Bool

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f
    }()

    var body: some View {
        GeometryReader { geo in
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 4) {
                    statusLine(context.date)
                    Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: timeSize(geo.size), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .tracking(-timeSize(geo.size) * 0.03)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .foregroundStyle(DeckStyle.text)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 4)
        .clipped()
        .opacity(connected ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }

    /// Big enough to fill the tile like the Lock Screen clock, never wider than the tile.
    private func timeSize(_ size: CGSize) -> CGFloat {
        // Leaves room for the status line in a one-row cell.
        max(28, min(size.height * 0.6, size.height - 40, size.width * 0.36))
    }

    /// "Thursday, December 11 · ✦ 34% · ⚠ 1 waiting for permission"; items that do not fit are left out.
    private func statusLine(_ date: Date) -> some View {
        ViewThatFits(in: .horizontal) {
            ForEach((0...clock.summary.count).reversed(), id: \.self) { count in
                HStack(spacing: 8) {
                    Text(Self.dateFormat.string(from: date))
                    ForEach(Array(clock.summary.prefix(count).enumerated()), id: \.offset) { _, item in
                        Text("·").foregroundStyle(DeckStyle.secondaryText).accessibilityHidden(true)
                        summaryItem(item)
                    }
                }
                .fixedSize()
            }
        }
        .font(.title3.weight(.semibold))
        .foregroundStyle(DeckStyle.text)
        .lineLimit(1)
    }

    private func summaryItem(_ item: SummaryItem) -> some View {
        HStack(spacing: 5) {
            // Only symbols from the fixed table are drawn (protocol.md 7.6).
            if SummarySymbol.all.contains(item.symbol) {
                Image(systemName: item.symbol)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(symbolColor(item))
            }
            Text(item.text)
                .foregroundStyle(textColor(item.tone))
        }
    }

    private func textColor(_ tone: String) -> Color {
        switch tone {
        case SummaryTone.warning: return DeckStyle.warn
        case SummaryTone.critical: return DeckStyle.danger
        default: return DeckStyle.text
        }
    }

    private func symbolColor(_ item: SummaryItem) -> Color {
        if item.tone != SummaryTone.normal { return textColor(item.tone) }
        // Claude's own colour for its sparkle, like the Claude tiles.
        return item.symbol == SummarySymbol.claude ? Color(rgb: PageTheme.claude.palette(.dark).chart)
            : DeckStyle.secondaryText
    }
}
