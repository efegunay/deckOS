import Foundation

// Antigravity sessions, tokens and turns on the Antigravity page (protocol.md 7.6, security.md
// 5.21): Antigravity's command hooks (`~/.gemini/config/hooks.json`) run `deckos-antigravity-hook`,
// which posts a few fields to DeckHost's local listener (127.0.0.1:4318,
// `POST /v1/antigravity/hooks`). Like Claude's and Codex's session lists (security.md 5.4, 5.15),
// only the conversation id, the event name, the last path component of the first workspace path,
// the model name and the token counts of a model invocation are sent; prompts, tool arguments,
// assistant messages and `transcriptPath` are never read by the script.

/// Antigravity's events mapped onto the Claude session states: `PreInvocation` starts a turn
/// (`running`), `PostToolUse` and `PostInvocation` keep it running (with late-arrival handling),
/// `Stop` ends the turn (`idle`) and counts as one turn for `antigravity.today`.
public enum AntigravityAgent: HookAgent {
    public static let kinds: [String: ClaudeHookEvent.Kind] = [
        "SessionStart": .sessionStart,
        "PreInvocation": .userPromptSubmit,
        "PostToolUse": .postToolUse,
        "PostInvocation": .postToolUse,
        "Stop": .stop,
    ]
    public static let usageEvent = "PostInvocation"
    public static let permissionEvent: String? = nil
    public static let turnKind = ClaudeHookEvent.Kind.stop
    public static let series = "antigravity"
}

/// One Antigravity hook call, reduced to what the Antigravity page needs (security.md 5.21).
public typealias AntigravityHook = AgentHook<AntigravityAgent>
/// Tokens of one Antigravity model invocation. `input` includes `cached`; `output` is generated
/// tokens.
public typealias AntigravityTokenUsage = AgentTokenUsage<AntigravityAgent>

extension AgentHook where Agent == AntigravityAgent {
    /// A finished turn (`Stop`): counts as one turn for `antigravity.today`.
    public var completesTurn: Bool { event.kind == Agent.turnKind }
}

// MARK: - hooks.json

/// Adds deckOS's Antigravity hooks to `~/.gemini/config/hooks.json` from the Mac setup assistant
/// (security.md 5.21). Same rules as `CodexHooks`: deckOS entries (commands under
/// `deckOS/bin/deckos-antigravity-`) are replaced, the user's own hook groups and keys are kept,
/// the caller shows the diff and writes only after the user agrees, with a backup first.
public enum AntigravityHooks {
    public static let marker = "/deckOS/bin/deckos-antigravity-"
    /// A larger hooks.json is not read.
    public static let maxBytes = CodexHooks.maxBytes
    /// The script's file name next to the Claude and Codex scripts (`deckOS/bin`).
    public static let scriptName = "deckos-antigravity-hook"
    /// Route on DeckHost's local listener (security.md 5.21).
    public static let path = "/v1/antigravity/hooks"
    /// Hook group key in `~/.gemini/config/hooks.json`.
    public static let groupKey = "deckos"

    /// Events that take a flat array of command handlers in Antigravity's `hooks.json`.
    public static let flatEvents = ["SessionStart", "PreInvocation", "PostInvocation", "Stop"]
    /// Tool events that require a `matcher` and nested `hooks` array in Antigravity's `hooks.json`.
    public static let toolEvents = ["PostToolUse"]
    /// All events the script is registered for.
    public static let events = ["SessionStart", "PreInvocation", "PostToolUse", "PostInvocation", "Stop"]
    /// Seconds; curl in the script stops after 2.
    public static let timeoutSeconds = 3

    /// The `"deckos"` hook group object deckOS wants, for the script at `scriptPath`.
    public static func wanted(scriptPath: String) -> JSONValue {
        let quoted = ClaudeSettings.shellQuote(scriptPath)
        func handler(_ event: String) -> JSONValue {
            .object([
                ("type", .string("command")),
                ("command", .string("\(quoted) \(event)")),
                ("timeout", .number(String(timeoutSeconds))),
            ])
        }
        var pairs: [(String, JSONValue)] = [("enabled", .bool(true))]
        for event in events {
            if toolEvents.contains(event) {
                pairs.append((event, .array([.object([("matcher", .string("*")),
                                                      ("hooks", .array([handler(event)]))])])))
            } else {
                pairs.append((event, .array([handler(event)])))
            }
        }
        return .object(pairs)
    }

    static func isOurs(_ command: JSONValue?) -> Bool { CodexHooks.isOurs(command, marker: marker) }

    /// Plans the merge into the `~/.gemini/config/hooks.json` text `current` (nil when missing).
    public static func plan(current: String?, scriptPath: String) throws -> ClaudeSettings.Plan {
        try CodexHooks.plan(current: current) { merge($0, wanted: wanted(scriptPath: scriptPath)) }
    }

