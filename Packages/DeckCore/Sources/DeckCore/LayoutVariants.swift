import Foundation

// Per-device, per-orientation layouts of a page (config.md "Layouts", protocol.md 7.1 "Layout
// variants"). A page's `col`/`row` are the iPad landscape layout, the base. A page may also give its
// own layout for iPad portrait, iPhone portrait and iPhone landscape; a variant it leaves out is drawn
// automatically by the remote, as before. Only where a control is drawn changes: touches still name
// the same controls, and a control hidden in one layout is hidden from view only, not from input
// (security.md K1).

/// A layout other than the base (iPad landscape).
public enum LayoutVariant: String, Codable, CaseIterable, Hashable, Sendable, CodingKeyRepresentable {
    case padPortrait, phonePortrait, phoneLandscape

    /// The variant's fixed grid. iPhone portrait is a Home Screen: four columns.
    public var grid: Grid {
        switch self {
        case .padPortrait: return Grid(columns: 3, rows: 5)
        case .phonePortrait: return Grid(columns: 4, rows: 6)
        case .phoneLandscape: return Grid(columns: 5, rows: 3)
        }
    }
}

/// Where a control goes in one variant, or that the variant does not show it.
public enum VariantSlot: Codable, Equatable, Hashable, Sendable {
    case at(GridSlot)
    case hidden

    private enum CodingKeys: String, CodingKey { case col, row, colSpan, rowSpan, hidden }

    /// `{"col":0,"row":1,"colSpan":2,"rowSpan":1}` (spans default to 1) or `{"hidden":true}`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if try c.decodeIfPresent(Bool.self, forKey: .hidden) == true {
            guard !c.contains(.col), !c.contains(.row), !c.contains(.colSpan), !c.contains(.rowSpan) else {
                throw DecodingError.dataCorruptedError(forKey: .hidden, in: c,
                                                       debugDescription: "hidden slot with a position")
            }
            self = .hidden
            return
        }
        self = .at(GridSlot(col: try c.decode(Int.self, forKey: .col), row: try c.decode(Int.self, forKey: .row),
                            colSpan: try c.decodeIfPresent(Int.self, forKey: .colSpan) ?? 1,
                            rowSpan: try c.decodeIfPresent(Int.self, forKey: .rowSpan) ?? 1))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .hidden:
            try c.encode(true, forKey: .hidden)
        case .at(let s):
            try c.encode(s.col, forKey: .col)
            try c.encode(s.row, forKey: .row)
            if s.colSpan != 1 { try c.encode(s.colSpan, forKey: .colSpan) }
            if s.rowSpan != 1 { try c.encode(s.rowSpan, forKey: .rowSpan) }
        }
    }
}

extension PageConfig {
    /// The controls as sent to remotes, with each customized variant resolved (protocol.md 7.1).
    var controlLayouts: [ControlLayout] {
        let resolved = LayoutVariant.allCases.compactMap { v in resolvedLayout(v).map { (v, $0) } }
        return controls.map { control in
            var layout = control.layout
            var variants: [String: VariantSlot] = [:]
            for (v, slots) in resolved { variants[v.rawValue] = slots[control.controlID] }
            layout.variants = variants.isEmpty ? nil : variants
            return layout
        }
    }

    /// Every control's place in `variant`, or nil when the page leaves the variant automatic.
    /// Controls the variant does not name (added later, or by hand) go to the first free place in
    /// the base layout's reading order, keeping their base size capped to the variant grid; with no
    /// room left they are hidden. Members of a smart stack move as one.
    /// Call it only on a page of a config that passed `validate(grid:)`.
    public func resolvedLayout(_ variant: LayoutVariant) -> [String: VariantSlot]? {
        guard let given = layouts[variant] else { return nil }
        let grid = variant.grid
        var result: [String: VariantSlot] = [:]
        var used = Set<GridCell>()
        func mark(_ s: GridSlot) {
            for r in s.row ..< s.row + s.rowSpan { for c in s.col ..< s.col + s.colSpan {
                used.insert(GridCell(col: c, row: r))
            } }
        }
        for control in controls {
            guard let slot = given[control.controlID] else { continue }
            result[control.controlID] = slot
            if case .at(let s) = slot { mark(s) }
        }
        let missing = controls.filter { given[$0.controlID] == nil }.sorted {
            ($0.row, $0.col, $0.controlID) < ($1.row, $1.col, $1.controlID)
        }
        var stackSlots: [String: VariantSlot] = [:]
        for control in missing {
            if let stack = control.stack, let shared = stackSlots[stack] {
                result[control.controlID] = shared
                continue
            }
            let w = min(max(control.colSpan, 1), grid.columns), h = min(max(control.rowSpan, 1), grid.rows)
            var slot = VariantSlot.hidden
            search: for r in 0 ... max(grid.rows - h, 0) {
                for c in 0 ... max(grid.columns - w, 0) {
                    let s = GridSlot(col: c, row: r, colSpan: w, rowSpan: h)
                    if s.cells.allSatisfy({ !used.contains($0) }) {
                        slot = .at(s)
                        mark(s)
                        break search
                    }
                }
            }
            result[control.controlID] = slot
            if let stack = control.stack { stackSlots[stack] = slot }
        }
        return result
    }

