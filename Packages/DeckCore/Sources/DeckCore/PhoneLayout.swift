import Foundation

/// The iPhone's portrait page: a scrolling column instead of the Mac's 5 x 3 grid, like the iOS
/// Home Screen. Plain keys become rows of app-style icons, everything else a widget card, full
/// width or two side by side. Only where a control is drawn changes: touches name the same
/// controls and nothing new reaches the Mac (protocol.md 7.1 "Compact remotes", security.md K1).
public enum PhoneLayout {
    /// One control as the Mac placed it, with how the phone draws it.
    public struct Item: Equatable, Sendable {
        public var controlID: String
        public var kind: ControlKind
        public var slot: GridSlot
        /// A plain key: drawn as an icon in a row of four.
        public var isIcon: Bool
        /// A card that needs the full width whatever its size on the Mac (Now Playing, a list of
        /// rows, a smart stack).
        public var prefersFull: Bool

        public init(controlID: String, kind: ControlKind, slot: GridSlot, isIcon: Bool,
                    prefersFull: Bool = false) {
            self.controlID = controlID
            self.kind = kind
            self.slot = slot
            self.isIcon = isIcon
            self.prefersFull = prefersFull
        }
    }

    /// A piece of the column, top to bottom.
    public enum Block: Equatable, Sendable {
        /// App-style icons, four to a row, in order.
        case icons([String])
        /// A full-width card; `rows` (1...3) is its height class.
        case card(String, rows: Int)
        /// Two half-width cards side by side (the second may be missing); `rows` (1...2).
        case pair(String, String?, rows: Int)

        /// The first control's ID: stable while other blocks come and go, so a held key keeps
        /// its view (K7).
        public var id: String {
            switch self {
            case .icons(let ids): return ids.first ?? ""
            case .card(let id, _), .pair(let id, _, _): return id
            }
        }
    }

    /// Icons per row, like the iPhone Home Screen.
    public static let iconColumns = 4

    /// Reading order on the Mac's grid (row, then column). Runs of icons stay together; a card
    /// at least three columns wide, a one-column list three or more rows tall, or one that
    /// `prefersFull` takes the full width (at most three height rows); other cards and faders go
    /// two to a row (at most two height rows, the taller one sets the pair). Controls that share
    /// a slot (a smart stack, protocol.md 7.6 "Stack") are drawn once, by the first one.
    ///
    /// With `horizontalFaders` a fader is drawn as a full-width bar one row tall instead.
    public static func blocks(_ items: [Item], horizontalFaders: Bool = false) -> [Block] {
        let sorted = items.sorted {
            ($0.slot.row, $0.slot.col, $0.controlID) < ($1.slot.row, $1.slot.col, $1.controlID)
        }
        var seen = Set<GridSlot>()
        var blocks: [Block] = []
        var icons: [String] = []
        var half: (id: String, rows: Int)?

        func flushIcons() {
            if !icons.isEmpty { blocks.append(.icons(icons)) }
            icons = []
        }
        func flushHalf() {
            if let h = half { blocks.append(.pair(h.id, nil, rows: h.rows)) }
            half = nil
        }

        for item in sorted where seen.insert(item.slot).inserted {
            let w = max(item.slot.colSpan, 1), h = max(item.slot.rowSpan, 1)
            // A full-width card (a smart stack led by a plain key) is never an icon.
            if item.isIcon && item.kind == .key && !item.prefersFull {
                flushHalf()
                icons.append(item.controlID)
                continue
            }
            flushIcons()
            if item.kind == .fader && horizontalFaders {
                flushHalf()
                blocks.append(.card(item.controlID, rows: 1))
                continue
            }
            let full = item.kind != .fader && (item.prefersFull || w >= 3 || (w == 1 && h >= 3))
            if full {
                flushHalf()
                blocks.append(.card(item.controlID, rows: min(h, 3)))
            } else if let h0 = half {
                blocks.append(.pair(h0.id, item.controlID, rows: max(h0.rows, min(h, 2))))
                half = nil
            } else {
                half = (item.controlID, item.kind == .fader ? 2 : min(h, 2))
            }
        }
        flushIcons()
        flushHalf()
        return blocks
    }
}
