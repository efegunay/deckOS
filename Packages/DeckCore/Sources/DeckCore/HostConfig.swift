import Foundation

/// The host configuration file (`config.json`, protocol.md 11, security.md 6). Stays on the
/// Mac; only the derived `Layout` and `ControlState`s are sent to remotes.
public struct HostConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var pages: [PageConfig]
    public var settings: HostSettings
    /// Automatic page rules (config.md, protocol.md 7.3); invalid ones are skipped.
    public var autoPages: [AutoPageRule]
    /// The newest page layout update already applied to this file (config.md "Layouts after an
    /// update", LayoutMigration.swift); 0 when absent.
    public var layoutVersion: Int

    public init(schemaVersion: Int = HostConfig.currentSchemaVersion, pages: [PageConfig],
                settings: HostSettings = HostSettings(), autoPages: [AutoPageRule] = [],
                layoutVersion: Int = 0) {
        self.schemaVersion = schemaVersion
        self.pages = pages
        self.settings = settings
        self.autoPages = autoPages
        self.layoutVersion = layoutVersion
    }

    enum CodingKeys: String, CodingKey { case schemaVersion, pages, settings, autoPages, layoutVersion }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        pages = try c.decode([PageConfig].self, forKey: .pages)
        settings = try c.decodeIfPresent(HostSettings.self, forKey: .settings) ?? HostSettings()
        autoPages = AutoPages.decodeRules(c, key: .autoPages)
        // Wrong type or negative: 0, so the layout update runs again (it only adds what is missing).
        layoutVersion = max(((try? c.decodeIfPresent(Int.self, forKey: .layoutVersion)) ?? nil) ?? 0, 0)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(pages, forKey: .pages)
        try c.encode(settings, forKey: .settings)
        if !autoPages.isEmpty { try c.encode(autoPages, forKey: .autoPages) }
        if layoutVersion > 0 { try c.encode(layoutVersion, forKey: .layoutVersion) }
    }
}

public struct HostSettings: Codable, Equatable, Sendable {
    /// "Allow script actions" (K4). Off by default.
    public var allowScripts: Bool
    /// "Allow access over VPN" (security.md 9). Off by default.
    public var allowVPN: Bool
    /// "Run scripts on remote connections" (security.md 9). Off by default.
    public var allowScriptsOverVPN: Bool
    /// Send Claude Code permission prompts to the iPad (security.md 5.5, config.md). Off by
    /// default; the menu switch writes it; an import turns it off (K4).
    public var claudeApprovals: Bool
    /// Fixed replies to Claude Code from the iPad (`claude.reply`, security.md 5.16). Off by
    /// default; the menu switch writes it; an import turns it off (K4).
    public var claudeReplies: Bool
    /// City of the weather tile (security.md 5.7); nil = Istanbul. Set in the Mac panel.
    public var weatherCity: String?
    /// Minutes without a touch before an iPad goes back to the first page (protocol.md 7.3);
    /// nil = 5, 0 = off.
    public var idleHomeMinutes: Int?
    /// OBS WebSocket port on 127.0.0.1 (security.md 5.12); nil = 4455. Kept on import.
    public var obsPort: Int?

    public init(allowScripts: Bool = false, allowVPN: Bool = false, allowScriptsOverVPN: Bool = false,
                claudeApprovals: Bool = false, weatherCity: String? = nil, idleHomeMinutes: Int? = nil,
                obsPort: Int? = nil, claudeReplies: Bool = false) {
        self.allowScripts = allowScripts
        self.allowVPN = allowVPN
        self.allowScriptsOverVPN = allowScriptsOverVPN
        self.claudeApprovals = claudeApprovals
        self.claudeReplies = claudeReplies
        self.weatherCity = weatherCity
        self.idleHomeMinutes = idleHomeMinutes
        self.obsPort = obsPort
    }

    /// The OBS port to use: `obsPort` if it is 1024...65535, else 4455.
    public var effectiveOBSPort: Int {
        obsPort.flatMap { (1024...65535).contains($0) ? $0 : nil } ?? OBSProtocol.defaultPort
    }

