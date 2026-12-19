import Foundation

// Codex sessions and tokens on the Codex page (protocol.md 7.6, security.md 5.15): Codex's command
// hooks (`~/.codex/hooks.json`) run `deckos-codex-hook`, which posts a few fields to DeckHost's
// local listener (127.0.0.1:4318, `POST /v1/codex/hooks`). Like Claude's session list (security.md
// 5.4), only the session id, the event name, the last path component of `cwd`, the model name and
// the token counts of a model request are sent; prompts, tool input, the last assistant message and
// `transcript_path` are never read by the script.

/// What differs between the agents whose hooks feed a page (Codex, Antigravity): event names
/// and token series. Parsing, token usage and activity are shared (`AgentHook`, `AgentActivity`).
public protocol HookAgent: Sendable {
    /// Hook event names the page uses, and what they mean for the session list.
    static var kinds: [String: ClaudeHookEvent.Kind] { get }
    /// The event that carries the token counts of one model request.
    static var usageEvent: String { get }
    /// The event that waits for the user (Claude's `permission_prompt`), if the agent has one.
    static var permissionEvent: String? { get }
    /// The event kind that counts as one turn for the today tile.
    static var turnKind: ClaudeHookEvent.Kind { get }
    /// Token series prefix: "codex" gives `codex.input`, `codex.cached`, `codex.output`.
    static var series: String { get }
}

/// Codex's events mapped onto the Claude session states: `PermissionRequest` waits for the user,
/// `PostToolUse` and `PostModelRequest` run (async, like Claude's tool hooks), `Stop` and
/// `Interrupt` end the turn. A new prompt (`UserPromptSubmit`) counts as one turn for `codex.today`.
public enum CodexAgent: HookAgent {
    public static let kinds: [String: ClaudeHookEvent.Kind] = [
        "SessionStart": .sessionStart,
        "UserPromptSubmit": .userPromptSubmit,
        "PostModelRequest": .postToolUse,
        // After an approved tool ran: the session runs again (no event marks the approval itself).
        "PostToolUse": .postToolUse,
        "PermissionRequest": .notification,
        "Stop": .stop,
        "Interrupt": .stop,
        "SessionEnd": .sessionEnd,
    ]
    public static let usageEvent = "PostModelRequest"
    public static let permissionEvent: String? = "PermissionRequest"
    public static let turnKind = ClaudeHookEvent.Kind.userPromptSubmit
    public static let series = "codex"
}

/// One Codex hook call, reduced to what the Codex page needs (security.md 5.15).
public typealias CodexHook = AgentHook<CodexAgent>
/// Tokens of one Codex model request. `input` includes `cached` (Codex's `input_tokens` counts
/// cached input too); `output` includes reasoning.
public typealias CodexTokenUsage = AgentTokenUsage<CodexAgent>

extension AgentHook where Agent == CodexAgent {
    /// A new prompt (`UserPromptSubmit`): counts as one turn for `codex.today`.
    public var startsTurn: Bool { event.kind == Agent.turnKind }
}

/// One hook call of an agent, reduced to what its page needs (security.md 5.15, 5.21).
public struct AgentHook<Agent: HookAgent>: Equatable, Sendable {
    /// The session list event, with the agent's event mapped onto the Claude session states.
    public var event: ClaudeHookEvent
    /// Model name, cleaned like a folder name (at most `TileRowInfo.maxModelLength`).
    public var model: String?
    /// Token counts of one model request (`Agent.usageEvent`); nil otherwise.
    public var usage: AgentTokenUsage<Agent>?

    public static var kinds: [String: ClaudeHookEvent.Kind] { Agent.kinds }

    public init(event: ClaudeHookEvent, model: String? = nil, usage: AgentTokenUsage<Agent>? = nil) {
        self.event = event
        self.model = model
        self.usage = usage
    }