    /// The rules of config.md "Layouts": known controls only, inside the variant grid, no
    /// overlap except within a smart stack, and a stack's members all at the same place.
    func validateLayouts() throws {
        guard !layouts.isEmpty else { return }
        guard dynamic == nil else { throw ConfigError.invalidLayout(pageID: pageID, controlID: nil) }
        let byID = Dictionary(controls.map { ($0.controlID, $0) }, uniquingKeysWith: { a, _ in a })
        for variant in LayoutVariant.allCases {
            guard let given = layouts[variant] else { continue }
            let grid = variant.grid
            var owner: [GridCell: CellOwner] = [:]
            for (id, slot) in given.sorted(by: { $0.key < $1.key }) {
                guard let control = byID[id] else { throw ConfigError.invalidLayout(pageID: pageID, controlID: id) }
                if let stack = control.stack {
                    let members = controls.filter { $0.stack == stack }
                    guard members.allSatisfy({ given[$0.controlID] == slot }) else {
                        throw ConfigError.invalidLayout(pageID: pageID, controlID: id)
                    }
                }
                guard case .at(let s) = slot else { continue }
                // Subtraction: a huge value in the file must not overflow.
                guard s.col >= 0, s.row >= 0, s.colSpan >= 1, s.rowSpan >= 1,
                      s.colSpan <= grid.columns, s.rowSpan <= grid.rows,
                      s.col <= grid.columns - s.colSpan, s.row <= grid.rows - s.rowSpan else {
                    throw ConfigError.invalidLayout(pageID: pageID, controlID: id)
                }
                let who = control.stack.map(CellOwner.stack) ?? .control(id)
                for cell in s.cells {
                    if let other = owner[cell], other != who {
                        throw ConfigError.invalidLayout(pageID: pageID, controlID: id)
                    }
                    owner[cell] = who
                }
            }
        }
    }
}

/// Who holds a cell: tagged so a control ID can never equal a stack name.
private enum CellOwner: Hashable {
    case stack(String)
    case control(String)
}

struct GridCell: Hashable {
    var col: Int
    var row: Int
}

extension GridSlot {
    var cells: [GridCell] {
        guard colSpan > 0, rowSpan > 0 else { return [] }
        return (row ..< row + rowSpan).flatMap { r in (col ..< col + colSpan).map { GridCell(col: $0, row: r) } }
    }
}

extension PageLayout {
    /// The page's own layout for `variant` as the host sent it: each visible control and its
    /// place, or nil when the host sent none and the remote draws the page automatically
    /// (protocol.md 7.1 "Layout variants"). Hidden controls, and places outside the variant's
    /// grid, are left out.
    public func slots(in variant: LayoutVariant) -> [String: GridSlot]? {
        let grid = variant.grid
        var listed = false
        var slots: [String: GridSlot] = [:]
        for control in controls {
            guard let slot = control.slot(in: variant) else { continue }
            listed = true
            guard case .at(let s) = slot, s.col >= 0, s.row >= 0, s.colSpan >= 1, s.rowSpan >= 1,
                  s.colSpan <= grid.columns, s.rowSpan <= grid.rows,
                  s.col <= grid.columns - s.colSpan, s.row <= grid.rows - s.rowSpan else { continue }
            slots[control.controlID] = s
        }
        return listed ? slots : nil
    }
}

extension LayoutVariant {
    /// Which layout a remote draws: an iPhone by orientation; an iPad in portrait (taller than
    /// wide) uses `padPortrait`; an iPad in landscape draws the base layout (nil).
    public static func current(isPhone: Bool, portrait: Bool) -> LayoutVariant? {
        if isPhone { return portrait ? .phonePortrait : .phoneLandscape }
        return portrait ? .padPortrait : nil
    }
}

extension ControlLayout {
    /// Where this control goes in `variant`, if the host sent a layout for it (protocol.md 7.1
    /// "Layout variants"); nil: draw the variant automatically.
    public func slot(in variant: LayoutVariant) -> VariantSlot? {
        variants?[variant.rawValue]
    }
}
