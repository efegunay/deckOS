import Foundation

// "Use New Layout…" in DeckHost's Settings (config.md "Use New Layout"): moves an edited
// config.json to today's default pages (the remote's Home, AI, Audio and Deck tabs). DeckHost backs
// the file up first and asks before saving. The default's pages replace the pages with the same IDs
// and the old Mac page; keys the user added to those pages move to free cells on the Deck page;
// every other page, the settings and the rules to pages that still exist stay. Only pages and
// automatic page rules change, never a setting (security.md K2, K4: no script or setting is added).

/// What "Use New Layout…" would do.
public struct NewLayoutResult: Equatable, Sendable {
    /// The config to save.
    public var config: HostConfig
    /// Titles (or IDs) of keys moved to the Deck page.
    public var movedKeys: [String]
    /// Titles (or IDs) of the user's controls that were not moved: keys that did not fit, faders,
    /// tiles and page keys on replaced pages, and page keys on kept pages to removed pages.
    public var droppedControls: [String]
    /// Titles of the user's pages removed: a second Apps or Audio page (only one of each may exist).
    public var removedPages: [String]
    /// Automatic page rules removed because their page is gone.
    public var removedRules: Int
}

extension HostConfig {
    /// Page IDs the default owns, plus the Mac page (`durum`) earlier defaults had.
    static let newLayoutReplacedPageIDs: Set<String> = ["ana", "claude", "durum", "muzik", "main", "apps",
                                                       "audio", CodexPage.pageID, AntigravityPage.pageID]
    static let deckPageID = "main"

    /// This config moved to today's default pages. Throws the validation error when the result
    /// would not be valid (for example one of the user's pages uses a default control ID).
    public func usingNewLayout(grid: Grid) throws -> NewLayoutResult {
        let hasCodex = pages.contains { $0.pageID == CodexPage.pageID } || hasCodexTile
        let hasAntigravity = pages.contains { $0.pageID == AntigravityPage.pageID } || hasAntigravityTile
        var result = Self.defaultConfig.pagesWithCodex(hasCodex, antigravity: hasAntigravity)
        let defaultKinds = Set(result.compactMap(\.dynamic))
        let others = pages.filter { !Self.newLayoutReplacedPageIDs.contains($0.pageID) }
        var kept = others.filter { $0.dynamic.map { !defaultKinds.contains($0) } ?? true }
        let removedPages = others.filter { $0.dynamic.map(defaultKinds.contains) ?? false }.map(\.title)
        let defaultControls = result.flatMap(\.controls)
        let defaultActions = defaultControls.compactMap(\.action)
        // Controls of today's or earlier defaults (tiles, Music's old volume fader): not the user's.
        let oldDefaults = Self.layoutV3Config.pages.flatMap(\.controls) + defaultControls
            + CodexPage.pageV3.controls + CodexPage.page.controls + AntigravityPage.pageV1.controls
            + AntigravityPage.page.controls
        var usedIDs = Set(defaultControls.map(\.controlID) + kept.flatMap(\.controls).map(\.controlID))

        // The user's own keys on replaced pages, in page order: a key with an action that is not a
        // page key and not already on a default page.
        var moving: [ControlConfig] = []
        var dropped: [String] = []
        for page in pages where Self.newLayoutReplacedPageIDs.contains(page.pageID) && page.dynamic == nil {
            for control in page.controls {
                // A control of a default goes without a note.
                let oldDefault = oldDefaults.contains {
                    $0.controlID == control.controlID && $0.action == control.action && $0.show == control.show
                }
                if oldDefault { continue }
                if control.show != nil { dropped.append(Self.name(control)); continue }
                guard let action = control.action else { dropped.append(Self.name(control)); continue }
                if defaultActions.contains(action) { continue }
                if case .page = action { dropped.append(Self.name(control)); continue }
                guard control.kind == .key else { dropped.append(Self.name(control)); continue }
                moving.append(control)
            }
        }

        // Free one-cell places on the Deck page, row by row.
        var moved: [String] = []
        if let deck = result.firstIndex(where: { $0.pageID == Self.deckPageID }) {
            var taken = Set<Int>()
            for c in result[deck].controls {
                for r in c.row ..< c.row + c.rowSpan {
                    for col in c.col ..< c.col + c.colSpan { taken.insert(r * grid.columns + col) }
                }
            }
            var free = (0 ..< grid.columns * grid.rows).filter { !taken.contains($0) }.makeIterator()
            for control in moving {
                guard let cell = free.next() else { dropped.append(Self.name(control)); continue }
                var key = control
                key.col = cell % grid.columns
                key.row = cell / grid.columns
                key.colSpan = 1
                key.rowSpan = 1
                key.stack = nil
                key.controlID = Self.uniqueID(control.controlID, &usedIDs)
                result[deck].controls.append(key)
                moved.append(Self.name(control))
            }
        } else {
            dropped += moving.map(Self.name)
        }

        // Page keys on kept pages to a page that is gone are removed (with their layout slots).
        let ids = Set((result + kept).map(\.pageID))
        for i in kept.indices {
            let gone = kept[i].controls.filter {
                if case .page(.go(let target))? = $0.action { return !ids.contains(target) }
                return false
            }
            guard !gone.isEmpty else { continue }
            dropped += gone.map(Self.name)
            let goneIDs = Set(gone.map(\.controlID))
            kept[i].controls.removeAll { goneIDs.contains($0.controlID) }
            for v in kept[i].layouts.keys { kept[i].layouts[v] = kept[i].layouts[v]?.filter { !goneIDs.contains($0.key) } }
        }

        var copy = self
        copy.pages = result + kept
        copy.autoPages = autoPages.filter { ids.contains($0.page) }
        copy.layoutVersion = Self.currentLayoutVersion
        try copy.validate(grid: grid)
        return NewLayoutResult(config: copy, movedKeys: moved, droppedControls: dropped,
                               removedPages: removedPages, removedRules: autoPages.count - copy.autoPages.count)
    }

    private static func name(_ control: ControlConfig) -> String {
        control.title.flatMap { $0.isEmpty ? nil : $0 } ?? control.controlID
    }

    /// `id`, or `id2`, `id3`… when another control already has it.
    private static func uniqueID(_ id: String, _ used: inout Set<String>) -> String {
        var candidate = id
        var n = 2
        while used.contains(candidate) {
            candidate = "\(id)\(n)"
            n += 1
        }
        used.insert(candidate)
        return candidate
    }
}