    /// Nil for a body that is not JSON, has no valid session id, or an event this page does not
    /// use. Fields of the wrong type or out of range are dropped (any local process can post).
    public static func parse(_ data: Data) -> Self? {
        guard data.count <= LocalHTTP.maxBodyBytes,
              let raw = try? JSONDecoder().decode(RawAgentHook.self, from: data),
              let id = raw.session_id?.value, ClaudeHookEvent.isValidSessionID(id),
              let name = raw.hook_event_name?.value, let kind = kinds[name] else { return nil }
        let folder = raw.cwd?.value.flatMap { cwd -> String? in
            ClaudeHookEvent.clean(cwd.split(separator: "/").last.map(String.init) ?? "")
        }
        let time = raw.time?.value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let event = ClaudeHookEvent(sessionID: id, kind: kind, folder: folder,
                                    notificationType: name == Agent.permissionEvent ? "permission_prompt" : nil,
                                    time: time)
        let model = raw.model?.value.flatMap(ClaudeHookEvent.clean)
            .map { String($0.prefix(TileRowInfo.maxModelLength)) }
        var usage: AgentTokenUsage<Agent>?
        if name == Agent.usageEvent {
            func count(_ v: Lossy<Double>?) -> Double? {
                guard let d = v?.value, d.isFinite, d >= 0, d <= TileRowInfo.maxTokens else { return nil }
                return d.rounded()
            }
            let input = count(raw.input_tokens), output = count(raw.output_tokens)
            if input != nil || output != nil {
                let cached = count(raw.cached_input_tokens).map { min($0, input ?? 0) }
                usage = AgentTokenUsage(input: input ?? 0, cached: cached ?? 0, output: output ?? 0,
                                        contextWindow: count(raw.context_window).flatMap { $0 > 0 ? $0 : nil })
            }
        }
        return Self(event: event, model: model, usage: usage)
    }
}

/// Tokens of one model request. `input` includes `cached`.
public struct AgentTokenUsage<Agent: HookAgent>: Equatable, Sendable {
    public var input: Double
    public var cached: Double
    public var output: Double
    /// The model's context window, when the hook gives it; with `input` it makes the context ring.
    public var contextWindow: Double?

    public init(input: Double, cached: Double, output: Double, contextWindow: Double? = nil) {
        self.input = input
        self.cached = min(cached, input)
        self.output = output
        self.contextWindow = contextWindow
    }

    /// As delta points for the token rate and the session totals (no session id: the sessions
    /// get their totals through `AgentActivity`).
    public var points: [ClaudeTokenPoint] {
        [ClaudeTokenPoint(seriesKey: "\(Agent.series).input", type: .input, value: input - cached, cumulative: false),
         ClaudeTokenPoint(seriesKey: "\(Agent.series).cached", type: .cacheRead, value: cached, cumulative: false),
         ClaudeTokenPoint(seriesKey: "\(Agent.series).output", type: .output, value: output, cumulative: false)]
    }

    /// Context use of this request, 0...1, if the window is known.
    public var contextShare: Double? {
        guard let w = contextWindow, w > 0 else { return nil }
        return min(max(input / w, 0), 1)
    }
}

// What the scripts send; nothing else is decoded.
private struct RawAgentHook: Decodable {
    var session_id: Lossy<String>?
    var hook_event_name: Lossy<String>?
    var cwd: Lossy<String>?
    var model: Lossy<String>?
    var time: Lossy<Double>?
    var input_tokens: Lossy<Double>?
    var cached_input_tokens: Lossy<Double>?
    var output_tokens: Lossy<Double>?
    var context_window: Lossy<Double>?
}

// MARK: - hooks.json

/// Adds deckOS's Codex hooks to `~/.codex/hooks.json` from the Mac setup assistant (security.md
/// 5.15). Same rules as the Claude settings merge (`ClaudeSettings`): deckOS entries (commands
/// under `deckOS/bin/deckos-codex-`) are replaced, the user's own hooks and any other key are kept,
/// the caller shows the diff and writes only after the user agrees, with a backup first. Codex
/// runs a changed hook only after the user trusts it with `/hooks`.
public enum CodexHooks {
    public static let marker = "/deckOS/bin/deckos-codex-"
    /// A larger hooks.json is not read.
    public static let maxBytes = ClaudeSettings.maxBytes
    /// The script's file name next to the Claude scripts (`deckOS/bin`).
    public static let scriptName = "deckos-codex-hook"
    /// Route on DeckHost's local listener (security.md 5.15).
    public static let path = "/v1/codex/hooks"

