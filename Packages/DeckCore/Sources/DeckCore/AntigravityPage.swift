import Foundation

// The Antigravity page (config.md "Antigravity page", security.md 5.21): laid out like the Claude
// and Codex pages, with 2x2 usage limit rings (`antigravity.rings`), 3x2 session list and 5x1
// today summary. DeckHost adds it once to config.json when it finds Antigravity on the Mac; a
// page the user deletes afterwards is not added again (the host remembers that it offered it).
// Only adds: nothing else changes.

public enum AntigravityPage {
    public static let pageID = "antigravity"

    private static func at(_ col: Int, _ row: Int, _ colSpan: Int = 1, _ rowSpan: Int = 1) -> VariantSlot {
        .at(GridSlot(col: col, row: row, colSpan: colSpan, rowSpan: rowSpan))
    }

    /// Rings 2x2, sessions 3x2 and today 5x1 on the 5x3 base grid (iPad and iPhone landscape),
    /// with iPad portrait (3x5) and iPhone portrait (4x6) layouts matching the Codex page.
    public static var page: PageConfig {
        PageConfig(pageID: pageID, title: "Antigravity", controls: [
            tile("antigravityRings", 0, 0, .antigravityRings, 2, 2),
            tile("antigravitySessions", 2, 0, .antigravitySessionList, 3, 2),
            tile("antigravityToday", 0, 2, .antigravityToday, 5),
        ], layouts: [
            .padPortrait: [
                "antigravityRings": at(0, 0, 3, 2), "antigravitySessions": at(0, 2, 3, 2),
                "antigravityToday": at(0, 4, 3, 1),
            ],
            .phonePortrait: [
                "antigravityRings": at(0, 0, 4, 2), "antigravitySessions": at(0, 2, 4, 3),
                "antigravityToday": at(0, 5, 4, 1),
            ],
        ])
    }

    /// Earlier Antigravity page that showed `antigravity.tokenRate` instead of `antigravity.rings`.
    /// Replaced once by `page` when still completely untouched (`upgradingAntigravityPage`).
    static var pageV1: PageConfig {
        PageConfig(pageID: pageID, title: "Antigravity", controls: [
            tile("antigravityToken", 0, 0, .antigravityTokenRate, 2, 2),
            tile("antigravitySessions", 2, 0, .antigravitySessionList, 3, 2),
            tile("antigravityToday", 0, 2, .antigravityToday, 5),
        ], layouts: [
            .padPortrait: [
                "antigravityToken": at(0, 0, 3, 2), "antigravitySessions": at(0, 2, 3, 2),
                "antigravityToday": at(0, 4, 3, 1),
            ],
            .phonePortrait: [
                "antigravityToken": at(0, 0, 4, 2), "antigravitySessions": at(0, 2, 4, 3),
                "antigravityToday": at(0, 5, 4, 1),
            ],
        ])
    }

    private static func tile(_ id: String, _ col: Int, _ row: Int, _ show: DashboardSource, _ cs: Int = 1,
                             _ rs: Int = 1) -> ControlConfig {
        ControlConfig(controlID: id, kind: .key, col: col, row: row, colSpan: cs, rowSpan: rs, show: show)
    }
}

extension HostConfig {
    /// True when the configuration already has an `antigravity` page.
    public var hasAntigravityPage: Bool {
        pages.contains { $0.pageID == AntigravityPage.pageID }
    }

    /// True when a page shows any Antigravity tile (the user already has Antigravity on the iPad).
    public var hasAntigravityTile: Bool { hasTile("antigravity.") }

    /// True when a dedicated Antigravity page or non-Home page with an Antigravity tile already exists.
    /// Summary tiles on Home (`ana`) do not block adding the Antigravity page under the AI tab.
    public var hasDedicatedAntigravityPage: Bool {
        hasAntigravityPage || hasTile("antigravity.", offHome: true)
    }

    private var antigravityIndex: Int { insertionIndex(after: CodexPage.pageID, fallback: "claude") }

    /// The config with the Antigravity page added right after the Codex page (or Claude, or the
    /// last non-dynamic page), or nil when it should not be added: an Antigravity tile already
    /// exists, the page ID or one of its control IDs is taken, or the result would not validate.
    public func addingAntigravityPage(grid: Grid) -> HostConfig? {
        adding(AntigravityPage.page, tiles: "antigravity.", at: antigravityIndex, grid: grid)
    }

    /// Adds the Antigravity page right after Codex (or Claude) unless a dedicated Antigravity page
    /// already exists. Summary tiles on Home do not block this, and colliding control IDs are deduplicated.
    public func ensuringAntigravityPage(grid: Grid) -> HostConfig? {
        ensuring(AntigravityPage.page, tiles: "antigravity.", at: antigravityIndex, grid: grid)
    }

    /// Upgrades an untouched `AntigravityPage.pageV1` to today's `AntigravityPage.page` (with
    /// `antigravity.rings`), or returns nil when no untouched v1 page exists or `"antigravityRings"`
    /// is already used on another page.
    public func upgradingAntigravityPage(grid: Grid) -> HostConfig? {
        guard let index = pages.firstIndex(where: { $0 == AntigravityPage.pageV1 }) else { return nil }
        let otherIDs = Set(pages.enumerated().filter { $0.offset != index }.flatMap { $0.element.controls.map(\.controlID) })
        guard !otherIDs.contains("antigravityRings") else { return nil }
        var copy = self
        copy.pages[index] = AntigravityPage.page
        guard (try? copy.validate(grid: grid)) != nil else { return nil }
        return copy
    }
}
