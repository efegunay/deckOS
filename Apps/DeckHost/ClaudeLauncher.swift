import AppKit
import DeckCore
import Foundation
import os

/// Runs `claude.newSession` (security.md 5.18): writes a one-shot `.command` script with a fixed
/// command and the folder from the Mac's own config, then opens it in Terminal or iTerm with
/// Launch Services. No shell runs here, no Apple Event is sent, and nothing from the network is
/// in the script (K1, K2, K3). Main queue only.
enum ClaudeLauncher {
    private static let log = Logger(subsystem: "com.efegunay.deckos.host", category: "claude-launch")
    static let scriptPrefix = "new-session-"
    static let scriptSuffix = ".command"

    /// `~/Library/Application Support/deckOS/run`, the same 0700 folder as the sockets (5.5, 5.16).
    static var runDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/deckOS/run", isDirectory: true)
    }

    static func launch(folder: String?, terminal: ClaudeTerminal, completion: @escaping (Bool) -> Void) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var isDir: ObjCBool = false
        guard let path = ClaudeNewSession.resolvedFolder(folder, home: home),
              FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            log.error("claude.newSession failed: folder not found")
            return completion(false)
        }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminal.bundleID) else {
            log.error("claude.newSession failed: \(terminal.displayName, privacy: .public) not installed")
            return completion(false)
        }
        removeStaleScripts()
        guard let script = writeScript(ClaudeNewSession.script(folder: path)) else {
            log.error("claude.newSession failed: could not write the script")
            return completion(false)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([script], withApplicationAt: app, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if error != nil {
                    try? FileManager.default.removeItem(at: script)
                    log.error("claude.newSession failed: could not open the terminal")
                    return completion(false)
                }
                // The folder is not logged (security.md 11).
                log.notice("claude.newSession opened in \(terminal.displayName, privacy: .public)")
                // A terminal that accepted the file but never ran it: removed after a minute, not
                // left for later (security.md 5.18).
                DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
                    try? FileManager.default.removeItem(at: script)
                }
                completion(true)
            }
        }
    }

    /// Creates the script as a new file (never through a link or over another file), 0700, in a
    /// 0700 folder of this user.
    private static func writeScript(_ text: String) -> URL? {
        let dir = runDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            return nil
        }
        var info = stat()
        guard lstat(dir.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else {
            return nil
        }
        _ = chmod(dir.path, 0o700)
        let url = dir.appendingPathComponent(scriptPrefix + UUID().uuidString + scriptSuffix)
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o700)
        guard fd >= 0 else { return nil }
        let data = Array(text.utf8)
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        let closed = close(fd)
        guard written == data.count, closed == 0 else {
            unlink(url.path)
            return nil
        }
        return url
    }

    /// A script deletes itself when the terminal runs it; one the terminal never ran (closed at
    /// once, refused) is removed after a minute.
    private static func removeStaleScripts() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: runDirectory.path) else { return }
        let cutoff = Date().addingTimeInterval(-60)
        for name in names where name.hasPrefix(scriptPrefix) && name.hasSuffix(scriptSuffix) {
            let url = runDirectory.appendingPathComponent(name)
            if let date = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date, date < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }
}