    /// Events the script is registered for, in this order.
    public static let events = ["SessionStart", "UserPromptSubmit", "PermissionRequest", "PostToolUse",
                                "PostModelRequest", "Stop", "Interrupt", "SessionEnd"]
    /// Run in the background so a tool call or model request never waits for the script (Codex `async`).
    public static let asyncEvents: Set<String> = ["PostToolUse", "PostModelRequest"]
    /// Seconds; curl in the script stops after 2. `SessionEnd` and `Interrupt` allow at most 3.
    public static let timeoutSeconds = 3

    /// The `hooks` object deckOS wants, for the script at `scriptPath`.
    public static func wanted(scriptPath: String) -> JSONValue {
        let command = JSONValue.string(ClaudeSettings.shellQuote(scriptPath))
        return .object(events.map { event in
            var handler: [(String, JSONValue)] = [("type", .string("command")), ("command", command),
                                                  ("timeout", .number(String(timeoutSeconds)))]
            if asyncEvents.contains(event) { handler.append(("async", .bool(true))) }
            return (event, .array([.object([("hooks", .array([.object(handler)]))])]))
        })
    }

    /// Plans the merge into the hooks.json text `current` (nil when the file does not exist).
    public static func plan(current: String?, scriptPath: String) throws -> ClaudeSettings.Plan {
        try plan(current: current) { merge($0, wanted: wanted(scriptPath: scriptPath)) }
    }

