import Foundation

// Page layouts that arrive with an app update (config.md "Layouts after an update"). When DeckHost
// starts or reloads a `config.json` whose `layoutVersion` is older than this build's, it adds the
// layouts this build ships for the Dashboard pages, as scripts/pano-layout.py writes them. It only
// adds: a layout a page already has (made in the Mac page editor or by hand) is never replaced, no
// page, control or action is added, moved or removed, and a layout the user resets afterwards stays
// automatic, because the file then carries the new `layoutVersion`. Layouts only change where a
// control is drawn on the remote (security.md K1). The one exception is a file that is still the
// sample earlier versions wrote at first launch, untouched: its pages become today's default
// (version 2), with the same keys and actions placed as pano-layout.py places them. Likewise a
// Claude page that is still exactly version 2's default becomes today's, with the New Session key
// (version 3, security.md 5.18), and one still exactly version 3's gets the Write key (version 4,
// security.md 5.16 "Typed text").

extension HostConfig {
    /// The newest layout update this build knows.
    /// 1: iPad portrait and iPhone portrait layouts of the four Dashboard pages
    ///    (scripts/pano-layout.py `PANO_LAYOUTS`).
    /// 2: a config.json that is still the sample of earlier versions, never edited, gets the
    ///    default pages (`defaultConfig`, DefaultConfig.swift).
    /// 3: a Claude page that is still version 2's default, never edited, gets today's default
    ///    Claude page with the New Session key (`claude.newSession`, security.md 5.18).
    /// 4: a Claude page that is still version 3's default, never edited, gets today's default
    ///    Claude page with the Write key (`claude.compose`, security.md 5.16 "Typed text").
    public static let currentLayoutVersion = 4

    /// True when the file predates this build's layout update.
    public var needsLayoutUpdate: Bool { layoutVersion < Self.currentLayoutVersion }

    /// True when a page has the `pageID` of a Dashboard page the layout update knows. Without
    /// one the host leaves the file as it is (no rewrite, no backup).
    public var hasDashboardPages: Bool {
        pages.contains { $0.dynamic == nil && DashboardLayouts.v1[$0.pageID] != nil }
    }

    /// The config with this build's missing Dashboard layouts added and `layoutVersion` set, and
    /// one line per added layout ("claude: padPortrait"). Returns `self` unchanged when no update
    /// is due. A layout that would not validate on that page is skipped, never forced.
    public func addingMissingLayouts(grid: Grid) -> (config: HostConfig, added: [String]) {
        guard needsLayoutUpdate else { return (self, []) }
        var copy = self
        var added: [String] = []
        // Only the pages change: settings and automatic page rules stay.
        if layoutVersion < 2, isUntouchedLegacySample {
            copy.pages = Self.defaultConfig.pages
            added.append("default pages")
        }
        if layoutVersion < 3, let i = copy.pages.firstIndex(where: { $0 == DashboardLayouts.claudePageV2 }),
           let page = Self.defaultConfig.pages.first(where: { $0.pageID == DashboardLayouts.claudePageID }) {
            copy.pages[i] = page
            added.append("claude: New Session key")
        }
        if layoutVersion < 4, let i = copy.pages.firstIndex(where: { $0 == DashboardLayouts.claudePageV3 }),
           let page = Self.defaultConfig.pages.first(where: { $0.pageID == DashboardLayouts.claudePageID }) {
            copy.pages[i] = page
            added.append("claude: Write key")
        }
        for i in copy.pages.indices where copy.pages[i].dynamic == nil {
            let page = copy.pages[i]
            guard let defaults = DashboardLayouts.layouts(for: page) else { continue }
            for variant in LayoutVariant.allCases {
                guard let slots = defaults[variant], page.layouts[variant] == nil else { continue }
                guard let layout = DashboardLayouts.fitted(slots, variant: variant, to: page) else { continue }
                var candidate = copy.pages[i]
                candidate.layouts[variant] = layout
                guard (try? candidate.validateLayouts()) != nil else { continue }
                copy.pages[i] = candidate
                added.append("\(page.pageID): \(variant.rawValue)")
            }
        }
        copy.layoutVersion = Self.currentLayoutVersion
        // Layouts never change validity elsewhere; still, never hand back a config that fails.
        guard (try? copy.validate(grid: grid)) != nil else {
            var stamped = self
            stamped.layoutVersion = Self.currentLayoutVersion
            return (stamped, [])
        }
        return (copy, added)
    }
}

/// The layouts scripts/pano-layout.py writes for the Dashboard pages (config.md "Phonebox
/// layout"). Keep the two in step: LayoutMigrationTests checks them against
/// docs/examples/phonebox-config.json, which the script generates.
enum DashboardLayouts {
    private static func at(_ col: Int, _ row: Int, _ colSpan: Int = 1, _ rowSpan: Int = 1) -> VariantSlot {
        .at(GridSlot(col: col, row: row, colSpan: colSpan, rowSpan: rowSpan))
    }

