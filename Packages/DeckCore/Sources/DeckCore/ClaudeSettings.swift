import Foundation

/// Adds deckOS's Claude Code bridge to `~/.claude/settings.json` from the Mac setup assistant
/// (security.md 5.2). The same rules as `scripts/claude-settings.py`, so the assistant and
/// `scripts/setup.sh` write the same file:
///
/// - statusLine: set when there is none. A status line command of the user's own is kept and passed
///   to the bridge as its argument. One that already runs the bridge is kept.
/// - env: missing keys are added. A key set to another value is left alone and reported.
/// - hooks: deckOS hook entries (commands under `deckOS/bin/`) are replaced by the new ones; the
///   user's own hooks are kept as they are.
///
/// The file keeps its key order; it is written like Python's `json.dumps(indent=2,
/// ensure_ascii=False)` plus a newline, except that numbers keep the text they were written with
/// (Python writes `1e3` as `1000.0`). The caller shows `diff` and writes only after the user
/// agrees, with a backup first.
public enum ClaudeSettings {
    /// Every deckOS script lives here (`ClaudeBridge.scriptURL`); a command naming it is ours.
    public static let marker = "/deckOS/bin/deckos-claude-"
    /// A larger settings file is not read (security.md 5.2).
    public static let maxBytes = 1 << 20

    public enum MergeError: Error, Equatable {
        case notAnObject
        case tooLarge
        case badJSON
        case badBridge
    }

    public struct Plan: Equatable, Sendable {
        /// The file as it is now ("" when it does not exist).
        public var oldText: String
        /// The file after the merge; equal to `oldText` (or its re-encoding) when nothing changes.
        public var newText: String
        /// True when the file already has every deckOS entry.
        public var unchanged: Bool
        /// Things left alone, for the user.
        public var notes: [String]
    }

    /// Plans the merge of `bridge` (the object `ClaudeBridge.settings` describes) into the settings
    /// file text `current` (nil when the file does not exist).
    public static func plan(current: String?, bridge: String) throws -> Plan {
        guard let bridgeValue = try? JSONValue.parse(bridge), isValidBridge(bridgeValue) else {
            throw MergeError.badBridge
        }
        let text = current ?? ""
        guard text.utf8.count <= maxBytes else { throw MergeError.tooLarge }
        let settings: JSONValue
        if current == nil {
            settings = .object([])
        } else {
            do { settings = try JSONValue.parse(text) } catch { throw MergeError.badJSON }
        }
        guard case .object = settings else { throw MergeError.notAnObject }
        let (merged, notes) = merge(settings, bridge: bridgeValue)
        let unchanged = merged == settings
        return Plan(oldText: text, newText: unchanged ? text : merged.encoded() + "\n",
                    unchanged: unchanged, notes: notes)
    }

    static func isOurs(_ command: JSONValue?) -> Bool {
        if case .string(let s)? = command { return s.contains(marker) }
        return false
    }

    static func groupIsOurs(_ group: JSONValue) -> Bool {
        guard case .array(let hooks)? = group["hooks"], !hooks.isEmpty else { return false }
        return hooks.allSatisfy { isOurs($0["command"]) }
    }

    static func isValidBridge(_ bridge: JSONValue) -> Bool {
        guard isOurs(bridge["statusLine"]?["command"]), case .object? = bridge["env"],
              case .object(let hooks)? = bridge["hooks"] else { return false }
        return hooks.allSatisfy { _, groups in
            guard case .array(let list) = groups else { return false }
            return list.allSatisfy(groupIsOurs)
        }
    }