    /// Keeps every other group, strips any earlier deckOS handlers from existing groups, and
    /// sets the `deckos` group to `wanted`.
    static func merge(_ file: JSONValue, wanted: JSONValue) -> (JSONValue, [String]) {
        guard case .object(let groups) = file else {
            return (file, ["hooks.json is not an object; left alone."])
        }
        var out = JSONValue.object([])
        for (groupName, groupValue) in groups {
            if groupName == groupKey { continue }
            guard case .object(let events) = groupValue else {
                out[groupName] = groupValue
                continue
            }
            var cleanedGroup = JSONValue.object([])
            var hadNonDeckEntries = false
            for (key, value) in events {
                guard case .array(let list) = value else {
                    cleanedGroup[key] = value
                    continue
                }
                var kept: [JSONValue] = []
                for item in list {
                    if case .array(let inner)? = item["hooks"] {
                        let left = inner.filter { !isOurs($0["command"]) }
                        if left.isEmpty, !inner.isEmpty { continue }
                        var g = item
                        g["hooks"] = .array(left)
                        kept.append(left.count == inner.count ? item : g)
                    } else if isOurs(item["command"]) {
                        continue
                    } else {
                        kept.append(item)
                    }
                }
                if kept.isEmpty, !list.isEmpty {
                    continue
                }
                hadNonDeckEntries = true
                cleanedGroup[key] = .array(kept)
            }
            if hadNonDeckEntries || events.isEmpty {
                out[groupName] = cleanedGroup
            }
        }
        out[groupKey] = wanted
        return (out, [])
    }

