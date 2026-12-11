import AppKit
import Security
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

    /// Reads `config.json` at launch (format: docs/config.md). Only a missing file is a first
    /// launch: the example layout is written. A file that exists but cannot be read (no
    /// permission, a folder), decode or validate is left untouched; the example layout is used
    /// in memory and `error` says what is wrong, for the menu. Reload uses `readConfigFile()`.
    static func loadConfig() -> (config: HostConfig, error: String?) {
        let data: Data
        do {
            data = try Data(contentsOf: configURL)
        } catch {
            let config = exampleConfig()
            let missing = (error as? CocoaError)?.code == .fileReadNoSuchFile
                && !FileManager.default.fileExists(atPath: configURL.path)
            guard missing else { return (config, describe(error)) }
            if let data = try? config.encoded() { try? write(data, to: configURL) }
            return (config, nil)
        }
        do {
            let config = try HostConfig.decode(data)
            try config.validate(grid: grid)
            return (config, nil)
        } catch {
            return (exampleConfig(), describe(error))
        }
    }

    /// Reads and validates the file itself, with no fallback: a missing, unreadable or invalid
    /// file throws, so a menu switch never writes over a file it could not load.
    static func readConfigFile() throws -> HostConfig {
        let config = try HostConfig.decode(Data(contentsOf: configURL))
        try config.validate(grid: grid)
        return config
    }

    /// Writes `config.json` (a setting changed from the menu). The file is rewritten in the
    /// canonical format (sorted keys); unknown fields are not kept.
    static func saveConfig(_ config: HostConfig) throws {
        try write(config.encoded(), to: configURL)
    }

    /// The first-launch layout: a few apps, two shortcuts and two system actions. Apple
    /// Shortcuts are left out because their names are the user's own (see docs/config.md).
    static func exampleConfig() -> HostConfig {
        func key(_ id: String, _ col: Int, _ row: Int, _ title: String, _ action: Action) -> ControlConfig {
            ControlConfig(controlID: id, kind: .key, col: col, row: row, title: title, action: action)
        }
        return HostConfig(pages: [
            PageConfig(pageID: "main", title: "Ana", controls: [
            key("safari", 0, 0, "Safari", .openApp(bundleID: "com.apple.Safari")),
            key("finder", 1, 0, "Finder", .openApp(bundleID: "com.apple.finder")),
            key("notes", 2, 0, "Notlar", .openApp(bundleID: "com.apple.Notes")),
            key("music", 3, 0, "Müzik", .openApp(bundleID: "com.apple.Music")),
            key("calculator", 4, 0, "Hesap Makinesi", .openApp(bundleID: "com.apple.calculator")),
            // kVK_Space = 49, kVK_ANSI_4 = 21.
            key("spotlight", 0, 1, "Spotlight",
                .keyboardShortcut(KeyboardShortcut(keyCode: 49, modifiers: [.command]))),
            key("screenshot", 1, 1, "Ekran görüntüsü",
                .keyboardShortcut(KeyboardShortcut(keyCode: 21, modifiers: [.command, .shift]))),
            key("media", 0, 2, "Medya ›", .page(.go(pageID: "media"))),
            key("apps", 1, 2, "Uygulamalar ›", .page(.go(pageID: "apps"))),
            key("audio", 2, 2, "Ses ›", .page(.go(pageID: "audio"))),
            key("lock", 3, 2, "Ekranı kilitle", .system(.lockScreen)),
            key("sleep", 4, 2, "Uyku", .system(.sleep)),
            ]),
            // Page keys switch only the iPad's view (protocol.md 7.3); media keys need
            // Accessibility (security.md 10).
            PageConfig(pageID: "media", title: "Medya", controls: [
                key("media-back", 0, 0, "‹ Geri", .page(.back)),
                key("media-prev", 1, 1, "Önceki", .mediaKey(.previous)),
                key("media-play", 2, 1, "Oynat/Duraklat", .mediaKey(.playPause)),
                key("media-next", 3, 1, "Sonraki", .mediaKey(.next)),
                key("media-down", 1, 2, "Ses −", .mediaKey(.volumeDown)),
                key("media-mute", 2, 2, "Sessiz", .mediaKey(.mute)),
                key("media-up", 3, 2, "Ses +", .mediaKey(.volumeUp)),
            ]),
            // Generated from open apps and Mixr's audio list (protocol.md 7.5).
            PageConfig(pageID: "apps", title: "Uygulamalar", controls: [], dynamic: .apps),
            PageConfig(pageID: "audio", title: "Ses", controls: [], dynamic: .audio),
        ])
    }

    /// A short, user-facing reason for a bad `config.json`.
    static func describe(_ error: Error) -> String {
        switch error {
        case ConfigError.unsupportedSchemaVersion(let v): return "Desteklenmeyen schemaVersion: \(v)"
        case ConfigError.duplicateControlID(let id): return "controlID iki kez var: \(id)"
        case ConfigError.duplicatePageID(let id): return "pageID iki kez var: \(id)"
        case ConfigError.emptyPages: return "Hiç sayfa yok"
        case ConfigError.actionNotSupported(let id, _): return "Bu eylem bu kontrol tipine bağlanamaz: \(id)"
        case ConfigError.controlOutsideGrid(let id): return "Kontrol ızgaranın dışında (5×3): \(id)"
        case ConfigError.unknownPage(let id, let page): return "\(id) bilinmeyen sayfaya gidiyor: \(page)"
        case ConfigError.invalidAction(let id): return "Eylem alanı hatalı: \(id)"
        case ConfigError.dynamicPageHasControls(let id): return "Dinamik sayfada controls olamaz: \(id)"
        case ConfigError.duplicateDynamicPage(let kind): return "Aynı dinamik sayfa iki kez var: \(kind.rawValue)"
        case ConfigError.reservedID(let id): return "deckos. ile başlayan kimlikler ayrılmış: \(id)"
        case ConfigError.gridTooSmallForDynamicPage: return "Dinamik sayfa için ızgara çok küçük"
        case ConfigError.dashboardNeedsKey(let id): return "show yalnızca key kontrollerinde olabilir: \(id)"
        case ConfigError.invalidStack(let page, let stack):
            return "Yığın kurallara uymuyor (\(page) sayfası, \(stack)): 2-6 key, aynı hücre, başka kontrol girmez"
        case ConfigError.invalidPush(let id):
            return "push kutucuğu hatalı (\(id)): \"show\": \"push\" ve küçük harf/rakam/- ad gerekir; vpn yalnızca push'ta"
        case is DecodingError: return "JSON okunamadı ya da bir alan eksik/hatalı"
        case let error as CocoaError where error.code == .fileReadNoSuchFile: return "config.json bulunamadı"
        // A folder in its place may also report "no permission"; one message covers both.
        case let error as CocoaError where error.isFileError:
            return "config.json okunamadı: okuma izni yok ya da dosya değil"
        default: return error.localizedDescription
        }
    }

    /// `push-auth`: the push token as a header line for `curl -H @file` (security.md 5.11).
    static var pushAuthURL: URL { folder.appendingPathComponent("push-auth") }

    /// The push token, written on first use; `renew` writes a new one. Nil if no random bytes
    /// or the file cannot be written (pushes then get 401).
    static func pushToken(renew: Bool = false) -> String? {
        if !renew, let text = try? String(contentsOf: pushAuthURL, encoding: .utf8),
           let token = PushEndpoint.token(fromAuthFile: text) {
            // Keep the file private even if someone loosened it (security.md 5.11).
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pushAuthURL.path)
            return token
        }
        var bytes = Data(count: PushEndpoint.tokenBytes)
        let ok = bytes.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, PushEndpoint.tokenBytes, $0.baseAddress!) == errSecSuccess
        }
        guard ok else { return nil }
        let token = PushEndpoint.encodeToken(bytes)
        do {
            try write(Data(PushEndpoint.authFileContents(token: token).utf8), to: pushAuthURL)
        } catch {
            return nil
        }
        return token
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
