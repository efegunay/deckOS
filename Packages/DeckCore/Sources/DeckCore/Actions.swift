import Foundation

/// What a control does on the Mac. Lives only in the host configuration and is never sent to
/// a remote (security.md K1, K2). Encoded as `{ "type": "...", ...fields }`.
///
/// Execution is not part of DeckCore; DeckHost runs these. Rules for running them:
/// security.md K3 (no network value enters a command), K4 (scripts opt-in), K8 (limits).
public enum Action: Equatable, Sendable {
    case openApp(bundleID: String)
    case openURL(String)
    case keyboardShortcut(KeyboardShortcut)
    /// Apple Shortcuts by name: `/usr/bin/shortcuts run <name>` with argv, no shell.
    case appleShortcut(name: String)
    case mediaKey(MediaKey)
    /// System output volume. Keys step it; faders set it (0...1).
    case systemVolume(step: Double?)
    case systemMute
    case mixrAppVolume(appID: String, step: Double?)
    case mixrAppMute(appID: String)
    case mixrAppOutput(appID: String, outputUID: String?)
    case mixrOutputVolume(step: Double?)
    case mixrOutputMute
    case page(PageTarget)
    case system(SystemAction)
    case shell(command: String)
    case appleScript(source: String)

    public enum Kind: String, Codable, Sendable, CaseIterable {
        case openApp = "app.open"
        case openURL = "url.open"
        case keyboardShortcut = "keyboard.shortcut"
        case appleShortcut = "shortcuts.run"
        case mediaKey = "media.key"
        case systemVolume = "system.volume"
        case systemMute = "system.mute"
        case mixrAppVolume = "mixr.app.volume"
        case mixrAppMute = "mixr.app.mute"
        case mixrAppOutput = "mixr.app.output"
        case mixrOutputVolume = "mixr.output.volume"
        case mixrOutputMute = "mixr.output.mute"
        case page = "page"
        case system = "system"
        case shell = "script.shell"
        case appleScript = "script.applescript"
    }

    public var kind: Kind {
        switch self {
        case .openApp: return .openApp
        case .openURL: return .openURL
        case .keyboardShortcut: return .keyboardShortcut
        case .appleShortcut: return .appleShortcut
        case .mediaKey: return .mediaKey
        case .systemVolume: return .systemVolume
        case .systemMute: return .systemMute
        case .mixrAppVolume: return .mixrAppVolume
        case .mixrAppMute: return .mixrAppMute
        case .mixrAppOutput: return .mixrAppOutput
        case .mixrOutputVolume: return .mixrOutputVolume
        case .mixrOutputMute: return .mixrOutputMute
        case .page: return .page
        case .system: return .system
        case .shell: return .shell
        case .appleScript: return .appleScript
        }
    }

    /// Shell and AppleScript: off unless the user enables scripts (K4), off by default over
    /// VPN (security.md 9), and disabled when imported.
    public var isScript: Bool { kind == .shell || kind == .appleScript }

    /// Actions that take a number from the network (fader value or rotary delta). Only typed,
    /// built-in actions do; the number goes to an API, never into a command string (K3).
    public var acceptsValue: Bool {
        switch kind {
        case .systemVolume, .mixrAppVolume, .mixrOutputVolume: return true
        default: return false
        }
    }

    /// Control kinds this action can be bound to.
    public var supportedControlKinds: Set<ControlKind> {
        acceptsValue ? [.key, .fader, .rotary] : [.key]
    }

    /// "Confirm on Mac" default (K8): on only for irreversible system actions.
    public var confirmsOnMacByDefault: Bool {
        if case .system(let a) = self { return a.isIrreversible }
        return false
    }
}

public struct KeyboardShortcut: Codable, Equatable, Sendable {
    /// macOS virtual key code (kVK_*).
    public var keyCode: Int
    public var modifiers: Set<Modifier>

    public enum Modifier: String, Codable, Sendable, CaseIterable {
        case command, option, control, shift, function
    }

    public init(keyCode: Int, modifiers: Set<Modifier> = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    private enum CodingKeys: String, CodingKey { case keyCode, modifiers }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try c.decode(Int.self, forKey: .keyCode)
        modifiers = Set(try c.decodeIfPresent([Modifier].self, forKey: .modifiers) ?? [])
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(keyCode, forKey: .keyCode)
        // Sorted so the config file is stable across saves.
        try c.encode(modifiers.sorted { $0.rawValue < $1.rawValue }, forKey: .modifiers)
    }
}