    private enum CodingKeys: String, CodingKey {
        case allowScripts, allowVPN, allowScriptsOverVPN, claudeApprovals, weatherCity, idleHomeMinutes, obsPort,
             claudeReplies
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowScripts = try c.decodeIfPresent(Bool.self, forKey: .allowScripts) ?? false
        allowVPN = try c.decodeIfPresent(Bool.self, forKey: .allowVPN) ?? false
        allowScriptsOverVPN = try c.decodeIfPresent(Bool.self, forKey: .allowScriptsOverVPN) ?? false
        claudeApprovals = try c.decodeIfPresent(Bool.self, forKey: .claudeApprovals) ?? false
        claudeReplies = try c.decodeIfPresent(Bool.self, forKey: .claudeReplies) ?? false
        // A city of the wrong type is ignored, not a config error (the default city is used).
        weatherCity = (try? c.decodeIfPresent(String.self, forKey: .weatherCity)) ?? nil
        // Negative or of the wrong type: ignored (the default is used).
        idleHomeMinutes = ((try? c.decodeIfPresent(Int.self, forKey: .idleHomeMinutes)) ?? nil)
            .flatMap { $0 >= 0 ? $0 : nil }
        // Out of range or of the wrong type: ignored (4455 is used, security.md 5.12).
        obsPort = ((try? c.decodeIfPresent(Int.self, forKey: .obsPort)) ?? nil)
            .flatMap { (1024...65535).contains($0) ? $0 : nil }
    }
}

public struct PageConfig: Codable, Equatable, Sendable {
    public var pageID: String
    public var title: String
    public var controls: [ControlConfig]
    /// A page whose controls the host generates from the Mac's state (protocol.md 7.5). Such a
    /// page has no `controls` of its own.
    public var dynamic: DynamicPageKind?
    /// The page's own layouts for iPad portrait and iPhone (config.md "Layouts",
    /// LayoutVariants.swift); a variant left out is drawn automatically. Empty: all automatic.
    public var layouts: [LayoutVariant: [String: VariantSlot]]

    public init(pageID: String, title: String, controls: [ControlConfig], dynamic: DynamicPageKind? = nil,
                layouts: [LayoutVariant: [String: VariantSlot]] = [:]) {
        self.pageID = pageID
        self.title = title
        self.controls = controls
        self.dynamic = dynamic
        self.layouts = layouts
    }

    private enum CodingKeys: String, CodingKey { case pageID, title, controls, dynamic, layouts }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let dynamic = try c.decodeIfPresent(DynamicPageKind.self, forKey: .dynamic)
        // A dynamic page may leave `controls` out; a normal page must have it.
        let controls = dynamic == nil
            ? try c.decode([ControlConfig].self, forKey: .controls)
            : try c.decodeIfPresent([ControlConfig].self, forKey: .controls) ?? []
        self.init(pageID: try c.decode(String.self, forKey: .pageID),
                  title: try c.decode(String.self, forKey: .title), controls: controls, dynamic: dynamic,
                  layouts: try c.decodeIfPresent([LayoutVariant: [String: VariantSlot]].self, forKey: .layouts) ?? [:])
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pageID, forKey: .pageID)
        try c.encode(title, forKey: .title)
        try c.encode(controls, forKey: .controls)
        try c.encodeIfPresent(dynamic, forKey: .dynamic)
        if !layouts.isEmpty { try c.encode(layouts, forKey: .layouts) }
    }
}

public struct ControlConfig: Codable, Equatable, Sendable {
    public var controlID: String
    public var kind: ControlKind
    public var col: Int
    public var row: Int
    public var colSpan: Int
    public var rowSpan: Int
    public var title: String?
    public var iconHash: String?
    public var action: Action?
    /// Per-control switch. Imported script actions start disabled (K4).
    public var enabled: Bool
    /// "Confirm on Mac" (K8). Defaults from the action when absent.
    public var confirmOnMac: Bool
    /// A dashboard tile: the host fills the key's state from this source (protocol.md 7.6).
    public var show: DashboardSource?
    /// Smart stack name (protocol.md 7.6 "Stack", config.md).
    public var stack: String?
    /// The pushed value a `push` tile shows (security.md 5.11).
    public var push: String?
    /// `push` tiles only: `hide` sends only the title over VPN (security.md 5.11).
    public var vpn: TileVPNRule?