    /// The merge itself (claude-settings.py `merge`). Returns the new settings and the notes.
    static func merge(_ settings: JSONValue, bridge: JSONValue) -> (JSONValue, [String]) {
        var out = settings
        var notes: [String] = []

        // statusLine
        let want = bridge["statusLine"] ?? .null
        let have = out["statusLine"]
        let haveCommand = have?["command"]
        if case .object? = have, haveCommand?.isTruthy == true {
            if isOurs(haveCommand) {
                // Already the bridge, perhaps with the user's own command as its argument.
            } else if (have?["type"] ?? .string("command")) == .string("command") {
                if case .string(let own)? = haveCommand, case .string(let bridgeCommand)? = want["command"] {
                    var line = have ?? .object([])
                    line["command"] = .string(bridgeCommand + " " + shellQuote(own))
                    out["statusLine"] = line
                    notes.append("Your status line command is kept; the bridge runs it.")
                } else {
                    notes.append("statusLine.command is not text; left alone (no Claude limits on the iPad).")
                }
            } else {
                notes.append("statusLine is not a command; left alone (no Claude limits on the iPad).")
            }
        } else {
            out["statusLine"] = want
        }

        // env
        if out["env"] == nil || out["env"] == .null { out["env"] = .object([]) }
        if case .object = out["env"]!, case .object(let wanted)? = bridge["env"] {
            var env = out["env"]!
            for (key, value) in wanted {
                if env[key] == nil {
                    env[key] = value
                } else if env[key] != value {
                    notes.append("env \(key) is set to another value: left alone, token tiles may stay empty.")
                }
            }
            out["env"] = env
        } else {
            notes.append("env is not an object; left alone (no token tiles on the iPad).")
        }

        // hooks
        if out["hooks"] == nil || out["hooks"] == .null { out["hooks"] = .object([]) }
        guard case .object(let events) = out["hooks"]!, case .object(let wantedHooks)? = bridge["hooks"] else {
            notes.append("hooks is not an object; left alone (no session list on the iPad).")
            return (out, notes)
        }
        var hooks = JSONValue.object(events)
        // Drop every old deckOS hook first, so a rerun or a changed script path leaves one copy.
        for (event, groups) in events {
            guard case .array(let list) = groups else { continue }
            var kept: [JSONValue] = []
            for group in list {
                if groupIsOurs(group) { continue }
                var group = group
                if case .object = group, case .array(let inner)? = group["hooks"] {
                    let left = inner.filter { !(isObject($0) && isOurs($0["command"])) }
                    if left.isEmpty { continue }
                    group["hooks"] = .array(left)
                }
                kept.append(group)
            }
            if !kept.isEmpty || list.isEmpty || wantedHooks.contains(where: { $0.0 == event }) {
                hooks[event] = .array(kept)
            } else {
                hooks.remove(event)  // held only deckOS hooks that are no longer used
            }
        }
        for (event, groups) in wantedHooks {
            guard case .array(let add) = groups else { continue }
            switch hooks[event] {
            case .array(let current)?:
                hooks[event] = .array(current + add)
            case nil, .null?:
                // Missing or null (Python's None): a new list.
                hooks[event] = .array(add)
            default:
                notes.append("hooks.\(event) is not a list; left alone.")
            }
        }
        out["hooks"] = hooks
        return (out, notes)
    }

    private static func isObject(_ v: JSONValue) -> Bool {
        if case .object = v { return true }
        return false
    }

