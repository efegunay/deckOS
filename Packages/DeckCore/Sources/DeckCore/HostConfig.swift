import Foundation

/// The host configuration file (`config.json`, protocol.md 11, security.md 6). Stays on the
/// Mac; only the derived `Layout` and `ControlState`s are sent to remotes.
public struct HostConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var pages: [PageConfig]
    public var settings: HostSettings

    public init(schemaVersion: Int = HostConfig.currentSchemaVersion, pages: [PageConfig],
                settings: HostSettings = HostSettings()) {
        self.schemaVersion = schemaVersion
        self.pages = pages
        self.settings = settings
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, pages, settings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        pages = try c.decode([PageConfig].self, forKey: .pages)
        settings = try c.decodeIfPresent(HostSettings.self, forKey: .settings) ?? HostSettings()
    }
}

public struct HostSettings: Codable, Equatable, Sendable {
    /// "Allow script actions" (K4). Off by default.
    public var allowScripts: Bool
    /// "Allow access over VPN" (security.md 9). Off by default.
    public var allowVPN: Bool
    /// "Run scripts on remote connections" (security.md 9). Off by default.
    public var allowScriptsOverVPN: Bool

    public init(allowScripts: Bool = false, allowVPN: Bool = false, allowScriptsOverVPN: Bool = false) {
        self.allowScripts = allowScripts
        self.allowVPN = allowVPN
        self.allowScriptsOverVPN = allowScriptsOverVPN
    }

    private enum CodingKeys: String, CodingKey { case allowScripts, allowVPN, allowScriptsOverVPN }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowScripts = try c.decodeIfPresent(Bool.self, forKey: .allowScripts) ?? false
        allowVPN = try c.decodeIfPresent(Bool.self, forKey: .allowVPN) ?? false
        allowScriptsOverVPN = try c.decodeIfPresent(Bool.self, forKey: .allowScriptsOverVPN) ?? false
    }
}

public struct PageConfig: Codable, Equatable, Sendable {
    public var pageID: String
    public var title: String
    public var controls: [ControlConfig]

    public init(pageID: String, title: String, controls: [ControlConfig]) {
        self.pageID = pageID
        self.title = title
        self.controls = controls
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

    public init(controlID: String, kind: ControlKind, col: Int, row: Int, colSpan: Int = 1,
                rowSpan: Int = 1, title: String? = nil, iconHash: String? = nil,
                action: Action? = nil, enabled: Bool = true, confirmOnMac: Bool? = nil) {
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
    }

    private enum CodingKeys: String, CodingKey {
        case controlID, kind, col, row, colSpan, rowSpan, title, iconHash, action, enabled, confirmOnMac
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
                  confirmOnMac: try c.decodeIfPresent(Bool.self, forKey: .confirmOnMac))
    }

    public var layout: ControlLayout {
        ControlLayout(controlID: controlID, kind: kind, col: col, row: row,
                      colSpan: colSpan, rowSpan: rowSpan)
    }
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
        for page in pages where !pageIDs.insert(page.pageID).inserted {
            throw ConfigError.duplicatePageID(page.pageID)
        }
        var controlIDs = Set<String>()
        for page in pages {
            for control in page.controls {
                guard controlIDs.insert(control.controlID).inserted else {
                    throw ConfigError.duplicateControlID(control.controlID)
                }
                guard control.col >= 0, control.row >= 0, control.colSpan >= 1, control.rowSpan >= 1,
                      control.col + control.colSpan <= grid.columns,
                      control.row + control.rowSpan <= grid.rows else {
                    throw ConfigError.controlOutsideGrid(controlID: control.controlID)
                }
                if let action = control.action {
                    guard action.supportedControlKinds.contains(control.kind) else {
                        throw ConfigError.actionNotSupported(controlID: control.controlID, kind: control.kind)
                    }
                    guard action.hasValidFields else {
                        throw ConfigError.invalidAction(controlID: control.controlID)
                    }
                    if case .page(.go(let target)) = action, !pageIDs.contains(target) {
                        throw ConfigError.unknownPage(controlID: control.controlID, pageID: target)
                    }
                }
            }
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
                if action.isScript { copy.pages[p].controls[i].enabled = false }
                // A file cannot switch off "confirm on Mac" for irreversible actions (K8).
                if action.confirmsOnMacByDefault { copy.pages[p].controls[i].confirmOnMac = true }
            }
        }
        // Global script switches never come from a file.
        copy.settings = HostSettings()
        return copy
    }

    /// Controls whose script action an import disabled, for the Mac's review list (K4).
    public var disabledScriptControls: [ControlConfig] {
        pages.flatMap(\.controls).filter { $0.action?.isScript == true && !$0.enabled }
    }

    /// The layout sent to remotes: positions only, no actions (K1, K2).
    public func layout(grid: Grid, currentPageID: String? = nil) -> Layout {
        let pageLayouts = pages.map { page in
            PageLayout(pageID: page.pageID, title: page.title, controls: page.controls.map(\.layout))
        }
        let current = currentPageID.flatMap { id in pages.contains { $0.pageID == id } ? id : nil }
            ?? pages.first?.pageID ?? ""
        return Layout(grid: grid, pages: pageLayouts, currentPageID: current)
    }

    /// Permissions needed by the controls that can run (enabled, with an action). DeckHost asks
    /// for these at launch and explains them in its menu (security.md 10).
    public var requiredPermissions: Set<HostPermission> {
        Set(pages.flatMap(\.controls).filter(\.enabled).compactMap(\.action)
            .flatMap(\.requiredPermissions))
    }

    public func control(id: String) -> ControlConfig? {
        for page in pages {
            if let c = page.controls.first(where: { $0.controlID == id }) { return c }
        }
        return nil
    }
}