    /// The plan for a hooks.json text and one agent's `merge` (also `AntigravityHooks`).
    static func plan(current: String?,
                     merge: (JSONValue) -> (JSONValue, [String])) throws -> ClaudeSettings.Plan {
        let text = current ?? ""
        guard text.utf8.count <= maxBytes else { throw ClaudeSettings.MergeError.tooLarge }
        let file: JSONValue
        if current == nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            file = .object([])
        } else {
            do { file = try JSONValue.parse(text) } catch { throw ClaudeSettings.MergeError.badJSON }
        }
        guard case .object = file else { throw ClaudeSettings.MergeError.notAnObject }
        let (merged, notes) = merge(file)
        let unchanged = merged == file && current != nil
        return ClaudeSettings.Plan(oldText: text, newText: unchanged ? text : merged.encoded() + "\n",
                                   unchanged: unchanged, notes: notes)
    }

    /// True for a hook command that runs a deckOS script whose path contains `marker`.
    static func isOurs(_ command: JSONValue?, marker: String = CodexHooks.marker) -> Bool {
        if case .string(let s)? = command { return s.contains(marker) }
        return false
    }

    /// Drops every deckOS handler (a group left empty goes too), then appends the wanted groups.
    static func merge(_ file: JSONValue, wanted: JSONValue) -> (JSONValue, [String]) {
        var out = file
        var notes: [String] = []
        if out["hooks"] == nil || out["hooks"] == .null { out["hooks"] = .object([]) }
        guard case .object(let events) = out["hooks"]!, case .object(let add) = wanted else {
            notes.append("hooks is not an object; left alone (no Codex sessions on the iPad).")
            return (out, notes)
        }
        var hooks = JSONValue.object(events)
        for (event, groups) in events {
            guard case .array(let list) = groups else { continue }
            var kept: [JSONValue] = []
            for group in list {
                guard case .object = group, case .array(let inner)? = group["hooks"] else {
                    kept.append(group)
                    continue
                }
                let left = inner.filter { !isOurs($0["command"]) }
                if left.isEmpty, !inner.isEmpty { continue }
                var g = group
                g["hooks"] = .array(left)
                kept.append(left.count == inner.count ? group : g)
            }
            if kept.isEmpty, !list.isEmpty, !add.contains(where: { $0.0 == event }) {
                hooks.remove(event)  // held only deckOS hooks that are no longer used
            } else {
                hooks[event] = .array(kept)
            }
        }
        for (event, groups) in add {
            guard case .array(let new) = groups else { continue }
            switch hooks[event] {
            case .array(let current)?: hooks[event] = .array(current + new)
            case nil, .null?: hooks[event] = .array(new)
            default: notes.append("hooks.\(event) is not a list; left alone.")
            }
        }
        out["hooks"] = hooks
        return (out, notes)
    }

    /// The hook script (security.md 5.15). A command hook: it reads the hook input from stdin,
    /// picks the fields with plutil (sed for the simple ones if plutil cannot read it), posts them
    /// to DeckHost with a 2 s limit, prints nothing and always exits 0, so it never makes a
    /// decision for Codex (a `PermissionRequest` with no output keeps Codex's own prompt).
    /// `--dry-run` prints the JSON instead of sending it (tests only; Codex passes no argument).
    public static let script = #"""
    #!/bin/sh
    # deckOS: Codex hook -> DeckHost Codex page (security.md 5.15). Prints nothing.
    t=$(/bin/date +%s)
    case "$t" in ''|*[!0-9]*) t=0 ;; esac
    body=$(head -c 1048576)
    cat >/dev/null  # drain anything past 1 MiB so Codex never sees a broken pipe
    # Only a value plutil read without error (a plutil without -extract prints its usage).
    get() {
      [ -x /usr/bin/plutil ] || return 0
      v=$(printf '%s' "$body" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null) || return 0
      printf '%s' "$v"
    }
    pick() { printf '%s' "$body" | sed -n "s/.*\"$1\" *: *\"\([A-Za-z0-9._-]\{1,64\}\)\".*/\1/p" | head -n 1; }
    num() { printf '%s' "$body" | sed -n "s/.*\"$1\" *: *\([0-9]\{1,15\}\)[^0-9].*/\1/p" | head -n 1; }
    sid=$(get session_id); ev=$(get hook_event_name); cwd=$(get cwd); model=$(get model)
    [ -n "$sid" ] || sid=$(pick session_id)
    [ -n "$ev" ] || ev=$(pick hook_event_name)
    [ -n "$model" ] || model=$(pick model)
    case "$sid" in ''|*[!A-Za-z0-9-]*) exit 0 ;; esac
    case "$ev" in ''|*[!A-Za-z]*) exit 0 ;; esac
    if [ -z "$cwd" ]; then
      cwd=$(printf '%s' "$body" | sed -n 's/.*"cwd" *: *"\([^"\\]\{1,1024\}\)".*/\1/p' | head -n 1)
    fi
    model=$(printf '%s' "$model" | tr -cd 'A-Za-z0-9._ -' | cut -c 1-32)
    # Token counts of a model request only; digits, at most 15.
    n() { case "$1" in ''|*[!0-9]*) printf 'null' ;; *) [ ${#1} -le 15 ] && printf '%s' "$1" || printf 'null' ;; esac; }
    in=null; ca=null; out=null; win=null
    if [ "$ev" = PostModelRequest ]; then
      i=$(get token_usage.input_tokens); [ -n "$i" ] || i=$(num input_tokens)
      c=$(get token_usage.cached_input_tokens); [ -n "$c" ] || c=$(num cached_input_tokens)
      o=$(get token_usage.output_tokens); [ -n "$o" ] || o=$(num output_tokens)
      w=$(get token_usage.model_context_window); [ -n "$w" ] || w=$(num model_context_window)
      in=$(n "$i"); ca=$(n "$c"); out=$(n "$o"); win=$(n "$w")
    fi
    # Folder name only; control characters, quotes and backslashes dropped (no JSON escaping
    # needed). DeckHost cuts it to 32 characters.
    folder=$(basename -- "${cwd:-/}" | tr -d '\000-\037"\\')
    json=$(printf '{"session_id":"%s","hook_event_name":"%s","cwd":"%s","model":"%s","time":%s,"input_tokens":%s,"cached_input_tokens":%s,"output_tokens":%s,"context_window":%s}' \
      "$sid" "$ev" "$folder" "$model" "$t" "$in" "$ca" "$out" "$win")
    if [ "$1" = --dry-run ]; then printf '%s\n' "$json"; exit 0; fi
    /usr/bin/curl -s -m 2 -o /dev/null -H 'Content-Type: application/json' \
      --data-binary "$json" http://127.0.0.1:4318/v1/codex/hooks >/dev/null 2>&1
    exit 0

    """#
}