    /// Python's `shlex.quote`.
    public static func shellQuote(_ s: String) -> String {
        if s.isEmpty { return "''" }
        let safe = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if s.allSatisfy({ safe.contains($0) }) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    // MARK: Diff

    public enum DiffKind: Equatable, Sendable { case same, removed, added, gap }

    public struct DiffLine: Equatable, Sendable {
        public var kind: DiffKind
        public var text: String
    }

    /// A line diff of `old` and `new` with `context` unchanged lines around each change; runs of
    /// unchanged lines in between become one `.gap` line. Large inputs (over 4 million line pairs)
    /// show every old line as removed and every new line as added.
    public static func diff(_ old: String, _ new: String, context: Int = 3) -> [DiffLine] {
        let a = lines(old), b = lines(new)
        var full: [DiffLine] = []
        if a.count * b.count > 4_000_000 {
            full = a.map { DiffLine(kind: .removed, text: $0) } + b.map { DiffLine(kind: .added, text: $0) }
        } else {
            // Longest common subsequence, filled from the end.
            let n = a.count, m = b.count
            var table = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
            if n > 0 && m > 0 {
                for i in stride(from: n - 1, through: 0, by: -1) {
                    for j in stride(from: m - 1, through: 0, by: -1) {
                        table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
                    }
                }
            }
            var i = 0, j = 0
            while i < n || j < m {
                if i < n, j < m, a[i] == b[j] {
                    full.append(DiffLine(kind: .same, text: a[i])); i += 1; j += 1
                } else if i < n, j == m || table[i + 1][j] >= table[i][j + 1] {
                    full.append(DiffLine(kind: .removed, text: a[i])); i += 1
                } else {
                    full.append(DiffLine(kind: .added, text: b[j])); j += 1
                }
            }
        }
        // Keep `context` lines around changes.
        let changed = full.indices.filter { full[$0].kind != .same }
        guard !changed.isEmpty else { return [] }
        var keep = [Bool](repeating: false, count: full.count)
        for c in changed {
            for k in max(0, c - context)...min(full.count - 1, c + context) { keep[k] = true }
        }
        var out: [DiffLine] = []
        var skipped = false
        for (k, line) in full.enumerated() {
            if keep[k] {
                if skipped { out.append(DiffLine(kind: .gap, text: "…")); skipped = false }
                out.append(line)
            } else {
                skipped = true
            }
        }
        if skipped { out.append(DiffLine(kind: .gap, text: "…")) }
        return out
    }

    private static func lines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var parts = text.components(separatedBy: "\n")
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    /// The backup's file name next to `name` (claude-settings.py): `settings.json.deckos-backup-
    /// YYYYmmdd-HHMMSS`, local time.
    public static func backupName(_ name: String, date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyyMMdd-HHmmss"
        return "\(name).deckos-backup-\(f.string(from: date))"
    }
}

/// A JSON value that keeps object key order and the exact text of numbers, so a settings file the
/// user wrote changes only where deckOS adds something.
public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    /// The number as written.
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([(String, JSONValue)])

    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): return true
        case let (.bool(a), .bool(b)): return a == b
        case let (.number(a), .number(b)):
            // 1, 1.0 and 1e0 are the same number (Python compares them equal too).
            if a == b { return true }
            guard let x = Double(a), let y = Double(b) else { return false }
            return x == y
        case let (.string(a), .string(b)): return a == b
        case let (.array(a), .array(b)): return a == b
        case let (.object(a), .object(b)):
            // Python's dict equality ignores order.
            guard a.count == b.count else { return false }
            return a.allSatisfy { key, value in b.first(where: { $0.0 == key })?.1 == value }
        default: return false
        }
    }

    /// Python truthiness, for `not have.get("command")`.
    var isTruthy: Bool {
        switch self {
        case .null: return false
        case .bool(let b): return b
        case .number(let n): return (Double(n) ?? 1) != 0
        case .string(let s): return !s.isEmpty
        case .array(let a): return !a.isEmpty
        case .object(let o): return !o.isEmpty
        }
    }

    public subscript(key: String) -> JSONValue? {
        get {
            guard case .object(let pairs) = self else { return nil }
            return pairs.first(where: { $0.0 == key })?.1
        }
        set {
            guard case .object(var pairs) = self else { return }
            if let i = pairs.firstIndex(where: { $0.0 == key }) {
                if let newValue { pairs[i].1 = newValue } else { pairs.remove(at: i) }
            } else if let newValue {
                pairs.append((key, newValue))
            }
            self = .object(pairs)
        }
    }

    mutating func remove(_ key: String) { self[key] = nil }

    // MARK: Encoding (Python json.dumps, indent=2, ensure_ascii=False)

    public func encoded(indent: Int = 0) -> String {
        let pad = String(repeating: " ", count: indent + 2), end = String(repeating: " ", count: indent)
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return n
        case .string(let s): return Self.quote(s)
        case .array(let items):
            if items.isEmpty { return "[]" }
            return "[\n" + items.map { pad + $0.encoded(indent: indent + 2) }.joined(separator: ",\n")
                + "\n" + end + "]"
        case .object(let pairs):
            if pairs.isEmpty { return "{}" }
            return "{\n" + pairs.map { pad + Self.quote($0.0) + ": " + $0.1.encoded(indent: indent + 2) }
                .joined(separator: ",\n") + "\n" + end + "}"
        }
    }

    static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if u.value < 0x20 {
                    out += String(format: "\\u%04x", u.value)
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out + "\""
    }

    // MARK: Parsing (RFC 8259)

    public struct ParseError: Error, Equatable {}

    public static func parse(_ text: String) throws -> JSONValue {
        var p = Parser(bytes: Array(text.utf8))
        p.skipSpace()
        let value = try p.value(depth: 0)
        p.skipSpace()
        guard p.i == p.bytes.count else { throw ParseError() }
        return value
    }

    private struct Parser {
        let bytes: [UInt8]
        var i = 0
        static let maxDepth = 128

        mutating func skipSpace() {
            while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        }

        mutating func literal(_ word: String, _ value: JSONValue) throws -> JSONValue {
            let w = Array(word.utf8)
            guard i + w.count <= bytes.count, Array(bytes[i..<i + w.count]) == w else { throw ParseError() }
            i += w.count
            return value
        }

        mutating func value(depth: Int) throws -> JSONValue {
            guard depth < Self.maxDepth, i < bytes.count else { throw ParseError() }
            switch bytes[i] {
            case UInt8(ascii: "n"): return try literal("null", .null)
            case UInt8(ascii: "t"): return try literal("true", .bool(true))
            case UInt8(ascii: "f"): return try literal("false", .bool(false))
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "["):
                i += 1
                var items: [JSONValue] = []
                skipSpace()
                if i < bytes.count, bytes[i] == UInt8(ascii: "]") { i += 1; return .array(items) }
                while true {
                    skipSpace()
                    items.append(try value(depth: depth + 1))
                    skipSpace()
                    guard i < bytes.count else { throw ParseError() }
                    if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                    if bytes[i] == UInt8(ascii: "]") { i += 1; return .array(items) }
                    throw ParseError()
                }
            case UInt8(ascii: "{"):
                i += 1
                var object = JSONValue.object([])
                skipSpace()
                if i < bytes.count, bytes[i] == UInt8(ascii: "}") { i += 1; return object }
                while true {
                    skipSpace()
                    guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw ParseError() }
                    let key = try string()
                    skipSpace()
                    guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw ParseError() }
                    i += 1
                    skipSpace()
                    // A repeated key keeps its first place and its last value, like Python's dict.
                    object[key] = try value(depth: depth + 1)
                    skipSpace()
                    guard i < bytes.count else { throw ParseError() }
                    if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                    if bytes[i] == UInt8(ascii: "}") { i += 1; return object }
                    throw ParseError()
                }
            default:
                return .number(try number())
            }
        }

        mutating func number() throws -> String {
            let start = i
            func digits() -> Int {
                let s = i
                while i < bytes.count, bytes[i] >= 0x30, bytes[i] <= 0x39 { i += 1 }
                return i - s
            }
            if i < bytes.count, bytes[i] == UInt8(ascii: "-") { i += 1 }
            guard i < bytes.count else { throw ParseError() }
            if bytes[i] == UInt8(ascii: "0") {
                i += 1
            } else {
                guard digits() > 0 else { throw ParseError() }
            }
            if i < bytes.count, bytes[i] == UInt8(ascii: ".") {
                i += 1
                guard digits() > 0 else { throw ParseError() }
            }
            if i < bytes.count, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
                i += 1
                if i < bytes.count, bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") { i += 1 }
                guard digits() > 0 else { throw ParseError() }
            }
            return String(decoding: bytes[start..<i], as: UTF8.self)
        }

        mutating func hex4() throws -> UInt32 {
            guard i + 4 <= bytes.count, bytes[i..<i + 4].allSatisfy({ c in
                      (0x30...0x39).contains(c) || (0x41...0x46).contains(c) || (0x61...0x66).contains(c)
                  }),
                  let v = UInt32(String(decoding: bytes[i..<i + 4], as: UTF8.self), radix: 16) else {
                throw ParseError()
            }
            i += 4
            return v
        }

        mutating func string() throws -> String {
            i += 1  // opening quote
            var raw: [UInt8] = []
            var out = ""
            func flush() {
                guard !raw.isEmpty else { return }
                out += String(decoding: raw, as: UTF8.self)
                raw.removeAll()
            }
            while true {
                guard i < bytes.count else { throw ParseError() }
                let c = bytes[i]
                if c == UInt8(ascii: "\"") { i += 1; break }
                guard c >= 0x20 else { throw ParseError() }
                if c != UInt8(ascii: "\\") { raw.append(c); i += 1; continue }
                i += 1
                guard i < bytes.count else { throw ParseError() }
                let e = bytes[i]
                i += 1
                flush()
                switch e {
                case UInt8(ascii: "\""): out += "\""
                case UInt8(ascii: "\\"): out += "\\"
                case UInt8(ascii: "/"): out += "/"
                case UInt8(ascii: "b"): out += "\u{08}"
                case UInt8(ascii: "f"): out += "\u{0C}"
                case UInt8(ascii: "n"): out += "\n"
                case UInt8(ascii: "r"): out += "\r"
                case UInt8(ascii: "t"): out += "\t"
                case UInt8(ascii: "u"):
                    var v = try hex4()
                    if (0xD800...0xDBFF).contains(v), i + 1 < bytes.count,
                       bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") {
                        let save = i
                        i += 2
                        let low = try hex4()
                        if (0xDC00...0xDFFF).contains(low) {
                            v = 0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00)
                        } else {
                            i = save
                        }
                    }
                    // A lone surrogate cannot be kept (Swift strings cannot hold one): the file is
                    // refused rather than changed without a word.
                    guard let scalar = Unicode.Scalar(v) else { throw ParseError() }
                    out.unicodeScalars.append(scalar)
                default: throw ParseError()
                }
            }
            flush()
            return out
        }
    }
}