public enum MediaKey: String, Codable, Sendable, CaseIterable {
    case playPause, next, previous
}

public enum PageTarget: Equatable, Sendable {
    case go(pageID: String)
    case back
}

public enum SystemAction: String, Codable, Sendable, CaseIterable {
    case shutDown, restart, logOut, quitAllApps, sleep, lockScreen

    /// These confirm on the Mac by default (K8, decision 2026-12-10).
    public var isIrreversible: Bool {
        switch self {
        case .shutDown, .restart, .logOut, .quitAllApps: return true
        case .sleep, .lockScreen: return false
        }
    }
}

extension Action: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, bundleID, url, shortcut, name, key, step, appID, outputUID, pageID, back,
             action, command, source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .type) {
        case .openApp: self = .openApp(bundleID: try c.decode(String.self, forKey: .bundleID))
        case .openURL: self = .openURL(try c.decode(String.self, forKey: .url))
        case .keyboardShortcut:
            self = .keyboardShortcut(try c.decode(KeyboardShortcut.self, forKey: .shortcut))
        case .appleShortcut: self = .appleShortcut(name: try c.decode(String.self, forKey: .name))
        case .mediaKey: self = .mediaKey(try c.decode(MediaKey.self, forKey: .key))
        case .systemVolume: self = .systemVolume(step: try c.decodeIfPresent(Double.self, forKey: .step))
        case .systemMute: self = .systemMute
        case .mixrAppVolume:
            self = .mixrAppVolume(appID: try c.decode(String.self, forKey: .appID),
                                  step: try c.decodeIfPresent(Double.self, forKey: .step))
        case .mixrAppMute: self = .mixrAppMute(appID: try c.decode(String.self, forKey: .appID))
        case .mixrAppOutput:
            self = .mixrAppOutput(appID: try c.decode(String.self, forKey: .appID),
                                  outputUID: try c.decodeIfPresent(String.self, forKey: .outputUID))
        case .mixrOutputVolume:
            self = .mixrOutputVolume(step: try c.decodeIfPresent(Double.self, forKey: .step))
        case .mixrOutputMute: self = .mixrOutputMute
        case .page:
            if try c.decodeIfPresent(Bool.self, forKey: .back) == true {
                self = .page(.back)
            } else {
                self = .page(.go(pageID: try c.decode(String.self, forKey: .pageID)))
            }
        case .system: self = .system(try c.decode(SystemAction.self, forKey: .action))
        case .shell: self = .shell(command: try c.decode(String.self, forKey: .command))
        case .appleScript: self = .appleScript(source: try c.decode(String.self, forKey: .source))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .type)
        switch self {
        case .openApp(let bundleID): try c.encode(bundleID, forKey: .bundleID)
        case .openURL(let url): try c.encode(url, forKey: .url)
        case .keyboardShortcut(let s): try c.encode(s, forKey: .shortcut)
        case .appleShortcut(let name): try c.encode(name, forKey: .name)
        case .mediaKey(let key): try c.encode(key, forKey: .key)
        case .systemVolume(let step), .mixrOutputVolume(let step):
            try c.encodeIfPresent(step, forKey: .step)
        case .mixrAppVolume(let appID, let step):
            try c.encode(appID, forKey: .appID)
            try c.encodeIfPresent(step, forKey: .step)
        case .mixrAppMute(let appID): try c.encode(appID, forKey: .appID)
        case .mixrAppOutput(let appID, let outputUID):
            try c.encode(appID, forKey: .appID)
            try c.encodeIfPresent(outputUID, forKey: .outputUID)
        case .page(.go(let pageID)): try c.encode(pageID, forKey: .pageID)
        case .page(.back): try c.encode(true, forKey: .back)
        case .system(let a): try c.encode(a, forKey: .action)
        case .shell(let command): try c.encode(command, forKey: .command)
        case .appleScript(let source): try c.encode(source, forKey: .source)
        case .systemMute, .mixrOutputMute: break
        }
    }
}
