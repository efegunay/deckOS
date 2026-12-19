import Foundation

// The Codex page (config.md "Codex page", security.md 5.15): laid out like the Claude page. DeckHost
// adds it once to config.json when it finds the Codex CLI; a page the user deletes afterwards is not
// added again (the host remembers that it offered it). Only adds: nothing else in the file changes.

public enum CodexPage {
    public static let pageID = "codex"

    private static func at(_ col: Int, _ row: Int, _ colSpan: Int = 1, _ rowSpan: Int = 1) -> VariantSlot {
        .at(GridSlot(col: col, row: row, colSpan: colSpan, rowSpan: rowSpan))
    }

    /// Rings 2x2, sessions 3x2 and today 5x1 on the 5x3 base grid (iPad and iPhone landscape),
    /// with the Claude page's iPad portrait (3x5) and iPhone portrait (4x6) layouts. Since layout
    /// version 4 without the tokens-per-minute tile (`pageV3`).
    public static var page: PageConfig {
        PageConfig(pageID: pageID, title: "Codex", controls: [
            tile("codexHalkalar", 0, 0, .codexRings, 2, 2),
            tile("codexOturumlar", 2, 0, .codexSessionList, 3, 2),
            tile("codexBugun", 0, 2, .codexToday, 5),
        ], layouts: [
            .padPortrait: [
                "codexHalkalar": at(0, 0, 3, 2), "codexOturumlar": at(0, 2, 3, 2), "codexBugun": at(0, 4, 3, 1),
            ],
            .phonePortrait: [
                "codexHalkalar": at(0, 0, 4, 2), "codexOturumlar": at(0, 2, 4, 3), "codexBugun": at(0, 5, 4, 1),
            ],
        ])
    }

    /// The page DeckHost added before layout version 4, with tokens per minute. One still exactly
    /// like this is replaced by `page` with the rest of an untouched default (LayoutMigration.swift).
    static var pageV3: PageConfig {
        PageConfig(pageID: pageID, title: "Codex", controls: [
            tile("codexHalkalar", 0, 0, .codexRings, 2, 2),
            tile("codexOturumlar", 2, 0, .codexSessionList, 3, 2),
            tile("codexToken", 0, 2, .codexTokenRate, 3),
            tile("codexBugun", 3, 2, .codexToday, 2),
        ], layouts: [
            .padPortrait: [
                "codexHalkalar": at(0, 0, 3, 2), "codexOturumlar": at(0, 2, 3, 1),
                "codexToken": at(0, 3, 3, 1), "codexBugun": at(0, 4, 3, 1),
            ],
            .phonePortrait: [
                "codexHalkalar": at(0, 0, 4, 2), "codexToken": at(0, 2, 2, 2),
                "codexBugun": at(2, 2, 2, 2), "codexOturumlar": at(0, 4, 4, 2),
            ],
        ])
    }

    private static func tile(_ id: String, _ col: Int, _ row: Int, _ show: DashboardSource, _ cs: Int = 1,
                             _ rs: Int = 1) -> ControlConfig {
        ControlConfig(controlID: id, kind: .key, col: col, row: row, colSpan: cs, rowSpan: rs, show: show)
    }
}

extension PageConfig {
    /// Returns a copy whose control IDs do not collide with `used`, updating `layouts` keys to match.
    func withUniqueControlIDs(avoiding used: Set<String>) -> PageConfig {
        var taken = used
        var renamed: [String: String] = [:]
        var copy = self
        for i in copy.controls.indices {
            let original = copy.controls[i].controlID
            var candidate = original
            var n = 2
            while taken.contains(candidate) {
                candidate = "\(original)\(n)"
                n += 1
            }
            taken.insert(candidate)
            if candidate != original {
                copy.controls[i].controlID = candidate
                renamed[original] = candidate
            }
        }
        guard !renamed.isEmpty else { return copy }
        for (variant, slots) in copy.layouts {
            var next: [String: VariantSlot] = [:]
            for (id, slot) in slots {
                next[renamed[id] ?? id] = slot
            }
            copy.layouts[variant] = next
        }
        return copy
    }
}

