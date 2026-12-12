import DeckCore
import Foundation

/// Installs DeckCore's `FLStudioMixer.script` for FL Studio (security.md 5.13): one fixed file in the
/// user's FL Studio data folder, written only when the user presses a button. Nothing from the
/// network or the config goes into it.
enum FLStudioScript {
    enum Failure: Error { case notInstalled }

    /// FL Studio's default user data folder on the Mac.
    static var userData: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Image-Line/FL Studio", isDirectory: true)
    }

    static func install() throws {
        let fm = FileManager.default
        // A folder FL Studio made: without it the script would go where nothing reads it. Listing
        // it (not `fileExists`) tells a missing folder from a refused Documents permission.
        do {
            _ = try fm.contentsOfDirectory(atPath: userData.appendingPathComponent("Settings").path)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw Failure.notInstalled
        }
        let folder = userData.appendingPathComponent("Settings/Hardware/\(FLStudioMixer.scriptFolder)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(FLStudioMixer.scriptName)
        let script = Data(FLStudioMixer.script.utf8)
        if fm.fileExists(atPath: url.path) {
            // One that cannot be read is not replaced either.
            let old = try Data(contentsOf: url)
            if old == script { return }
            // The user's own changes are kept next to it, in a new file each time; FL Studio only
            // reads `device_*.py`.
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
            return "FL Studio's folder was not found (Documents/Image-Line/FL Studio). Open FL Studio once, then try again."
        case let error as CocoaError where error.code == .fileReadNoPermission || error.code == .fileWriteNoPermission:
            return "deckOS may not write to Documents. Allow it in System Settings \u{2192} Privacy & Security "
                + "\u{2192} Files and Folders, then try again."
        default:
            return "Could not install the script: \(error.localizedDescription)"
        }
    }
}
