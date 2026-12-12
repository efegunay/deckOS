import Foundation

/// The terminal app a `claude.newSession` key opens (security.md 5.18). A fixed list: the app is
/// chosen by bundle ID on the Mac, never by a name from the network (K2, K3).
public enum ClaudeTerminal: String, Codable, Sendable, CaseIterable {
    case terminal
    case iterm

    public var bundleID: String {
        switch self {
        case .terminal: return "com.apple.Terminal"
        case .iterm: return "com.googlecode.iterm2"
        }
    }

    public var displayName: String {
        switch self {
        case .terminal: return "Terminal"
        case .iterm: return "iTerm"
        }
    }
}

/// `claude.newSession`: a new Claude Code session with the deckOS channel, in a folder set on the
/// Mac (security.md 5.18). The command is fixed; the only value in the script is the folder from
/// the Mac's own config, single-quoted (K2, K3). The remote only says "key down" (K1).
public enum ClaudeNewSession {
    /// What `claude-deck` runs (security.md 5.16 "Setup"). Fixed text, no value in it.
    public static let command = "claude --dangerously-load-development-channels server:deckos"

    /// At most one new session per this many seconds, from all devices together (K8).
    public static let minimumInterval: Double = 5

    /// A folder in the config: an absolute path, `~` or `~/...`; 1...1024 bytes, no control
    /// characters (no line break can end the quoted string, K3). Whether it exists is checked at
    /// the press, on the Mac.
    public static func isValidFolder(_ folder: String) -> Bool {
        guard (1...1024).contains(folder.utf8.count),
              !folder.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return false }
        return folder.hasPrefix("/") || folder == "~" || folder.hasPrefix("~/")
    }

    /// The folder with `~` expanded against `home`; nil when the config has no valid folder.
    public static func resolvedFolder(_ folder: String?, home: String) -> String? {
        guard let folder else { return home }
        guard isValidFolder(folder) else { return nil }
        if folder == "~" { return home }
        if folder.hasPrefix("~/") { return home + folder.dropFirst() }
        return folder
    }

    /// The name the key shows under its title: the folder's last component, "Home" for the home
    /// folder. Taken from the config only (no disk access), at most 32 characters (as in 5.4).
    public static func label(_ folder: String?) -> String {
        guard let folder, folder != "~", folder != "~/" else { return "Home" }
        let name = folder.split(separator: "/").last.map(String.init) ?? folder
        guard !name.isEmpty, name != "~" else { return "Home" }
        return String(name.prefix(32))
    }

    /// `value` as one POSIX shell word: single quotes, a `'` written as `'\''`. Nothing inside
    /// single quotes is expanded, so the folder cannot run anything (K3).
    public static func quoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The one-shot `.command` script DeckHost writes and opens in the terminal app. It deletes
    /// itself first, goes to the folder (or stops), runs Claude Code with the deckOS channel and
    /// then leaves a login shell in that folder. `claude` is found on the user's own PATH, as when
    /// they type `claude-deck` (the alias does not exist in a script).
    public static func script(folder: String) -> String {
        """
        #!/bin/sh
        # Written by deckOS for one "New Session" key press (security.md 5.18). Deletes itself.
        rm -f -- "$0"
        cd -- \(quoted(folder)) || exit 1
        \(command)
        exec "${SHELL:-/bin/zsh}" -l

        """
    }
}