extension HostConfig {
    /// True when the configuration already has a `codex` page.
    public var hasCodexPage: Bool {
        pages.contains { $0.pageID == CodexPage.pageID }
    }

    /// True when a page shows any Codex tile (the user already has Codex on the iPad).
    public var hasCodexTile: Bool { hasTile("codex.") }

    /// True when a dedicated Codex page or non-Home page with a Codex tile already exists.
    /// Summary tiles on Home (`ana`) do not block adding the Codex page under the AI tab.
    public var hasDedicatedCodexPage: Bool { hasCodexPage || hasTile("codex.", offHome: true) }

    /// True when a page (with `offHome`: a page other than Home, `ana`) shows a tile whose source
    /// starts with `prefix` ("codex.", "antigravity.").
    func hasTile(_ prefix: String, offHome: Bool = false) -> Bool {
        pages.contains { page in
            (!offHome || page.pageID != DashboardLayouts.dockPage)
                && page.controls.contains { $0.show?.rawValue.hasPrefix(prefix) == true }
        }
    }

    /// Index after `afterPageID` (or `fallbackPageID`, or the last non-dynamic page).
    func insertionIndex(after afterPageID: String, fallback fallbackPageID: String? = nil) -> Int {
        if let idx = pages.firstIndex(where: { $0.pageID == afterPageID && $0.dynamic == nil }) {
            return idx + 1
        }
        if let fallbackPageID,
           let idx = pages.firstIndex(where: { $0.pageID == fallbackPageID && $0.dynamic == nil }) {
            return idx + 1
        }
        return pages.lastIndex { $0.dynamic == nil }.map { $0 + 1 } ?? pages.count
    }

    /// The config with the Codex page added right after the Claude page (or after the last page
    /// that is not dynamic), or nil when it should not be added: a Codex tile already exists, the
    /// page ID or one of its control IDs is taken, or the result would not validate.
    public func addingCodexPage(grid: Grid) -> HostConfig? {
        adding(CodexPage.page, tiles: "codex.", at: insertionIndex(after: "claude"), grid: grid)
    }

    /// Adds the Codex page right after Claude unless a dedicated Codex page already exists.
    /// Summary Codex tiles on Home do not block this, and colliding control IDs are deduplicated.
    public func ensuringCodexPage(grid: Grid) -> HostConfig? {
        ensuring(CodexPage.page, tiles: "codex.", at: insertionIndex(after: "claude"), grid: grid)
    }

    /// `page` inserted at `index`, or nil when a tile with the `tiles` prefix already exists, the
    /// page ID or one of its control IDs is taken, or the result would not validate.
    func adding(_ page: PageConfig, tiles: String, at index: Int, grid: Grid) -> HostConfig? {
        let ids = Set(page.controls.map(\.controlID))
        guard !hasTile(tiles), !pages.contains(where: { $0.pageID == page.pageID }),
              !pages.contains(where: { $0.controls.contains { ids.contains($0.controlID) } }) else { return nil }
        return inserting(page, at: index, grid: grid)
    }

    /// `page` inserted at `index` with colliding control IDs renamed, or nil when the page or a
    /// page other than Home with such a tile already exists, or the result would not validate.
    func ensuring(_ page: PageConfig, tiles: String, at index: Int, grid: Grid) -> HostConfig? {
        guard !pages.contains(where: { $0.pageID == page.pageID }), !hasTile(tiles, offHome: true) else {
            return nil
        }
        let used = Set(pages.flatMap { $0.controls.map(\.controlID) })
        return inserting(page.withUniqueControlIDs(avoiding: used), at: index, grid: grid)
    }

    private func inserting(_ page: PageConfig, at index: Int, grid: Grid) -> HostConfig? {
        var copy = self
        copy.pages.insert(page, at: index)
        guard (try? copy.validate(grid: grid)) != nil else { return nil }
        return copy
    }
}