    /// The hook script (security.md 5.21). Reads hook JSON from stdin, picks only the session id,
    /// event name, workspace folder basename, model name and invocation token counts (falling back
    /// on `PostInvocation` to the first 512 bytes of the latest `PLANNER_RESPONSE` line in
    /// `transcriptPath` under `~/.gemini/`), posts them to DeckHost with a 2 s limit, prints `{}`
    /// and always exits 0, so it never blocks or steers Antigravity. `--dry-run [EventName]` prints
    /// the JSON instead of sending it (tests only).
    public static let script = #"""
    #!/bin/sh
    # deckOS: Antigravity hook -> DeckHost Antigravity page (security.md 5.21).
    t=$(/bin/date +%s)
    case "$t" in ''|*[!0-9]*) t=0 ;; esac
    dry=0; ev=""
    if [ "$1" = --dry-run ]; then dry=1; ev="$2"
    else ev="$1"
    fi
    finish() { [ "$dry" = 1 ] || printf '{}\n'; exit 0; }
    body=$(head -c 1048576)
    cat >/dev/null  # drain anything past 1 MiB so Antigravity never sees a broken pipe
    get() {
      [ -x /usr/bin/plutil ] || return 0
      v=$(printf '%s' "$body" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null) || return 0
      printf '%s' "$v"
    }
    pick_from() { printf '%s' "$1" | sed -n "s/.*\"$2\" *: *\"\([A-Za-z0-9._-]\{1,64\}\)\".*/\1/p" | head -n 1; }
    num_from() { printf '%s ' "$1" | sed -n "s/.*\"$2\" *: *\([0-9]\{1,15\}\)[^0-9].*/\1/p" | head -n 1; }
    pick() { pick_from "$body" "$1"; }
    num() { num_from "$body" "$1"; }
    sid=$(get conversationId); [ -n "$sid" ] || sid=$(get session_id)
    [ -n "$sid" ] || sid=$(pick conversationId); [ -n "$sid" ] || sid=$(pick session_id)
    [ -n "$ev" ] || ev=$(get hookEventName); [ -n "$ev" ] || ev=$(get hook_event_name)
    [ -n "$ev" ] || ev=$(pick hookEventName); [ -n "$ev" ] || ev=$(pick hook_event_name)
    case "$sid" in ''|*[!A-Za-z0-9-]*) finish ;; esac
    case "$ev" in ''|*[!A-Za-z]*) finish ;; esac
    cwd=$(get workspacePaths.0); [ -n "$cwd" ] || cwd=$(get cwd)
    if [ -z "$cwd" ]; then
      cwd=$(printf '%s' "$body" | sed -n 's/.*"workspacePaths" *: *\[ *"\([^"\\]\{1,1024\}\)".*/\1/p' | head -n 1)
    fi
    if [ -z "$cwd" ]; then
      cwd=$(printf '%s' "$body" | sed -n 's/.*"cwd" *: *"\([^"\\]\{1,1024\}\)".*/\1/p' | head -n 1)
    fi
    model=$(get modelName); [ -n "$model" ] || model=$(get model)
    [ -n "$model" ] || model=$(pick modelName); [ -n "$model" ] || model=$(pick model)
    model=$(printf '%s' "$model" | tr -cd 'A-Za-z0-9._ -' | cut -c 1-32)
    n() { case "$1" in ''|*[!0-9]*) printf 'null' ;; *) [ ${#1} -le 15 ] && printf '%s' "$1" || printf 'null' ;; esac; }
    in=null; ca=null; out=null; win=null
    if [ "$ev" = PostInvocation ]; then
      i=$(get token_usage.input_tokens); [ -n "$i" ] || i=$(get token_usage.prompt_tokens)
      [ -n "$i" ] || i=$(get tokenUsage.promptTokenCount); [ -n "$i" ] || i=$(get tokenUsage.inputTokens)
      [ -n "$i" ] || i=$(get input_tokens); [ -n "$i" ] || i=$(num input_tokens)
      [ -n "$i" ] || i=$(num prompt_tokens); [ -n "$i" ] || i=$(num promptTokenCount)
      c=$(get token_usage.cached_input_tokens); [ -n "$c" ] || c=$(get token_usage.cache_read_tokens)
      [ -n "$c" ] || c=$(get tokenUsage.cachedContentTokenCount); [ -n "$c" ] || c=$(get cached_input_tokens)
      [ -n "$c" ] || c=$(num cached_input_tokens); [ -n "$c" ] || c=$(num cache_read_tokens)
      [ -n "$c" ] || c=$(num cachedContentTokenCount)
      o=$(get token_usage.output_tokens); [ -n "$o" ] || o=$(get token_usage.candidates_tokens)
      [ -n "$o" ] || o=$(get tokenUsage.candidatesTokenCount); [ -n "$o" ] || o=$(get tokenUsage.outputTokens)
      [ -n "$o" ] || o=$(get output_tokens); [ -n "$o" ] || o=$(num output_tokens)
      [ -n "$o" ] || o=$(num candidates_tokens); [ -n "$o" ] || o=$(num candidatesTokenCount)
      w=$(get token_usage.model_context_window); [ -n "$w" ] || w=$(get token_usage.context_window)
      [ -n "$w" ] || w=$(get tokenUsage.contextWindow); [ -n "$w" ] || w=$(get model_context_window)
      [ -n "$w" ] || w=$(get context_window); [ -n "$w" ] || w=$(num model_context_window)
      [ -n "$w" ] || w=$(num context_window); [ -n "$w" ] || w=$(num contextWindow)
      in=$(n "$i"); ca=$(n "$c"); out=$(n "$o"); win=$(n "$w")
      if [ "$in" = null ] && [ "$out" = null ]; then
        tp=$(get transcriptPath)
        [ -n "$tp" ] || tp=$(printf '%s' "$body" | sed -n 's/.*"transcriptPath" *: *"\([^"\\]\{1,1024\}\)".*/\1/p' | head -n 1)
        case "$tp" in "$HOME"/.gemini/*) ;; *) tp="" ;; esac
        case "$tp" in *..*) tp="" ;; esac
        if [ -n "$tp" ] && [ -f "$tp" ] && [ ! -L "$tp" ]; then
          init_step=$(get initialNumSteps); [ -n "$init_step" ] || init_step=$(num initialNumSteps)
          case "$init_step" in ''|*[!0-9]*) init_step="" ;; esac
          line=$(tail -n 40 "$tp" 2>/dev/null | grep '"type" *: *"PLANNER_RESPONSE"' | tail -n 1)
          head_line=$(printf '%s' "$line" | head -c 512)
          sidx=$(num_from "$head_line" step_index)
          case "$sidx" in ''|*[!0-9]*) sidx="" ;; esac
          skip=0
          if [ -n "$init_step" ] && [ -n "$sidx" ] && [ "$sidx" -lt "$init_step" ]; then skip=1; fi
          if [ "$skip" = 0 ]; then
            ti=$(num_from "$head_line" input_tokens)
            tc=$(num_from "$head_line" cache_read_tokens)
            to=$(num_from "$head_line" output_tokens)
            tm=$(pick_from "$head_line" model)
            if [ -n "$ti" ] || [ -n "$tc" ] || [ -n "$to" ]; then
              case "$ti" in ''|*[!0-9]*) ti=0 ;; esac
              case "$tc" in ''|*[!0-9]*) tc=0 ;; esac
              case "$to" in ''|*[!0-9]*) to=0 ;; esac
              total_in=$(( ti + tc ))
              in=$(n "$total_in"); ca=$(n "$tc"); out=$(n "$to")
              if [ -n "$tm" ]; then
                model=$(printf '%s' "$tm" | tr -cd 'A-Za-z0-9._ -' | cut -c 1-32)
              fi
            fi
          fi
        fi
      fi
    fi
    folder=$(basename -- "${cwd:-/}" | tr -d '\000-\037"\\')
    json=$(printf '{"session_id":"%s","hook_event_name":"%s","cwd":"%s","model":"%s","time":%s,"input_tokens":%s,"cached_input_tokens":%s,"output_tokens":%s,"context_window":%s}' \
      "$sid" "$ev" "$folder" "$model" "$t" "$in" "$ca" "$out" "$win")
    if [ "$dry" = 1 ]; then printf '%s\n' "$json"; exit 0; fi
    /usr/bin/curl -s -m 2 -o /dev/null -H 'Content-Type: application/json' \
      --data-binary "$json" http://127.0.0.1:4318/v1/antigravity/hooks >/dev/null 2>&1
    finish

    """#
}