    public init(controlID: String, kind: ControlKind, col: Int, row: Int, colSpan: Int = 1,
                rowSpan: Int = 1, title: String? = nil, iconHash: String? = nil,
                action: Action? = nil, enabled: Bool = true, confirmOnMac: Bool? = nil,
                show: DashboardSource? = nil, stack: String? = nil, push: String? = nil,
                vpn: TileVPNRule? = nil) {
        self.controlID = controlID
        self.kind = kind
        self.col = col
        self.row = row
        self.colSpan = colSpan
        self.rowSpan = rowSpan
        self.title = title
        self.iconHash = iconHash
        self.action = action
        self.enabled = enabled
        self.confirmOnMac = confirmOnMac ?? (action?.confirmsOnMacByDefault ?? false)
        self.show = show
        self.stack = stack
        self.push = push
        self.vpn = vpn
    }

    private enum CodingKeys: String, CodingKey {
        case controlID, kind, col, row, colSpan, rowSpan, title, iconHash, action, enabled, confirmOnMac, show, stack, push, vpn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let action = try c.decodeIfPresent(Action.self, forKey: .action)
        self.init(controlID: try c.decode(String.self, forKey: .controlID),
                  kind: try c.decode(ControlKind.self, forKey: .kind),
                  col: try c.decode(Int.self, forKey: .col),
                  row: try c.decode(Int.self, forKey: .row),
                  colSpan: try c.decodeIfPresent(Int.self, forKey: .colSpan) ?? 1,
                  rowSpan: try c.decodeIfPresent(Int.self, forKey: .rowSpan) ?? 1,
                  title: try c.decodeIfPresent(String.self, forKey: .title),
                  iconHash: try c.decodeIfPresent(String.self, forKey: .iconHash),
                  action: action,
                  enabled: try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
                  confirmOnMac: try c.decodeIfPresent(Bool.self, forKey: .confirmOnMac),
                  show: try c.decodeIfPresent(DashboardSource.self, forKey: .show),
                  stack: try c.decodeIfPresent(String.self, forKey: .stack),
                  push: try c.decodeIfPresent(String.self, forKey: .push),
                  vpn: try c.decodeIfPresent(TileVPNRule.self, forKey: .vpn))
    }

    public var layout: ControlLayout {
        ControlLayout(controlID: controlID, kind: kind, col: col, row: row,
                      colSpan: colSpan, rowSpan: rowSpan, stack: stack,
                      tap: kind == .key && action?.runsOnce == true ? true : nil)
    }
}

/// What a tile sends over VPN (security.md 5.11).
public enum TileVPNRule: String, Codable, Sendable {
    /// Only the title.
    case hide
}

public enum ConfigError: Error, Equatable, Sendable {
    /// The file was written by a newer DeckHost.
    case unsupportedSchemaVersion(Int)
    case duplicateControlID(String)
    case duplicatePageID(String)
    case emptyPages
    case actionNotSupported(controlID: String, kind: ControlKind)
    case controlOutsideGrid(controlID: String)
    case unknownPage(controlID: String, pageID: String)
    /// A field the action passes to macOS is malformed (`Action.hasValidFields`).
    case invalidAction(controlID: String)
    /// A dynamic page lists controls of its own (protocol.md 7.5).
    case dynamicPageHasControls(pageID: String)
    /// Two pages of the same dynamic kind.
    case duplicateDynamicPage(DynamicPageKind)
    /// IDs starting with `deckos.` belong to the host's generated controls and pages.
    case reservedID(String)
    /// `show` (dashboard tile) is only for keys (protocol.md 7.6).
    case dashboardNeedsKey(controlID: String)
    /// Dynamic pages need at least a 3 × 3 grid.
    case gridTooSmallForDynamicPage
    /// A smart stack breaks a rule of protocol.md 7.6 "Stack" (name, 2-6 keys, one frame, overlap).
    case invalidStack(pageID: String, stack: String)
    /// `push` and `vpn` need `"show": "push"` and a valid name (security.md 5.11).
    case invalidPush(controlID: String)
    /// A page layout for iPad portrait or iPhone names an unknown control, leaves its grid, overlaps,
    /// splits a smart stack, or is on a dynamic page (config.md "Layouts").
    case invalidLayout(pageID: String, controlID: String?)
}

