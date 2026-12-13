import Foundation

// The `clock` tile (protocol.md 7.6): the iPad draws the time and date from its own clock; the
// host adds a short summary next to the date. Display only (K1).

/// SF Symbols a summary item may name. The remote draws nothing for a name not in this list,
/// so a host can never make it render an arbitrary symbol (protocol.md 7.6).
public enum SummarySymbol {
    public static let claude = "sparkle"
    public static let waiting = "exclamationmark.triangle.fill"
    public static let music = "music.note"
    public static let all: Set<String> = [claude, waiting, music]
}

/// Colour of a summary item; the remote draws an unknown value like `normal`.
public enum SummaryTone {
    public static let normal = "normal"
    public static let warning = "warning"
    public static let critical = "critical"
}

/// One item of the clock tile's summary: `34%`, `1 waiting for permission`, a song title.
public struct SummaryItem: Codable, Equatable, Sendable {
    public var symbol: String
    public var text: String
    public var tone: String

    public static let maxText = 24

    public init(symbol: String, text: String, tone: String = SummaryTone.normal) {
        self.symbol = symbol
        self.text = SummaryItem.clip(text)
        self.tone = tone
    }

    /// A remote clips what it decodes too, so a long text never stretches the tile (7.6).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(symbol: try c.decode(String.self, forKey: .symbol),
                  text: try c.decode(String.self, forKey: .text),
                  tone: try c.decodeIfPresent(String.self, forKey: .tone) ?? SummaryTone.normal)
    }

    /// At most `maxText` characters; a cut text ends with "…".
    static func clip(_ s: String) -> String {
        s.count <= maxText ? s : String(s.prefix(maxText - 1)) + "…"
    }
}

/// `ControlState.clock` (protocol.md 7.6).
public struct ClockCard: Codable, Equatable, Sendable {
    /// At most `maxItems`, in the host's fixed order.
    public var summary: [SummaryItem]

    public static let maxItems = 3

    public init(summary: [SummaryItem]) {
        self.summary = Array(summary.prefix(Self.maxItems))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(summary: try c.decodeIfPresent([SummaryItem].self, forKey: .summary) ?? [])
    }
}

extension DashboardState {
    /// The clock tile's summary, in a fixed order the config cannot change (protocol.md 7.6):
    /// Claude's 5-hour usage, then a waiting permission prompt (only those shown to this
    /// connection) or else a waiting session, then the playing song, but only when a
    /// `media.nowPlaying` tile already makes the Mac read it (security.md 5.6).
    public func clockCard(promptsShown: Int, readsNowPlaying: Bool) -> ClockCard {
        var items: [SummaryItem] = []
        // The same windows as the `claude.fiveHour` tile, so both show one number.
        if let limits = claudeLimits() {
            let used = limits.fiveHour?.usedPercent ?? 0
            var tone = SummaryTone.normal
            if let w = limits.fiveHour {
                let pace = Self.pace(usedPercent: w.usedPercent, resetsAt: w.resetsAt,
                                     window: Self.fiveHourWindow, now: now)
                if w.usedPercent >= 100 || (pace.map { w.usedPercent / 100 > $0.mark } ?? false) {
                    tone = SummaryTone.warning
                }
            }
            items.append(SummaryItem(symbol: SummarySymbol.claude, text: "\(Int(used.rounded()))%", tone: tone))
        }
        let waitingSessions = sessions?.filter { $0.status == .waiting }.count ?? 0
        if promptsShown > 0 {
            items.append(SummaryItem(symbol: SummarySymbol.waiting, text: "\(promptsShown) waiting for permission",
                                     tone: SummaryTone.critical))
        } else if waitingSessions > 0 {
            items.append(SummaryItem(symbol: SummarySymbol.waiting, text: "\(waitingSessions) session\(waitingSessions == 1 ? "" : "s") waiting",
                                     tone: SummaryTone.critical))
        }
        if readsNowPlaying, let media = nowPlaying.shown, media.playing, !media.title.isEmpty {
            items.append(SummaryItem(symbol: SummarySymbol.music, text: media.title))
        }
        return ClockCard(summary: items)
    }
}