    /// Home's Smart Stack: every member at the same place (config.md "Layouts").
    private static let stackIDs = ["anaMuzik", "anaOturumlar", "anaHava", "anaTakvim"]
    private static func stack(_ slot: VariantSlot) -> [String: VariantSlot] {
        Dictionary(uniqueKeysWithValues: stackIDs.map { ($0, slot) })
    }

    /// Home's Dock: one-cell keys in base row 2 (pano-layout.py `DOCK_ROW`). On iPhone portrait the
    /// first 4 by column go to the bottom row, a 5th is hidden there only (`layouts_for`).
    static let dockPage = "ana"
    static let dockRow = 2
    static let phoneDockRow = 5
    static let phoneDockKeys = 4

    static let v1: [String: [LayoutVariant: [String: VariantSlot]]] = [
        "ana": [
            .padPortrait: ["anaSaat": at(0, 0, 3, 1)].merging(stack(at(0, 1, 3, 2))) { a, _ in a },
            .phonePortrait: ["anaSaat": at(0, 0, 4, 2)].merging(stack(at(0, 2, 4, 3))) { a, _ in a },
        ],
        "claude": [
            .padPortrait: [
                "claudeHalkalar": at(0, 0, 3, 2), "claudeOturumlar": at(0, 2, 3, 1),
                "claudeToken": at(0, 3, 2, 1), "claudeYeni": at(2, 3),
                "claudeMacDisi": at(0, 4, 2, 1), "claudeYaz": at(2, 4),
            ],
            .phonePortrait: [
                "claudeHalkalar": at(0, 0, 4, 2), "claudeToken": at(0, 2, 2, 1), "claudeYaz": at(0, 3, 2, 1),
                "claudeMacDisi": at(2, 2, 2, 1), "claudeYeni": at(2, 3, 2, 1),
                "claudeOturumlar": at(0, 4, 4, 2),
            ],
        ],
        "durum": [
            .padPortrait: [
                "durumCPU": at(0, 0, 2, 2), "durumEnCokCPU": at(2, 0, 1, 2),
                "durumBellek": at(0, 2, 3, 1), "durumGPU": at(0, 3, 3, 1), "durumAg": at(0, 4, 3, 1),
            ],
            .phonePortrait: [
                "durumCPU": at(0, 0, 2, 2), "durumBellek": at(2, 0, 2, 2),
                "durumGPU": at(0, 2, 2, 2), "durumAg": at(2, 2, 2, 2), "durumEnCokCPU": at(0, 4, 4, 2),
            ],
        ],
        "muzik": [
            .padPortrait: ["muzikKart": at(0, 0, 3, 4), "muzikSes": at(0, 4, 3, 1)],
            .phonePortrait: ["muzikKart": at(0, 0, 4, 5), "muzikSes": at(0, 5, 4, 1)],
        ],
    ]

    static let claudePageID = "claude"

    /// The Claude page of layout version 2, before the New Session key (pano-layout.py
    /// `PREVIOUS_LAYOUTS`, first entry).
    static let claudeV2: [LayoutVariant: [String: VariantSlot]] = [
        .padPortrait: [
            "claudeHalkalar": at(0, 0, 3, 2), "claudeOturumlar": at(0, 2, 3, 1),
            "claudeToken": at(0, 3, 3, 1), "claudeMacDisi": at(0, 4, 3, 1),
        ],
        .phonePortrait: [
            "claudeHalkalar": at(0, 0, 4, 2), "claudeToken": at(0, 2, 2, 2),
            "claudeMacDisi": at(2, 2, 2, 2), "claudeOturumlar": at(0, 4, 4, 2),
        ],
    ]

    /// Version 2's default Claude page exactly as it was written (controls, layouts, title). Only
    /// a page equal to this is replaced by update 3; any edit keeps the user's page.
    static var claudePageV2: PageConfig {
        func tile(_ id: String, _ col: Int, _ row: Int, _ cs: Int, _ rs: Int, _ show: DashboardSource) -> ControlConfig {
            ControlConfig(controlID: id, kind: .key, col: col, row: row, colSpan: cs, rowSpan: rs, show: show)
        }
        return PageConfig(pageID: claudePageID, title: "Claude", controls: [
            tile("claudeHalkalar", 0, 0, 2, 2, .claudeRings),
            tile("claudeOturumlar", 2, 0, 3, 2, .claudeSessionList),
            tile("claudeToken", 0, 2, 3, 1, .claudeTokenRate),
            tile("claudeMacDisi", 3, 2, 2, 1, .claudeOffMac),
        ], layouts: claudeV2)
    }

    /// The Claude page of layout version 3, before the Write key (pano-layout.py
    /// `PREVIOUS_LAYOUTS`, first entry).
    static let claudeV3: [LayoutVariant: [String: VariantSlot]] = [
        .padPortrait: [
            "claudeHalkalar": at(0, 0, 3, 2), "claudeOturumlar": at(0, 2, 3, 1),
            "claudeToken": at(0, 3, 2, 1), "claudeYeni": at(2, 3), "claudeMacDisi": at(0, 4, 3, 1),
        ],
        .phonePortrait: [
            "claudeHalkalar": at(0, 0, 4, 2), "claudeToken": at(0, 2, 2, 2),
            "claudeMacDisi": at(2, 2, 2, 1), "claudeYeni": at(2, 3, 2, 1),
            "claudeOturumlar": at(0, 4, 4, 2),
        ],
    ]

