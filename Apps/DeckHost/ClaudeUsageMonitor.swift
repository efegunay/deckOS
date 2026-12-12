import DeckCore
import Foundation

/// Reads what the Claude Code statusline bridge writes and keeps `ClaudeUsage` current
/// (protocol.md 7.6, security.md 5.2). The files are untrusted: size-capped, parsed by
/// `ClaudeStatusSample.parse`, and only numbers and the model name are kept.
final class ClaudeUsageMonitor {
    /// Called on the main queue when the usage changed.
    var onChange: (ClaudeUsage) -> Void = { _ in }
    private(set) var usage: ClaudeUsage?
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.efegunay.deckos.host.claude", qos: .utility)

    /// At most this many of the newest files are read per pass.
    static let maxFiles = 32
    /// Files older than this are ignored (the weekly window is the longest we show).
    static let maxAge: Double = 8 * 86_400

    /// `~/Library/Application Support/deckOS/claude`, 0700; the bridge writes one file per
    /// Claude Code session here.
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deckOS/claude", isDirectory: true)
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.poll() }
        t.resume()
        timer = t
    }

    private func poll() {
        let now = Date().timeIntervalSince1970
        let new = ClaudeUsage(samples: Self.readSamples(now: now), now: now)
        DispatchQueue.main.async { [weak self] in
            guard let self, new != self.usage else { return }
            self.usage = new
            self.onChange(new)
        }
    }

    static func readSamples(now: Double) -> [ClaudeStatusSample] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys:
                [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles])
        else { return [] }
        let files: [(URL, Double)] = urls.compactMap { url in
            guard url.pathExtension == "json",
                  let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  v.isRegularFile == true, let date = v.contentModificationDate,
                  (v.fileSize ?? .max) <= ClaudeStatusSample.maxBytes else { return nil }
            let t = date.timeIntervalSince1970
            return now - t <= maxAge ? (url, t) : nil
        }
        return files.sorted { $0.1 > $1.1 }.prefix(maxFiles).compactMap { url, t in
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                  var sample = ClaudeStatusSample.parse(data, updatedAt: t) else { return nil }
            // The file name's session id matches the session list's sessions, on the Mac only
            // (security.md 5.4); `unknown.json` matches none.
            sample.sessionID = ClaudeStatusSample.sessionID(fileName: url.lastPathComponent)
            return sample
        }
    }
}

