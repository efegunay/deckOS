import Foundation

// Editing pages and keys from the Mac's page editor (config.md "Page Editor"). The editor changes
// `config.json` the same way a hand edit would: every edit gives a new config that must pass
// `validate(grid:)` before it is saved, and the keys' actions stay on the Mac (K2). The remote
// still only receives positions and states (K1).

/// One change made in the page editor.
public enum PageEdit: Equatable, Sendable {
    /// Appends an empty page with a new ID made from the title.
    case addPage(title: String)
    /// Appends a ready-made page with a new ID.
    case addTemplate(PageTemplate)
    case removePage(pageID: String)
    case renamePage(pageID: String, title: String)
    /// Moves a page to `index` in the new order (0 = first page).
    case movePage(pageID: String, to: Int)
    /// Adds a key at a free place of the base layout; its ID is made from the title.
    case addKey(pageID: String, at: GridSlot, title: String, action: Action?)
    /// Replaces a key's title, action and "Confirm on Mac"; its place and ID stay.
    case updateKey(controlID: String, title: String?, action: Action?, confirmOnMac: Bool)
    case removeControl(controlID: String)
    /// `removeControl` removes a whole smart stack: a stack cannot be left with one key.
    /// Moves (and resizes) a control in the base layout (`nil`) or in one variant. Another
    /// control at the target swaps with it when they have the same size. A smart stack moves
    /// as one.
    case moveControl(controlID: String, variant: LayoutVariant?, to: GridSlot)
    /// Hides a control in one variant only (config.md "Layouts").
    case hideControl(controlID: String, variant: LayoutVariant)
    /// Starts the page's own layout for a variant from what the automatic placement gives.
    case customize(pageID: String, variant: LayoutVariant)
    /// Back to automatic for that variant.
    case resetLayout(pageID: String, variant: LayoutVariant)
}

public enum PageEditError: Error, Equatable, Sendable {
    case unknownPage
    case unknownControl
    /// A dynamic page has no keys or layouts of its own (protocol.md 7.5).
    case dynamicPage
    /// The last page cannot be removed.
    case lastPage
    case emptyTitle
    /// The place is outside the grid or taken by a control that cannot swap.
    case placeTaken
    /// A key of another page goes to this page: change those keys first.
    case pageInUse(by: String)
    /// The action is one the editor does not write (scripts, Claude replies; K4) or a value
    /// action on a key.
    case actionNotEditable
    /// The resulting config does not validate.
    case invalid(ConfigError)
}

extension PageEditError {
    /// Text for the editor's status line.
    public var message: String {
        switch self {
        case .unknownPage: return "That page is no longer in config.json."
        case .unknownControl: return "That key is no longer in config.json."
        case .dynamicPage: return "Apps, Audio and FL Mixer pages are made by deckOS and cannot be edited."
        case .lastPage: return "The last page cannot be removed."
        case .emptyTitle: return "Enter a title."
        case .placeTaken: return "That place is taken."
        case .pageInUse(let id): return "The key “\(id)” goes to this page. Change it first."
        case .actionNotEditable: return "This action is set in config.json only."
        case .invalid: return "This change would make config.json invalid."
        }
    }
}

extension Action {
    /// Actions the page editor writes. Scripts and Claude replies are written by hand only, so an
    /// import rule (K4) and their review on the Mac stay the one way they appear (security.md 5.16).
    public var isEditorWritable: Bool {
        switch self {
        case .shell, .appleScript, .claudeReply, .claudeTarget: return false
        default: return supportedControlKinds.contains(.key)
        }
    }
}

extension HostConfig {
    /// The config with `edit` applied and validated against `grid`, or the reason it is refused.
    public func applying(_ edit: PageEdit, grid: Grid) throws -> HostConfig {
        var copy = self
        try copy.apply(edit, grid: grid)
        do {
            try copy.validate(grid: grid)
        } catch let error as ConfigError {
            throw PageEditError.invalid(error)
        }
        return copy
    }

