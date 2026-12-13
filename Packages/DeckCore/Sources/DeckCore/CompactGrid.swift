import Foundation

/// A control's cells in a grid: top-left column and row, and how many it covers.
public struct GridSlot: Codable, Equatable, Hashable, Sendable {
    public var col: Int
    public var row: Int
    public var colSpan: Int
    public var rowSpan: Int

    public init(col: Int, row: Int, colSpan: Int = 1, rowSpan: Int = 1) {
        self.col = col
        self.row = row
        self.colSpan = colSpan
        self.rowSpan = rowSpan
    }

    /// Inside `grid`. Subtraction: a huge value in a file must not overflow.
    func fits(in grid: Grid) -> Bool {
        col >= 0 && row >= 0 && colSpan >= 1 && rowSpan >= 1
            && colSpan <= grid.columns && rowSpan <= grid.rows
            && col <= grid.columns - colSpan && row <= grid.rows - rowSpan
    }
}

/// Redraws a page for a narrow screen (iPhone in portrait). The Mac's layout stays as it is; only
/// where the remote draws each control changes, so every touch still names the same control and
/// nothing new reaches the Mac (protocol.md 7.1 "Compact remotes", security.md K1).
public enum CompactGrid {
    /// One control as the Mac placed it.
    public struct Item: Equatable, Sendable {
        public var controlID: String
        public var kind: ControlKind
        public var slot: GridSlot

        public init(controlID: String, kind: ControlKind, slot: GridSlot) {
            self.controlID = controlID
            self.kind = kind
            self.slot = slot
        }

        public init(_ control: ControlLayout) {
            self.init(controlID: control.controlID, kind: control.kind,
                      slot: GridSlot(col: control.col, row: control.row,
                                     colSpan: control.colSpan, rowSpan: control.rowSpan))
        }
    }

    /// Where each control goes, and the size of the new grid.
    public struct Result: Equatable, Sendable {
        public var slots: [String: GridSlot]
        public var columns: Int
        public var rows: Int
    }

    /// The narrow screen's column count: four, like the iPhone Home Screen.
    public static let defaultColumns = 4
    /// Upper bound on the rows searched for a free place; a page holds few controls, and the
    /// bound keeps a broken layout from looping for long.
    static let maxRows = 256

    /// Places the controls in reading order (the Mac's row, then column) into `columns` columns,
    /// each at the first free place that fits, top to bottom, so a small key can fill the gap
    /// beside a wide card. Controls that share a slot (a smart stack, protocol.md 7.6 "Stack")
    /// keep sharing one. Sizes:
    /// - a control at least `columns - 1` wide takes the full width (cards, lists);
    /// - a key or tile one column wide and three or more rows tall (a list) becomes full width
    ///   and two rows tall, so its rows stay readable;
    /// - a fader keeps its height and width (capped to the width);
    /// - everything else keeps its size, capped to the width.
    public static func reflow(_ items: [Item], columns: Int = defaultColumns) -> Result {
        let columns = max(columns, 1)
        // Reading order on the Mac's grid; ids break ties so the result does not depend on input order.
        let sorted = items.sorted {
            ($0.slot.row, $0.slot.col, $0.controlID) < ($1.slot.row, $1.slot.col, $1.controlID)
        }
        var placed: [GridSlot: GridSlot] = [:]
        var slots: [String: GridSlot] = [:]
        var used = Set<Cell>()
        var rows = 0
        for item in sorted {
            if let shared = placed[item.slot] {
                slots[item.controlID] = shared
                continue
            }
            let (w, h) = size(item, columns: columns)
            guard let at = firstFree(w: w, h: h, columns: columns, used: used) else { continue }
            for r in at.row ..< at.row + h {
                for c in at.col ..< at.col + w { used.insert(Cell(col: c, row: r)) }
            }
            let slot = GridSlot(col: at.col, row: at.row, colSpan: w, rowSpan: h)
            placed[item.slot] = slot
            slots[item.controlID] = slot
            rows = max(rows, at.row + h)
        }
        return Result(slots: slots, columns: columns, rows: rows)
    }

    /// The control's width and height on the narrow grid (rules above).
    static func size(_ item: Item, columns: Int) -> (Int, Int) {
        let w = max(item.slot.colSpan, 1), h = min(max(item.slot.rowSpan, 1), maxRows)
        if item.kind == .fader { return (min(w, columns), h) }
        // Fewer than three columns: plain capping, "almost full" would mean every control.
        if columns >= 3 && w >= columns - 1 { return (columns, h) }
        if columns >= 3 && w == 1 && h >= 3 { return (columns, 2) }
        return (min(w, columns), h)
    }

    private struct Cell: Hashable {
        let col: Int
        let row: Int
    }

    private static func firstFree(w: Int, h: Int, columns: Int, used: Set<Cell>) -> Cell? {
        for row in 0 ..< maxRows {
            for col in 0 ... (columns - w) {
                var free = true
                check: for r in row ..< row + h {
                    for c in col ..< col + w where used.contains(Cell(col: c, row: r)) {
                        free = false
                        break check
                    }
                }
                if free { return Cell(col: col, row: row) }
            }
        }
        return nil
    }
}