    /// Version 3's default Claude page exactly as it was written. Only a page equal to this is
    /// replaced by update 4; any edit keeps the user's page.
    static var claudePageV3: PageConfig {
        func tile(_ id: String, _ col: Int, _ row: Int, _ cs: Int, _ rs: Int, _ show: DashboardSource) -> ControlConfig {
            ControlConfig(controlID: id, kind: .key, col: col, row: row, colSpan: cs, rowSpan: rs, show: show)
        }
        return PageConfig(pageID: claudePageID, title: "Claude", controls: [
            tile("claudeHalkalar", 0, 0, 2, 2, .claudeRings),
            tile("claudeOturumlar", 2, 0, 3, 2, .claudeSessionList),
            tile("claudeToken", 0, 2, 2, 1, .claudeTokenRate),
            tile("claudeMacDisi", 2, 2, 2, 1, .claudeOffMac),
            ControlConfig(controlID: "claudeYeni", kind: .key, col: 4, row: 2, title: "New Session",
                          action: .claudeNewSession(folder: nil, terminal: .terminal)),
        ], layouts: claudeV3)
    }

    /// Earlier Claude pages whose layouts a file may still need: version 3's (before the Write
    /// key), version 2's (before the New Session key) and the one before the rings tile (`claude5Saat`, `claudeHafta`,
    /// `claudeBaglam`). A file not laid out again since then gets the layouts the script wrote for
    /// that page (pano-layout.py `PREVIOUS_LAYOUTS`), not the new ones cut to its shared tiles.
    static let olderPages: [String: [[LayoutVariant: [String: VariantSlot]]]] = [
        "claude": [claudeV3, claudeV2, [
            .padPortrait: [
                "claude5Saat": at(0, 0), "claudeHafta": at(1, 0), "claudeBaglam": at(2, 0),
                "claudeToken": at(0, 1, 3, 1), "claudeOturumlar": at(0, 2, 3, 2),
                "claudeMacDisi": at(0, 4, 3, 1),
            ],
            .phonePortrait: [
                "claude5Saat": at(0, 0, 2, 2), "claudeHafta": at(2, 0, 2, 2),
                "claudeToken": at(0, 2, 2, 2), "claudeBaglam": at(2, 2, 2, 1),
                "claudeMacDisi": at(2, 3, 2, 1), "claudeOturumlar": at(0, 4, 4, 2),
            ],
        ]],
    ]

    /// The layouts for `page`: of this build's and the older pages', the one that fits the page
    /// best: controls it names that the page has, less controls it names that the page lacks
    /// (which would leave a gap). This build's on a tie.
    static func layouts(for page: PageConfig) -> [LayoutVariant: [String: VariantSlot]]? {
        guard let current = v1[page.pageID] else { return nil }
        let ids = Set(page.controls.map(\.controlID))
        func score(_ l: [LayoutVariant: [String: VariantSlot]]) -> Int {
            let named = Set(l.values.flatMap(\.keys))
            return named.intersection(ids).count - named.subtracting(ids).count
        }
        var best = current
        for older in olderPages[page.pageID] ?? [] where score(older) > score(best) { best = older }
        return best
    }

    /// `slots` cut to the controls on `page`, or nil when none of them is there (the page has the
    /// Dashboard's ID but not its tiles). Other members of a placed smart stack share its place;
    /// on Home in iPhone portrait the Dock keys go to the bottom row. Every other control is left
    /// out and placed automatically (`resolvedLayout`).
    static func fitted(_ slots: [String: VariantSlot], variant: LayoutVariant,
                       to page: PageConfig) -> [String: VariantSlot]? {
        let ids = Set(page.controls.map(\.controlID))
        var layout = slots.filter { ids.contains($0.key) }
        guard !layout.isEmpty else { return nil }
        for control in page.controls where layout[control.controlID] == nil {
            guard let name = control.stack,
                  let shared = page.controls.first(where: { $0.stack == name && slots[$0.controlID] != nil
                                                          && layout[$0.controlID] != nil })
            else { continue }
            layout[control.controlID] = layout[shared.controlID]
        }
        if page.pageID == dockPage, variant == .phonePortrait {
            let dock = page.controls.filter { isDockKey($0) && layout[$0.controlID] == nil }
                .sorted { ($0.col, $0.controlID) < ($1.col, $1.controlID) }
            for (i, key) in dock.enumerated() {
                layout[key.controlID] = i < phoneDockKeys ? at(i, phoneDockRow) : .hidden
            }
        }
        return layout
    }

    /// pano-layout.py `is_dock_key`: a plain one-cell key in the Dock row, not a tile, a stack
    /// member or a page key.
    static func isDockKey(_ c: ControlConfig) -> Bool {
        guard c.kind == .key, c.row == dockRow, c.show == nil, c.stack == nil,
              c.colSpan == 1, c.rowSpan == 1, (0 ..< 5).contains(c.col) else { return false }
        if case .page? = c.action { return false }
        return true
    }
}
