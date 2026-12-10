import AppKit
import DeckCore
import Foundation

/// Files in `~/Library/Application Support/deckOS` (security.md 6): folder 0700, files 0600.
enum HostStore {
    static let grid = Grid(columns: 5, rows: 3)

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deckOS", isDirectory: true)
    }

    static var devicesURL: URL { folder.appendingPathComponent("devices.json") }
    static var configURL: URL { folder.appendingPathComponent("config.json") }

    /// `hostID` is not secret (it is in Bonjour TXT), so it lives in user defaults.
    static func hostID() -> String {
        let key = "hostID"
        if let id = UserDefaults.standard.string(forKey: key), DeckCrypto.isValidHostID(id) { return id }
        let id = DeckCrypto.newHostID()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    static func loadDevices() -> DeviceRegistry {
        guard let data = try? Data(contentsOf: devicesURL) else { return DeviceRegistry() }
        // An unreadable file is kept aside rather than overwritten; devices pair again.
        guard let registry = try? DeviceRegistry.decode(data) else {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = folder.appendingPathComponent("devices.unreadable.\(stamp).json")
            try? FileManager.default.moveItem(at: devicesURL, to: aside)
            return DeviceRegistry()
        }
        return registry
    }

    static func save(_ registry: DeviceRegistry) throws {
        try write(registry.encoded(), to: devicesURL)
    }

    /// The configuration, or a one-key default on first launch. There is no settings UI yet;
    /// edit `config.json` by hand and relaunch.
    static func loadConfig() -> HostConfig {
        if let data = try? Data(contentsOf: configURL), let config = try? HostConfig.decode(data),
           (try? config.validate(grid: grid)) != nil {
            return config
        }
        let config = HostConfig(pages: [PageConfig(pageID: UUID().uuidString, title: "Ana", controls: [
            ControlConfig(controlID: UUID().uuidString, kind: .key, col: 0, row: 0, title: "Hesap Makinesi",
                          action: .openApp(bundleID: "com.apple.calculator")),
        ])])
        if !FileManager.default.fileExists(atPath: configURL.path), let data = try? config.encoded() {
            try? write(data, to: configURL)
        }
        return config
    }

    /// Writes through a 0600 temp file and an atomic replace, so the file is never readable by
    /// others, not even for a moment.
    private static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let tmp = folder.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: url)
        }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Runs the actions this build supports. Only `app.open` (the thin slice); the bundle ID comes
/// from the Mac's config, never from the network (security.md K1, K3, section 5).
enum ActionRunner {
    static func run(_ action: Action, completion: @escaping (Bool) -> Void) {
        switch action {
        case .openApp(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return completion(false)
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                DispatchQueue.main.async { completion(error == nil) }
            }
        default:
            completion(false)
        }
    }
}
