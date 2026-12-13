import DeckCore
import Foundation

/// The Antigravity part of the setup window (security.md 5.21): writes the
/// `deckos-antigravity-hook` script and, after the user saw the diff and pressed the button, adds
/// the deckOS hooks to `~/.gemini/config/hooks.json` (DeckCore `AntigravityHooks`).
enum AntigravitySetup {
    struct Check: Equatable {
        var plan: ClaudeSettings.Plan?
        var error: String?
        /// The hook script exists with this build's text.
        var scriptCurrent = false
        /// Antigravity app, CLI, or `~/.gemini/antigravity` exists on this Mac.
        var antigravityFound = false
        var diff: [ClaudeSettings.DiffLine] = []
        var checked = false

        var isSetUp: Bool { error == nil && plan?.unchanged == true && scriptCurrent }
    }

    static var scriptURL: URL {
        ClaudeBridge.scriptURL.deletingLastPathComponent().appendingPathComponent(AntigravityHooks.scriptName)
    }

    /// `~/.gemini/config/hooks.json`.
    static var hooksURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/config/hooks.json")
    }

    /// Fixed install paths only; no shell, no PATH search (security.md 5.21, K3).
    static let installCandidates = [
        "/Applications/Antigravity.app",
        "/Applications/Antigravity IDE.app",
        "~/.gemini/antigravity",
        "/opt/homebrew/bin/agy",
        "/usr/local/bin/agy",
        "~/.local/bin/agy",
    ]

    static func isInstalled() -> Bool {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        return installCandidates.contains { candidate in
            let path = candidate.hasPrefix("~/") ? home + candidate.dropFirst(1) : candidate
            return fm.fileExists(atPath: path)
        }
    }

    static func check() -> Check {
        var check = Check(checked: true)
        check.antigravityFound = isInstalled()
        check.scriptCurrent = (try? Data(contentsOf: scriptURL)) == Data(AntigravityHooks.script.utf8)
            && FileManager.default.isExecutableFile(atPath: scriptURL.path)
        do {
            let current = try SafeFileWrite.read(hooksURL, maxBytes: AntigravityHooks.maxBytes)
            let plan = try AntigravityHooks.plan(current: current, scriptPath: scriptURL.path)
            check.plan = plan
            if !plan.unchanged { check.diff = ClaudeSettings.diff(plan.oldText, plan.newText) }
        } catch {
            check.error = describe(error)
        }
        return check
    }

    /// Writes the script (0700), then the planned hooks.json: only if the file still has the text
    /// the user saw, a 0600 backup first. Returns the backup path, if any.
    static func apply(_ plan: ClaudeSettings.Plan) throws -> String? {
        guard (try SafeFileWrite.read(hooksURL, maxBytes: AntigravityHooks.maxBytes) ?? "") == plan.oldText else {
            throw SafeFileWrite.Failure.changed
        }
        try installScript()
        if plan.unchanged { return nil }
        return try SafeFileWrite.replace(hooksURL, expected: plan.oldText, with: plan.newText,
                                         maxBytes: AntigravityHooks.maxBytes)
    }

    static func installScript() throws {
        let fm = FileManager.default
        let dir = scriptURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(AntigravityHooks.script.utf8).write(to: scriptURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ClaudeSettings.MergeError.badJSON:
            return "~/.gemini/config/hooks.json is not valid JSON; fix it first."
        case ClaudeSettings.MergeError.notAnObject:
            return "~/.gemini/config/hooks.json is not a JSON object."
        case ClaudeSettings.MergeError.tooLarge:
            return "~/.gemini/config/hooks.json is larger than 1 MB."
        case SafeFileWrite.Failure.changed:
            return "hooks.json changed since it was shown; check the new change."
        case SafeFileWrite.Failure.notAFile:
            return "~/.gemini/config/hooks.json is not a regular file."
        case SafeFileWrite.Failure.notText:
            return "~/.gemini/config/hooks.json is not UTF-8 text."
        case SafeFileWrite.Failure.writeFailed(let code):
            return "Could not write hooks.json: \(String(cString: strerror(code)))"
        default:
            return "Could not set up Antigravity: \(error.localizedDescription)"
        }
    }
}
