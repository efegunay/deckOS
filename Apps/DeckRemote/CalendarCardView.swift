import DeckCore
import SwiftUI

/// The calendar tile (protocol.md 7.6 `calendar`), drawn like the iPadOS Calendar "Up Next"
/// widget: red weekday, big day number, then the next events with a calendar-colour bar.
/// Display only: a calendar tile has no action (K1). Over VPN the host already replaced
/// the titles with "Event" (security.md 5.9).
struct CalendarCardView: View {
    let calendar: CalendarCard
    let connected: Bool

    var body: some View {
        GeometryReader { geo in
            // As many events as fit the cell,
            // beside the date or under it. The card never grows past its cell (seen on an
            // iPhone in landscape, where three events pushed the date out of the top).
            // Width picks the shape (as before); only height picks how many events, so long
            // titles truncate instead of failing the fit.
            Group {
                if geo.size.width - 32 >= 90 + 16 + 200 {
                    ViewThatFits(in: .vertical) {
                        wide(3)
                        wide(2)
                        wide(1)
                    }
                } else {
                    ViewThatFits(in: .vertical) {
                        narrow(2)
                        narrow(1)
                        narrow(0)
                    }
                }
            }
            .padding(16)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .background(DeckStyle.surface)
        .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
        .opacity(connected ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }

    /// Date on the left, the first `count` events on the right (tiles two or more cells wide).
    private func wide(_ count: Int) -> some View {
        HStack(alignment: .top, spacing: 16) {
            dateBlock
                .frame(minWidth: 90, alignment: .leading)
            events(count)
                .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Date on top, the first `count` events below (one cell wide).
    private func narrow(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            dateBlock
            if count > 0 { events(count) }
        }
        .fixedSize(horizontal: false, vertical: true)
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

    @ViewBuilder private func events(_ count: Int) -> some View {
        if calendar.items.isEmpty {
            Text("No upcoming events")
                .font(.subheadline)
                .foregroundStyle(DeckStyle.secondaryText)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(calendar.items.prefix(count).enumerated()), id: \.offset) { _, item in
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
                Text(item.day == "Today" ? item.time : "\(item.day) · \(item.time)")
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