extension HostConfig {
    /// Reads `config.json`. Older schema versions are migrated here as they appear; v1 is the
    /// first, so there is nothing to migrate yet.
    public static func decode(_ data: Data) throws -> HostConfig {
        let config = try JSONDecoder().decode(HostConfig.self, from: data)
        guard (1...currentSchemaVersion).contains(config.schemaVersion) else {
            throw ConfigError.unsupportedSchemaVersion(config.schemaVersion)
        }
        return config
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Structural checks: unique IDs, actions bound to a control kind they support, well-formed
    /// action fields, page targets that exist, controls inside the grid.
    public func validate(grid: Grid) throws {
        guard !pages.isEmpty else { throw ConfigError.emptyPages }
        var pageIDs = Set<String>()
        var dynamicKinds = Set<DynamicPageKind>()
        for page in pages {
            guard !page.pageID.hasPrefix(DynamicLayout.reservedPrefix) else {
                throw ConfigError.reservedID(page.pageID)
            }
            guard pageIDs.insert(page.pageID).inserted else { throw ConfigError.duplicatePageID(page.pageID) }
            if let kind = page.dynamic {
                guard page.controls.isEmpty else { throw ConfigError.dynamicPageHasControls(pageID: page.pageID) }
                guard dynamicKinds.insert(kind).inserted else { throw ConfigError.duplicateDynamicPage(kind) }
                guard DynamicLayout.supports(grid) else { throw ConfigError.gridTooSmallForDynamicPage }
            }
        }
        var controlIDs = Set<String>()
        for page in pages {
            for control in page.controls {
                guard !control.controlID.hasPrefix(DynamicLayout.reservedPrefix) else {
                    throw ConfigError.reservedID(control.controlID)
                }
                guard controlIDs.insert(control.controlID).inserted else {
                    throw ConfigError.duplicateControlID(control.controlID)
                }
                guard control.col >= 0, control.row >= 0, control.colSpan >= 1, control.rowSpan >= 1,
                      control.col + control.colSpan <= grid.columns,
                      control.row + control.rowSpan <= grid.rows else {
                    throw ConfigError.controlOutsideGrid(controlID: control.controlID)
                }
                if control.show != nil, control.kind != .key {
                    throw ConfigError.dashboardNeedsKey(controlID: control.controlID)
                }
                if control.show == .push {
                    guard let name = control.push, PushEndpoint.isValidName(name) else {
                        throw ConfigError.invalidPush(controlID: control.controlID)
                    }
                } else if control.push != nil || control.vpn != nil {
                    throw ConfigError.invalidPush(controlID: control.controlID)
                }
                if let action = control.action {
                    guard action.supportedControlKinds.contains(control.kind) else {
                        throw ConfigError.actionNotSupported(controlID: control.controlID, kind: control.kind)
                    }
                    // A held note cannot wait for "Run" on the Mac: its `up` may come first
                    // and the note would never end (K7, security.md 5.13).
                    // `toggle` is for keys only (config.md "MIDI", "OSC").
                    // "Confirm on Mac" is for keys only: a fader or rotary sends values while it
                    // moves, with no prompt per change, so it would skip the confirmation (K8).
                    guard action.hasValidFields, !(control.confirmOnMac && !action.runsOnce),
                          !(control.confirmOnMac && control.kind != .key),
                          control.kind == .key || !action.togglesOnKey else {
                        throw ConfigError.invalidAction(controlID: control.controlID)
                    }
                    // A Claude key shows its target or folder, so no tile on it (security.md 5.16, 5.18).
                    if action.needsClaudeReplyDevice, control.show != nil {
                        throw ConfigError.invalidAction(controlID: control.controlID)
                    }
                    if case .page(.go(let target)) = action, !pageIDs.contains(target) {
                        throw ConfigError.unknownPage(controlID: control.controlID, pageID: target)
                    }
                }
            }
            if let bad = SmartStack.invalidStack(in: page.controls.map(\.layout)) {
                throw ConfigError.invalidStack(pageID: page.pageID, stack: bad)
            }
            try page.validateLayouts()
        }
    }

    /// A configuration coming from outside (import, shared file): every script action is
    /// disabled and must be turned on one by one on the Mac (K4, T8), and irreversible system
    /// actions confirm on the Mac (K8).
    public func preparedForImport() -> HostConfig {
        var copy = self
        for p in copy.pages.indices {
            for i in copy.pages[p].controls.indices {
                guard let action = copy.pages[p].controls[i].action else { continue }
                // Claude replies and new sessions too (security.md K4, 5.16, 5.18).
                if action.isDisabledOnImport { copy.pages[p].controls[i].enabled = false }
                // A file cannot switch off "confirm on Mac" for irreversible actions (K8).
                if action.confirmsOnMacByDefault { copy.pages[p].controls[i].confirmOnMac = true }
                // An app link from a file (smb:, vnc:, an app's own scheme) asks first (5.19).
                if case .openURL(let url) = action, !Action.isWebURL(url) {
                    copy.pages[p].controls[i].confirmOnMac = true
                }
            }
        }
        // Global script, VPN and Claude approval switches never come from a file (K4).
        copy.settings = HostSettings()
        // The OBS port only says where on 127.0.0.1 to look; it is kept (security.md 5.12).
        copy.settings.obsPort = settings.obsPort
        return copy
    }

    /// Controls whose script action or Claude reply an import disabled, for the Mac's review
    /// list with the full text (K4, security.md 5.16).
    public var disabledScriptControls: [ControlConfig] {
        pages.flatMap(\.controls).filter {
            $0.action?.isDisabledOnImport == true && !$0.enabled
        }
    }

    /// The layout sent to remotes: positions only, no actions (K1, K2). Dynamic pages get their
    /// fixed slots, and their menus come last as hidden pages (protocol.md 7.5): the layout
    /// depends only on the file, so app and audio lists never change `layoutRevision`.
    /// - Parameter omitting: dynamic pages the host leaves out (the audio page without Mixr,
    ///   `HostCore.mixrInstalled`), with their menu pages.
    public func layout(grid: Grid, currentPageID: String? = nil,
                       omitting: Set<DynamicPageKind> = []) -> Layout {
        let pages = self.pages.filter { $0.dynamic.map { !omitting.contains($0) } ?? true }
        var pageLayouts = pages.map { page in
            PageLayout(pageID: page.pageID, title: page.title,
                       controls: page.dynamic.map { DynamicLayout.controls($0, grid: grid) }
                           ?? page.controlLayouts,
                       app: page.dynamic?.isAppPage == true ? true : nil)
        }
        for kind in DynamicPageKind.allCases where kind.hasMenu && pages.contains(where: { $0.dynamic == kind }) {
            pageLayouts.append(DynamicLayout.menuPage(kind, grid: grid))
        }
        let current = currentPageID.flatMap { id in pageLayouts.contains { $0.pageID == id } ? id : nil }
            ?? pageLayouts.homePageID ?? ""
        return Layout(grid: grid, pages: pageLayouts, currentPageID: current)
    }

    /// Permissions needed by the controls that can run (enabled, with an action). DeckHost asks
    /// for these at launch and explains them in its menu (security.md 10).
    public var requiredPermissions: Set<HostPermission> {
        // The apps page moves windows to other displays (security.md 5.1).
        Set(pages.flatMap(\.controls).filter(\.enabled).compactMap(\.action)
            .flatMap(\.requiredPermissions))
            .union(pages.contains { $0.dynamic == .apps } ? [.accessibility] : [])
            // Meeting keys read and press the meeting app's buttons (security.md 5.20).
            .union(pages.contains { $0.dynamic == .meeting } ? [.accessibility] : [])
    }

    /// Names that `push` tiles show; pushes to any other name get 404 (security.md 5.11).
    public var pushNames: Set<String> {
        Set(pages.flatMap(\.controls).filter { $0.show == .push }.compactMap(\.push))
    }

    /// Every `obs.*` action in the config, for OBS status requests (security.md 5.12).
    public var obsActions: [OBSAction] {
        pages.flatMap(\.controls).compactMap { control -> OBSAction? in
            if case .obs(let a)? = control.action { return a }
            return nil
        }
    }

    public func control(id: String) -> ControlConfig? {
        for page in pages {
            if let c = page.controls.first(where: { $0.controlID == id }) { return c }
        }
        return nil
    }
}
