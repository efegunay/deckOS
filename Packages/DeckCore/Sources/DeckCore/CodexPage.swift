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

extension HostConfig {
    /// True when a page shows any Codex tile (the user already has Codex on the iPad).
    public var hasCodexTile: Bool {
        pages.contains { $0.controls.contains { $0.show?.rawValue.hasPrefix("codex.") == true } }
    }

    /// The config with the Codex page added right after the Claude page (or after the last page
    /// that is not dynamic), or nil when it should not be added: a Codex tile already exists, the
    /// page ID or one of its control IDs is taken, or the result would not validate.
    public func addingCodexPage(grid: Grid) -> HostConfig? {
        guard !hasCodexTile else { return nil }
        let page = CodexPage.page
        let ids = Set(page.controls.map(\.controlID))
        guard !pages.contains(where: { $0.pageID == page.pageID }),
              !pages.contains(where: { $0.controls.contains { ids.contains($0.controlID) } }) else { return nil }
        var copy = self
        let index = (pages.firstIndex { $0.pageID == "claude" && $0.dynamic == nil }
                     ?? pages.lastIndex { $0.dynamic == nil }).map { $0 + 1 } ?? pages.count
        copy.pages.insert(page, at: index)
        guard (try? copy.validate(grid: grid)) != nil else { return nil }
        return copy
    }
}
