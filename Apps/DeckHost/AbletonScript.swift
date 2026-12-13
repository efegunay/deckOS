import DeckCore
import Foundation

/// Installs DeckCore's `AbletonLive.script` for Ableton Live (security.md 5.13): one fixed file in the
/// user's Live User Library, written only when the user presses a button. Nothing from the network or
/// the config goes into it.
enum AbletonScript {
    enum Failure: Error { case notInstalled }

    /// Live's folder in Music; it makes the default User Library there at first launch.
    static var abletonFolder: URL {
        FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ableton", isDirectory: true)
    }

    static func install() throws {
        let fm = FileManager.default
        // A folder Live made: without it the script would go where nothing reads it. Listing it (not
        // `fileExists`) tells a missing folder from a refused permission.
        do {
            _ = try fm.contentsOfDirectory(atPath: abletonFolder.path)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw Failure.notInstalled
        }
        let folder = abletonFolder.appendingPathComponent("User Library/Remote Scripts/\(AbletonLive.scriptFolder)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(AbletonLive.scriptName)
        let script = Data(AbletonLive.script.utf8)
        if fm.fileExists(atPath: url.path) {
            // One that cannot be read is not replaced either.
            let old = try Data(contentsOf: url)
            if old == script { return }
            // The user's own changes are kept next to it, in a new file each time; Live only reads
            // `__init__.py` and the modules it imports.
            let backups = sequence(first: 1) { $0 + 1 }.lazy
                .map { url.appendingPathExtension($0 == 1 ? "bak" : "bak\($0)") }
            let backup = backups.first { !fm.fileExists(atPath: $0.path) }
            if let backup { try old.write(to: backup, options: .withoutOverwriting) }
        }
        try script.write(to: url, options: .atomic)
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case Failure.notInstalled:
            return "Ableton Live's folder was not found (Music/Ableton). Open Live once, then try again."
        case let error as CocoaError where error.code == .fileReadNoPermission || error.code == .fileWriteNoPermission:
            return "deckOS may not write to the Music folder. Allow it in System Settings \u{2192} Privacy & Security "
                + "\u{2192} Files and Folders, then try again."
        default:
            return "Could not install the script: \(error.localizedDescription)"
        }
    }
}
