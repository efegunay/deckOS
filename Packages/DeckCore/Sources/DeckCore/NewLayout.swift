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
    /// Titles (or IDs) of the user's controls that did not fit or are not keys (faders, page keys).
    public var droppedControls: [String]
    /// Automatic page rules removed because their page is gone.
    public var removedRules: Int
}

extension HostConfig {
    /// Page IDs the default owns, plus the Mac page (`durum`) earlier defaults had.
    static let newLayoutReplacedPageIDs: Set<String> = ["ana", "claude", "durum", "muzik", "main", "apps",
                                                       "audio", CodexPage.pageID]
    static let deckPageID = "main"

    /// This config moved to today's default pages, or nil when the result would not validate.
    public func usingNewLayout(grid: Grid) -> NewLayoutResult? {
        let hasCodex = pages.contains { $0.pageID == CodexPage.pageID } || hasCodexTile
        var result = Self.defaultConfig.pagesWithCodex(hasCodex)
        let defaultKinds = Set(result.compactMap(\.dynamic))
        let kept = pages.filter {
            !Self.newLayoutReplacedPageIDs.contains($0.pageID) && $0.dynamic.map { !defaultKinds.contains($0) } ?? true
        }
        let defaultControls = result.flatMap(\.controls)
        let defaultActions = defaultControls.compactMap(\.action)
        // Controls of earlier defaults the new one leaves out on purpose (Music's volume fader).
        let oldDefaults = Self.layoutV3Config.pages.flatMap(\.controls)
        var usedIDs = Set(defaultControls.map(\.controlID) + kept.flatMap(\.controls).map(\.controlID))

        // The user's own keys on replaced pages, in page order: a key with an action that is not a
        // page key and not already on a default page.
        var moving: [ControlConfig] = []
        var dropped: [String] = []
        for page in pages where Self.newLayoutReplacedPageIDs.contains(page.pageID) && page.dynamic == nil {
            for control in page.controls where control.show == nil {
                guard let action = control.action, !defaultActions.contains(action),
                      !oldDefaults.contains(where: { $0.controlID == control.controlID && $0.action == action })
                else { continue }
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

        var copy = self
        copy.pages = result + kept
        let ids = Set(copy.pages.map(\.pageID))
        copy.autoPages = autoPages.filter { ids.contains($0.page) }
        copy.layoutVersion = Self.currentLayoutVersion
        guard (try? copy.validate(grid: grid)) != nil else { return nil }
        return NewLayoutResult(config: copy, movedKeys: moved, droppedControls: dropped,
                               removedRules: autoPages.count - copy.autoPages.count)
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
