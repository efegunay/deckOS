import DeckCore
import SwiftUI

/// The calendar tile (protocol.md 7.6 `calendar`), drawn like the iPadOS Calendar "Up Next"
/// widget: red weekday, big day number, then the next events with a calendar-colour bar.
/// Display only: a calendar tile has no action (K1). Over VPN the host already replaced
/// the titles with "Etkinlik" (security.md 5.9).
struct CalendarCardView: View {
    let calendar: CalendarCard
    let connected: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            wide
            narrow
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DeckStyle.surface)
        .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
        .opacity(connected ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }

    /// Date on the left, events on the right (tiles two or more cells wide).
    private var wide: some View {
        HStack(alignment: .top, spacing: 16) {
            dateBlock
                .frame(minWidth: 90, alignment: .leading)
            events
                .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Date on top, events below (one cell wide).
    private var narrow: some View {
        VStack(alignment: .leading, spacing: 8) {
            dateBlock
            events
        }
    }

    private var dateBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(calendar.weekday)
                .font(.caption.weight(.bold))
                .foregroundStyle(.red)
            Text("\(calendar.day)")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(DeckStyle.text)
                .monospacedDigit()
            if let countdown = calendar.countdown {
                Text(countdown)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    @ViewBuilder private var events: some View {
        if calendar.items.isEmpty {
            Text("Yaklaşan etkinlik yok")
                .font(.subheadline)
                .foregroundStyle(DeckStyle.secondaryText)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(calendar.items.enumerated()), id: \.offset) { _, item in
                    row(item)
                }
            }
        }
    }

    private func row(_ item: CalendarItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color(item.tint))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DeckStyle.text)
                Text(item.day == "Bugün" ? item.time : "\(item.day) · \(item.time)")
                    .font(.footnote)
                    .foregroundStyle(DeckStyle.secondaryText)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func color(_ tint: TileTint) -> Color {
        switch tint {
        case .green: return .green
        case .blue: return .blue
        case .orange: return .orange
        case .pink: return .pink
        case .purple: return .purple
        }
    }
}