/// The statusline bridge: a small `/bin/sh` script that Claude Code runs as its status line
/// (security.md 5.2). It stores the JSON Claude Code passes on stdin in a 0600 file named after
/// the session, then passes it to the user's own status line command, if any, so
/// the terminal looks the same.
enum ClaudeBridge {
    static var scriptURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deckOS/bin/deckos-claude-bridge")
    }

    /// The script. It never interprets the JSON; DeckHost parses it.
    static let script = """
    #!/bin/sh
    # deckOS: Claude Code status line bridge (security.md 5.2). Usage in ~/.claude/settings.json:
    #   "statusLine": {"type": "command", "command": "<this file> ['<your own status line command>']"}
    umask 077
    dir="$HOME/Library/Application Support/deckOS/claude"
    mkdir -p "$dir"
    input=$(head -c 65536)
    # One file per session. Only letters, digits and "-" are kept, so the name stays in $dir.
    sid=$(printf '%s' "$input" | sed -n 's/.*"session_id" *: *"\\([A-Za-z0-9-]\\{1,64\\}\\)".*/\\1/p' | head -n 1)
    [ -n "$sid" ] || sid=unknown
    tmp="$dir/.$sid.$$.tmp"
    printf '%s' "$input" > "$tmp" && mv -f "$tmp" "$dir/$sid.json"
    if [ -n "$1" ]; then
      printf '%s' "$input" | /bin/sh -c "$1"
    fi

    """

    /// Claude Code settings that send its token metrics to `OTLPReceiver` every 10 s
    /// (Claude Code monitoring docs; security.md 5.3). Logs and prompts are not exported.
    static let telemetryEnv: [(String, String)] = [
        ("CLAUDE_CODE_ENABLE_TELEMETRY", "1"),
        ("OTEL_METRICS_EXPORTER", "otlp"),
        ("OTEL_EXPORTER_OTLP_METRICS_PROTOCOL", "http/json"),
        ("OTEL_EXPORTER_OTLP_METRICS_ENDPOINT", "http://127.0.0.1:\(OTLPReceiver.port)/v1/metrics"),
        ("OTEL_METRIC_EXPORT_INTERVAL", "10000"),
    ]

    /// Claude Code events that feed the session list (security.md 5.4).
    static let hookEvents = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                             "Notification", "Stop", "SessionEnd"]

    static var hookScriptURL: URL {
        scriptURL.deletingLastPathComponent().appendingPathComponent("deckos-claude-hook")
    }

    /// The hook command (security.md 5.4). A command hook, not an HTTP hook: whatever listens on
    /// 127.0.0.1:4318 never sees prompts, commands or tool data, and its answer can never reach
    /// Claude Code as a hook decision. The script picks out four fields with plutil, sends only
    /// them (and the time the hook ran), prints nothing and always exits 0. For the chat view
    /// it also passes `UserPromptSubmit`, `Stop` and `SessionStart` input to `run/claude.sock` (security.md
    /// 5.16); both sends together stay under the 3 s hook timeout. Raw string: no Swift
    /// escapes inside.
    static let hookScript = #"""
    #!/bin/sh
    # deckOS: Claude Code hook -> DeckHost session list (security.md 5.4). Prints nothing.
    # When Claude Code ran the hook, taken first: async tool hooks can reach DeckHost late,
    # and DeckHost orders them by this time.
    t=$(/bin/date +%s)
    case "$t" in ''|*[!0-9]*) t=0 ;; esac
    body=$(head -c 1048576)
    cat >/dev/null  # drain anything past 1 MiB so Claude Code never sees a broken pipe
    get() { printf '%s' "$body" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null; }
    sid=$(get session_id); ev=$(get hook_event_name); nt=$(get notification_type); cwd=$(get cwd)
    # If plutil cannot read the body (cut at 1 MiB, or a value it rejects), fall back to sed
    # for the two fields the session list cannot do without.
    pick() { printf '%s' "$body" | sed -n "s/.*\"$1\" *: *\"\([A-Za-z0-9-]\{1,64\}\)\".*/\1/p" | head -n 1; }
    [ -n "$sid" ] || sid=$(pick session_id)
    [ -n "$ev" ] || ev=$(pick hook_event_name)
    case "$sid" in ''|*[!A-Za-z0-9-]*) exit 0 ;; esac
    case "$ev" in ''|*[!A-Za-z]*) exit 0 ;; esac
    case "$nt" in *[!a-z_]*) nt="" ;; esac
    # Folder name only; control characters, quotes and backslashes dropped (no JSON escaping
    # needed). DeckHost cuts it to 32 characters.
    folder=$(basename -- "${cwd:-/}" | tr -d '\000-\037"\\')
    json=$(printf '{"session_id":"%s","hook_event_name":"%s","notification_type":"%s","cwd":"%s","time":%s}' \
      "$sid" "$ev" "$nt" "$folder" "$t")
    # Chat view (security.md 5.16): the prompt and Claude's end-of-turn answer go only over the
    # user-only Unix socket, after the same folder and socket checks as the permission hook.
    # These events are synchronous (3 s): each send gets at most 1 s. SessionStart carries no
    # text; it ties the session to its process for "Write" in the session detail.
    m=2
    case "$ev" in
      UserPromptSubmit|Stop|SessionStart)
        m=1
        dir="$HOME/Library/Application Support/deckOS/run"
        sock="$dir/claude.sock"
        if [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ] && [ -S "$sock" ] && [ ! -L "$sock" ] && [ -O "$sock" ]; then
          printf '%s' "$body" | /usr/bin/curl -s -m 1 --unix-socket "$sock" -H 'Content-Type: application/json' \
            -H 'Expect:' --data-binary @- -o /dev/null http://localhost/v1/chat >/dev/null 2>&1
        fi
        ;;
    esac
    /usr/bin/curl -s -m "$m" -o /dev/null -H 'Content-Type: application/json' \
      --data-binary "$json" http://127.0.0.1:4318/v1/claude/hooks >/dev/null 2>&1
    exit 0

    """#

    /// The Claude Code permission hook (security.md 5.5): sends the hook input to DeckHost's
    /// Unix socket and prints the fixed allow/deny JSON only for DeckHost's answer. The script
    /// text lives in DeckCore (`ClaudePermission.hookScript`) so Linux CI tests it.
    static var permissionScriptURL: URL {
        scriptURL.deletingLastPathComponent().appendingPathComponent("deckos-claude-permission")
    }

    /// Per-tool-call events: they run in the background (`"async": true`) so Claude Code never
    /// waits for the script on a tool call; the other events stay synchronous and in order (security.md 5.4).
    static let asyncHookEvents: Set<String> = ["PreToolUse", "PostToolUse"]

    /// The `hooks` block for settings.json: every session-list event runs the hook script (3 s
    /// timeout; `PreToolUse`/`PostToolUse` async, bounded by curl's 2 s); `PermissionRequest`
    /// for the allow-listed tools runs the permission script synchronously with a 70 s timeout
    /// and no `onFailure`, so a timeout or error leaves the terminal prompt (security.md 5.5).
    static var hooksJSON: String {
        let command = "'\(hookScriptURL.path)'"
        var entries = hookEvents.map {
            let mode = asyncHookEvents.contains($0) ? "\"async\": true" : "\"timeout\": 3"
            return "    \"\($0)\": [{ \"hooks\": [{ \"type\": \"command\", "
                + "\"command\": \"\(command)\", \(mode) }] }]"
        }
        entries.append("    \"PermissionRequest\": [{ \"matcher\": \"\(ClaudePermission.matcher)\", "
            + "\"hooks\": [{ \"type\": \"command\", \"command\": \"'\(permissionScriptURL.path)'\", "
            + "\"timeout\": \(ClaudePermission.hookTimeoutSeconds) }] }]")
        return "\"hooks\": {\n" + entries.joined(separator: ",\n") + "\n}"
    }

    /// Writes the scripts (0700) and returns the `statusLine`, `env` and `hooks` settings to paste.
    static func install() throws -> String {
        let fm = FileManager.default
        let dir = scriptURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: ClaudeUsageMonitor.folder, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try Data(script.utf8).write(to: scriptURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
        try Data(hookScript.utf8).write(to: hookScriptURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: hookScriptURL.path)
        try Data(ClaudePermission.hookScript.utf8).write(to: permissionScriptURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: permissionScriptURL.path)
        return settings
    }

    /// The `statusLine`, `env` and `hooks` settings to paste inside the outermost `{ }`.
    static var settings: String {
        let env = telemetryEnv.map { "    \"\($0.0)\": \"\($0.1)\"" }.joined(separator: ",\n")
        return """
        "statusLine": { "type": "command", "command": "'\(scriptURL.path)'" },
        "env": {
        \(env)
        },
        \(hooksJSON)
        """
    }

    // MARK: Command line (scripts/setup.sh)

    /// `DeckHost --install-claude-bridge` writes the scripts like "Set Up…";
    /// `--claude-bridge-settings` writes nothing. Both print the settings as one JSON object for
    /// scripts/claude-settings.py to merge into `~/.claude/settings.json` after the user agrees
    /// (security.md 5.2). The setup window (SetupAssistant.swift) writes it only on the user's button.
    static let installArgument = "--install-claude-bridge"
    static let settingsArgument = "--claude-bridge-settings"

    static func runCommandLine(_ argument: String) -> Never {
        do {
            let text = argument == installArgument ? try install() : settings
            print("{\n" + text + "\n}")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Could not write the bridge: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
