import Foundation

// Calendar tile (protocol.md 7.6, security.md 5.9): the next events from the Mac's Calendar,
// read with EventKit after the user allows it. Over VPN event titles are hidden.

/// One event as DeckHost read it from EventKit (host side only; never sent as is).
public struct CalendarEventInfo: Equatable, Sendable {
    public var title: String
    /// Unix seconds.
    public var start: Double
    public var end: Double
    public var allDay: Bool
    /// The calendar's colour, 0...1 each.
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(title: String, start: Double, end: Double, allDay: Bool = false,
                red: Double = 0, green: Double = 0.5, blue: Double = 1) {
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// One line of the calendar card.
public struct CalendarItem: Codable, Equatable, Sendable {
    /// Event title, at most 60 characters; "Etkinlik" over VPN (security.md 5.9).
    public var title: String
    /// "Bugün", "Yarın" or a short weekday.
    public var day: String
    /// "09:30–10:00" or "Tüm gün".
    public var time: String
    public var tint: TileTint

    public init(title: String, day: String, time: String, tint: TileTint) {
        self.title = title
        self.day = day
        self.time = time
        self.tint = tint
    }
}

/// The calendar card (`ControlState.calendar`, protocol.md 7.6).
public struct CalendarCard: Codable, Equatable, Sendable {
    /// "PERŞEMBE".
    public var weekday: String
    /// Day of the month.
    public var day: Int
    /// Upcoming events, at most `maxItems`, soonest first.
    public var items: [CalendarItem]
    /// For the first item: "25 dk sonra", "Şimdi", "2 sa 10 dk sonra".
    public var countdown: String?

    public static let maxItems = 3

    public init(weekday: String, day: Int, items: [CalendarItem], countdown: String? = nil) {
        self.weekday = weekday
        self.day = day
        self.items = items
        self.countdown = countdown
    }
}

/// Builds the card from what DeckHost read (security.md 5.9).
public enum CalendarTile {
    public static let maxTitleLength = 60
    /// Events further away than this are not shown.
    public static let horizon: Double = 48 * 3_600
    static let weekdaysLong = ["PAZAR", "PAZARTESİ", "SALI", "ÇARŞAMBA", "PERŞEMBE", "CUMA", "CUMARTESİ"]
    static let weekdaysShort = ["Paz", "Pzt", "Sal", "Çar", "Per", "Cum", "Cmt"]

    public static func card(events: [CalendarEventInfo], now: Double, timeZone: TimeZone,
                            hideTitles: Bool) -> CalendarCard {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let today = cal.dateComponents([.weekday, .day], from: Date(timeIntervalSince1970: now))
        let upcoming = events
            .filter { $0.start.isFinite && $0.end.isFinite && $0.end > now && $0.start < now + horizon }
            .sorted { ($0.allDay ? 1 : 0, $0.start) < ($1.allDay ? 1 : 0, $1.start) }
            .prefix(CalendarCard.maxItems)
        let items = upcoming.map { e in
            CalendarItem(title: hideTitles ? "Etkinlik" : cleanTitle(e.title),
                         day: dayLabel(e.start, now: now, cal: cal),
                         time: e.allDay ? "Tüm gün" : "\(clock(e.start, cal)) – \(clock(e.end, cal))",
                         tint: tint(red: e.red, green: e.green, blue: e.blue))
        }
        var countdown: String?
        if let first = upcoming.first, !first.allDay {
            countdown = first.start <= now ? "Şimdi" : "\(DashboardState.duration(first.start - now)) sonra"
        }
        return CalendarCard(weekday: weekdaysLong[((today.weekday ?? 1) - 1 + 7) % 7], day: today.day ?? 1,
                            items: Array(items), countdown: countdown)
    }

    static func cleanTitle(_ s: String) -> String {
        let printable = String(String.UnicodeScalarView(s.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
        }))
        // Characters, then at most 4 scalars per character (combining marks can stack).
        let chars = String(printable.trimmingCharacters(in: .whitespaces).prefix(maxTitleLength))
        let cut = String(String.UnicodeScalarView(chars.unicodeScalars.prefix(maxTitleLength * 4)))
            .trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? "Adsız etkinlik" : cut
    }

    static func clock(_ t: Double, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: t))
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func dayLabel(_ t: Double, now: Double, cal: Calendar) -> String {
        let start = cal.startOfDay(for: Date(timeIntervalSince1970: now))
        let days = cal.dateComponents([.day], from: start, to: Date(timeIntervalSince1970: max(t, now))).day ?? 0
        switch days {
        case 0: return "Bugün"
        case 1: return "Yarın"
        default:
            let w = cal.component(.weekday, from: Date(timeIntervalSince1970: t))
            return weekdaysShort[(w - 1 + 7) % 7]
        }
    }

    /// The calendar colour as the nearest tile tint by hue (only fixed names reach the iPad).
    static func tint(red r: Double, green g: Double, blue b: Double) -> TileTint {
        let maxC = max(r, g, b), minC = min(r, g, b), d = maxC - minC
        guard d > 0.05 else { return .blue }
        var hue: Double
        if maxC == r { hue = (g - b) / d } else if maxC == g { hue = 2 + (b - r) / d } else { hue = 4 + (r - g) / d }
        hue = (hue * 60).truncatingRemainder(dividingBy: 360)
        if hue < 0 { hue += 360 }
        switch hue {
        case ..<15, 330...: return .pink      // red, pink
        case ..<60: return .orange            // orange, yellow
        case ..<170: return .green
        case ..<260: return .blue
        default: return .purple
        }
    }
}
