import DeckCore
import Foundation

/// The Codex part of the setup window (security.md 5.15): writes the `deckos-codex-hook` script
/// and, after the user saw the diff and pressed the button, adds the deckOS hooks to
/// `~/.codex/hooks.json` (DeckCore `CodexHooks`). Codex then asks the user to trust the new hooks
/// with `/hooks`; until then it skips them.
enum CodexSetup {
    struct Check: Equatable {
        var plan: ClaudeSettings.Plan?
        var error: String?
        /// The hook script exists with this build's text.
        var scriptCurrent = false
        /// The Codex CLI is at a known path, or `~/.codex` exists (Codex has run on this Mac).
        var codexFound = false
        var diff: [ClaudeSettings.DiffLine] = []
        var checked = false

        var isSetUp: Bool { error == nil && plan?.unchanged == true && scriptCurrent }
    }

    static var scriptURL: URL {
        ClaudeBridge.scriptURL.deletingLastPathComponent().appendingPathComponent(CodexHooks.scriptName)
    }

    /// `~/.codex/hooks.json`. A GUI app does not see `CODEX_HOME`, so the default folder is used.
    static var hooksURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/hooks.json")
    }

    /// True when the Codex CLI exists at a known path, `~/.codex` exists, or `Codex.app` is installed.
    /// Fixed paths only; no shell, no PATH search (security.md 5.15, K3).
    static func isInstalled() -> Bool {
        if CodexUsageMonitor.executable() != nil { return true }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let codexHome = fm.fileExists(atPath: hooksURL.deletingLastPathComponent().path, isDirectory: &isDir)
            && isDir.boolValue
        return codexHome || fm.fileExists(atPath: "/Applications/Codex.app")
    }

    static func check() -> Check {
        var check = Check(checked: true)
        check.codexFound = isInstalled()
        check.scriptCurrent = (try? Data(contentsOf: scriptURL)) == Data(CodexHooks.script.utf8)
            && FileManager.default.isExecutableFile(atPath: scriptURL.path)
        do {
            let plan = try CodexHooks.plan(current: try SafeFileWrite.read(hooksURL, maxBytes: CodexHooks.maxBytes),
                                           scriptPath: scriptURL.path)
            check.plan = plan
            if !plan.unchanged { check.diff = ClaudeSettings.diff(plan.oldText, plan.newText) }
        } catch {
            check.error = describe(error)
        }
        return check
    }

    /// Writes the script (0700), then the planned hooks.json the way the Claude settings are
    /// written: only if the file still has the text the user saw, a 0600 backup first. Returns
    /// the backup path, if any.
    static func apply(_ plan: ClaudeSettings.Plan) throws -> String? {
        guard (try SafeFileWrite.read(hooksURL, maxBytes: CodexHooks.maxBytes) ?? "") == plan.oldText else {
            throw SafeFileWrite.Failure.changed
        }
        try installScript()
        if plan.unchanged { return nil }
        return try SafeFileWrite.replace(hooksURL, expected: plan.oldText, with: plan.newText,
                                         maxBytes: CodexHooks.maxBytes)
    }

    static func installScript() throws {
        let fm = FileManager.default
        let dir = scriptURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(CodexHooks.script.utf8).write(to: scriptURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ClaudeSettings.MergeError.badJSON: return "~/.codex/hooks.json is not valid JSON; fix it first."
        case ClaudeSettings.MergeError.notAnObject: return "~/.codex/hooks.json is not a JSON object."
        case ClaudeSettings.MergeError.tooLarge: return "~/.codex/hooks.json is larger than 1 MB."
        case SafeFileWrite.Failure.changed: return "hooks.json changed since it was shown; check the new change."
        case SafeFileWrite.Failure.notAFile: return "~/.codex/hooks.json is not a regular file."
        case SafeFileWrite.Failure.notText: return "~/.codex/hooks.json is not UTF-8 text."
        case SafeFileWrite.Failure.writeFailed(let code):
            return "Could not write hooks.json: \(String(cString: strerror(code)))"
        default: return "Could not set up Codex: \(error.localizedDescription)"
        }
    }
}

/// Reads and replaces a small text file the user owns (Codex's hooks.json), with the rules of the
/// Claude settings write (security.md 5.2): a symlink is followed and kept, a missing symlink
/// target, a non-regular file, a file over `maxBytes` or one that is not UTF-8 is refused; the new
/// text is written only if the file still has the text the user saw, after a 0600 backup, through
/// a 0600 temporary file renamed over it, keeping the file's mode.
enum SafeFileWrite {
    enum Failure: Error { case changed, notAFile, notText, writeFailed(Int32) }

    /// The file's text, or nil when there is none.
    static func read(_ url: URL, maxBytes: Int) throws -> String? {
        let fm = FileManager.default
        let real = url.resolvingSymlinksInPath()
        guard fm.fileExists(atPath: url.path) else {
            if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil { throw Failure.notAFile }
            return nil
        }
        let attributes = try fm.attributesOfItem(atPath: real.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw Failure.notAFile }
        if let size = attributes[.size] as? NSNumber, size.intValue > maxBytes {
            throw ClaudeSettings.MergeError.tooLarge
        }
        guard let text = String(data: try Data(contentsOf: real), encoding: .utf8) else { throw Failure.notText }
        return text
    }

    /// Replaces the file's text `expected` (nil or "" = no file) with `text`. Returns the backup.
    static func replace(_ url: URL, expected: String, with text: String, maxBytes: Int) throws -> String? {
        let fm = FileManager.default
        let current = try read(url, maxBytes: maxBytes)
        guard (current ?? "") == expected else { throw Failure.changed }
        let real = url.resolvingSymlinksInPath()
        let folder = real.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var mode = 0o600
        var backup: String?
        if current != nil {
            mode = (try fm.attributesOfItem(atPath: real.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o600
            let base = ClaudeSettings.backupName(url.path, date: Date())
            var name = base, n = 1
            while fm.fileExists(atPath: name) {
                n += 1
                name = "\(base)-\(n)"
            }
            try fm.copyItem(atPath: real.path, toPath: name)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: name)
            backup = name
        }
        let tmp = folder.appendingPathComponent(".hooks-deckos-\(UUID().uuidString)")
        let fd = open(tmp.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else { throw Failure.writeFailed(errno) }
        let bytes = Array(text.utf8)
        let written = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        let failed = written != bytes.count || fchmod(fd, mode_t(mode & 0o777)) != 0 || fsync(fd) != 0
        let code = errno
        close(fd)
        if failed {
            try? fm.removeItem(at: tmp)
            throw Failure.writeFailed(code == 0 ? EIO : code)
        }
        // Checked again right before the swap, so a save in between is never overwritten.
        let now: String?
        do { now = try read(url, maxBytes: maxBytes) } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
        guard (now ?? "") == expected else {
            try? fm.removeItem(at: tmp)
            throw Failure.changed
        }
        guard rename(tmp.path, real.path) == 0 else {
            let code = errno
            try? fm.removeItem(at: tmp)
            throw Failure.writeFailed(code)
        }
        return backup
    }
}