    private func pageIndex(_ id: String) throws -> Int {
        guard let i = pages.firstIndex(where: { $0.pageID == id }) else { throw PageEditError.unknownPage }
        return i
    }

    private func controlIndex(_ id: String) throws -> (page: Int, control: Int) {
        for (p, page) in pages.enumerated() {
            if let c = page.controls.firstIndex(where: { $0.controlID == id }) { return (p, c) }
        }
        throw PageEditError.unknownControl
    }

    /// A new ID from `title`: lowercase letters, digits and dashes, unique in `taken`.
    static func newID(_ title: String, prefix: String, taken: Set<String>) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789")
        var base = String(title.lowercased().map { allowed.contains($0) ? $0 : "-" })
            .split(separator: "-").joined(separator: "-")
        if base.isEmpty { base = prefix }
        base = String(base.prefix(32))
        while base.hasSuffix("-") { base.removeLast() }
        if base.isEmpty { base = prefix }
        var id = base, n = 2
        while taken.contains(id) || id.hasPrefix(DynamicLayout.reservedPrefix) {
            id = "\(base)-\(n)"
            n += 1
        }
        return id
    }

    private mutating func apply(_ edit: PageEdit, grid: Grid) throws {
        switch edit {
        case .addPage(let title):
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw PageEditError.emptyTitle }
            let id = Self.newID(title, prefix: "page", taken: Set(pages.map(\.pageID)))
            pages.append(PageConfig(pageID: id, title: title, controls: []))

        case .addTemplate(.flStudioMixer):
            let id = Self.newID("fl-mixer", prefix: "page", taken: Set(pages.map(\.pageID)))
            pages.append(PageConfig(pageID: id, title: FLStudioMixer.pageTitle, controls: [], dynamic: .flStudio))

        case .addTemplate(.abletonMixer):
            let id = Self.newID("ableton", prefix: "page", taken: Set(pages.map(\.pageID)))
            pages.append(PageConfig(pageID: id, title: AbletonLive.pageTitle, controls: [], dynamic: .ableton))

        case .addTemplate(.logicMixer):
            let id = Self.newID("logic", prefix: "page", taken: Set(pages.map(\.pageID)))
            pages.append(PageConfig(pageID: id, title: LogicPro.pageTitle, controls: [], dynamic: .logic))

        case .addTemplate(.finalCut):
            let id = Self.newID("final-cut", prefix: "page", taken: Set(pages.map(\.pageID)))
            pages.append(PageConfig(pageID: id, title: FinalCut.appName, controls: [], dynamic: .finalCut))

        case .addTemplate(.meeting):
            let id = Self.newID("meeting", prefix: "page", taken: Set(pages.map(\.pageID)))
            pages.append(PageConfig(pageID: id, title: MeetingText.page, controls: [], dynamic: .meeting))

        case .addTemplate(.codex):
            guard !hasCodexPage else { throw PageEditError.invalid(.duplicatePageID(CodexPage.pageID)) }
            let used = Set(pages.flatMap { $0.controls.map(\.controlID) })
            let page = CodexPage.page.withUniqueControlIDs(avoiding: used)
            pages.insert(page, at: insertionIndex(after: "claude"))

        case .addTemplate(.antigravity):
            guard !hasAntigravityPage else { throw PageEditError.invalid(.duplicatePageID(AntigravityPage.pageID)) }
            let used = Set(pages.flatMap { $0.controls.map(\.controlID) })
            let page = AntigravityPage.page.withUniqueControlIDs(avoiding: used)
            pages.insert(page, at: insertionIndex(after: CodexPage.pageID, fallback: "claude"))

        case .removePage(let id):
            let i = try pageIndex(id)
            guard pages.count > 1 else { throw PageEditError.lastPage }
            for page in pages where page.pageID != id {
                for c in page.controls {
                    if case .page(.go(let target))? = c.action, target == id {
                        throw PageEditError.pageInUse(by: c.title ?? c.controlID)
                    }
                }
            }
            pages.remove(at: i)
            // Rules for the removed page would be skipped; drop them with it.
            autoPages.removeAll { $0.page == id }

        case .renamePage(let id, let title):
            let i = try pageIndex(id)
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw PageEditError.emptyTitle }
            pages[i].title = title

        case .movePage(let id, let index):
            let i = try pageIndex(id)
            let page = pages.remove(at: i)
            pages.insert(page, at: min(max(index, 0), pages.count))

        case .addKey(let pageID, let slot, let title, let action):
            let p = try pageIndex(pageID)
            guard pages[p].dynamic == nil else { throw PageEditError.dynamicPage }
            if let action, !action.isEditorWritable { throw PageEditError.actionNotEditable }
            guard slot.fits(in: grid), free(slot, in: pages[p].controls, except: []) else {
                throw PageEditError.placeTaken
            }
            let taken = Set(pages.flatMap { $0.controls.map(\.controlID) })
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let id = Self.newID(trimmed, prefix: "key", taken: taken)
            pages[p].controls.append(ControlConfig(controlID: id, kind: .key, col: slot.col, row: slot.row,
                                                   colSpan: slot.colSpan, rowSpan: slot.rowSpan,
                                                   title: trimmed.isEmpty ? nil : trimmed, action: action))

        case .updateKey(let id, let title, let action, let confirm):
            let (p, c) = try controlIndex(id)
            var control = pages[p].controls[c]
            guard control.kind == .key else { throw PageEditError.actionNotEditable }
            // A script or Claude reply already in the file may keep its action untouched.
            if let action, action != control.action, !action.isEditorWritable {
                throw PageEditError.actionNotEditable
            }
            let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
            control.title = (trimmed?.isEmpty ?? true) ? nil : trimmed
            // A script an import turned off (K4) that is replaced by a writable action runs again.
            if action != control.action, action?.isEditorWritable ?? true { control.enabled = true }
            control.action = action
            control.confirmOnMac = confirm
            pages[p].controls[c] = control

        case .removeControl(let id):
            let (p, c) = try controlIndex(id)
            let control = pages[p].controls[c]
            let group = control.stack.map { s in Set(pages[p].controls.filter { $0.stack == s }.map(\.controlID)) }
                ?? [id]
            pages[p].controls.removeAll { group.contains($0.controlID) }
            for v in LayoutVariant.allCases { for g in group { pages[p].layouts[v]?[g] = nil } }

        case .moveControl(let id, let variant, let target):
            let (p, c) = try controlIndex(id)
            let control = pages[p].controls[c]
            let group = control.stack.map { s in pages[p].controls.filter { $0.stack == s }.map(\.controlID) }
                ?? [id]
            if let variant {
                try moveInVariant(page: p, ids: group, variant: variant, to: target)
            } else {
                try moveInBase(page: p, ids: group, to: target, grid: grid)
            }

        case .hideControl(let id, let variant):
            let (p, c) = try controlIndex(id)
            let control = pages[p].controls[c]
            try customizeIfNeeded(page: p, variant: variant)
            let group = control.stack.map { s in pages[p].controls.filter { $0.stack == s }.map(\.controlID) }
                ?? [id]
            for g in group { pages[p].layouts[variant]?[g] = .hidden }

        case .customize(let pageID, let variant):
            let p = try pageIndex(pageID)
            try customizeIfNeeded(page: p, variant: variant)

        case .resetLayout(let pageID, let variant):
            let p = try pageIndex(pageID)
            pages[p].layouts[variant] = nil
        }
    }

    private mutating func customizeIfNeeded(page p: Int, variant: LayoutVariant) throws {
        guard pages[p].dynamic == nil else { throw PageEditError.dynamicPage }
        guard pages[p].layouts[variant] == nil else { return }
        pages[p].layouts[variant] = [:]
        // Freeze what the automatic placement gives, so later base edits do not move them.
        pages[p].layouts[variant] = pages[p].resolvedLayout(variant) ?? [:]
    }

    private func overlaps(_ a: GridSlot, _ b: GridSlot) -> Bool {
        a.col < b.col + b.colSpan && b.col < a.col + a.colSpan
            && a.row < b.row + b.rowSpan && b.row < a.row + a.rowSpan
    }

    private func free(_ s: GridSlot, in controls: [ControlConfig], except: Set<String>) -> Bool {
        !controls.contains { !except.contains($0.controlID) && overlaps(s, $0.slot) }
    }

    /// Controls (by stack, as one unit) whose place overlaps `target`, outside `ids`.
    private func blockers(_ target: GridSlot, _ places: [String: GridSlot], except ids: [String],
                          stackOf: (String) -> String?) -> [[String]] {
        var units: [String: [String]] = [:]
        for (id, s) in places where !ids.contains(id) && overlaps(target, s) {
            units[stackOf(id) ?? id, default: []].append(id)
        }
        return Array(units.values)
    }

    private mutating func moveInBase(page p: Int, ids: [String], to target: GridSlot, grid: Grid) throws {
        guard target.fits(in: grid) else { throw PageEditError.placeTaken }
        let controls = pages[p].controls
        let from = controls.first { $0.controlID == ids[0] }!.slot
        let places = Dictionary(controls.map { ($0.controlID, $0.slot) }, uniquingKeysWith: { a, _ in a })
        let stackOf = { (id: String) in controls.first { $0.controlID == id }?.stack.map { "stack:" + $0 } }
        let hit = blockers(target, places, except: ids, stackOf: stackOf)
        var swap: [String] = []
        if !hit.isEmpty {
            // One unit exactly at the target and the same size: swap the two places.
            guard hit.count == 1, hit[0].allSatisfy({ places[$0] == target }),
                  target.colSpan == from.colSpan, target.rowSpan == from.rowSpan else {
                throw PageEditError.placeTaken
            }
            swap = hit[0]
        }
        for i in pages[p].controls.indices {
            let id = pages[p].controls[i].controlID
            if ids.contains(id) { pages[p].controls[i].slot = target }
            if swap.contains(id) { pages[p].controls[i].slot = from }
        }
    }

    private mutating func moveInVariant(page p: Int, ids: [String], variant: LayoutVariant,
                                        to target: GridSlot) throws {
        guard target.fits(in: variant.grid) else { throw PageEditError.placeTaken }
        try customizeIfNeeded(page: p, variant: variant)
        // Resolved places: controls added after customizing have a shown place but no entry.
        let layout = pages[p].resolvedLayout(variant) ?? [:]
        var places: [String: GridSlot] = [:]
        for (id, slot) in layout { if case .at(let s) = slot { places[id] = s } }
        let controls = pages[p].controls
        let stackOf = { (id: String) in controls.first { $0.controlID == id }?.stack.map { "stack:" + $0 } }
        let from = places[ids[0]]
        let hit = blockers(target, places, except: ids, stackOf: stackOf)
        var swap: [String] = []
        if !hit.isEmpty {
            // Swap only with a same-size unit exactly there, and only if this one had a place.
            guard let from, hit.count == 1, hit[0].allSatisfy({ places[$0] == target }),
                  target.colSpan == from.colSpan, target.rowSpan == from.rowSpan else {
                throw PageEditError.placeTaken
            }
            swap = hit[0]
        }
        for id in ids { pages[p].layouts[variant]?[id] = .at(target) }
        if let from { for id in swap { pages[p].layouts[variant]?[id] = .at(from) } }
    }
}

extension ControlConfig {
    /// The control's place in the base (iPad landscape) layout.
    public var slot: GridSlot {
        get { GridSlot(col: col, row: row, colSpan: colSpan, rowSpan: rowSpan) }
        set {
            col = newValue.col
            row = newValue.row
            colSpan = newValue.colSpan
            rowSpan = newValue.rowSpan
        }
    }
}
