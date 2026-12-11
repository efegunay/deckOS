import DeckCore
import XCTest

/// The setup assistant's settings.json merge matches scripts/claude-settings.py (security.md 5.2).
/// The expected text was made by that script from the same input.
final class ClaudeSettingsTests: XCTestCase {
    static let bridge = #"""
{"statusLine": {"type": "command", "command": "'/U/a/Library/Application Support/deckOS/bin/deckos-claude-bridge'"},
 "env": {"CLAUDE_CODE_ENABLE_TELEMETRY": "1", "OTEL_METRICS_EXPORTER": "otlp"},
 "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "'/U/a/deckOS/bin/deckos-claude-hook'", "timeout": 3}]}],
  "PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "'/U/a/deckOS/bin/deckos-claude-permission'", "timeout": 70}]}]}}
"""#

    static let existing = #"""
{
  "model": "opus",
  "statusLine": {"type": "command", "command": "~/bin/my line.sh", "padding": 0},
  "env": {"OTEL_METRICS_EXPORTER": "console", "FOO": "bar ç \"q\" \t \u0001 / 😀"},
  "permissions": {"allow": [], "deny": {}},
  "hooks": {
    "Stop": [{"hooks": [{"type": "command", "command": "say done"}, {"type": "command", "command": "'/old/deckOS/bin/deckos-claude-hook'"}]}],
    "SessionEnd": [{"hooks": [{"type": "command", "command": "'/old/deckOS/bin/deckos-claude-hook'"}]}],
    "PreToolUse": [],
    "PermissionRequest": null
  },
  "ok": true, "nil": null, "n": 12
}
"""#

    static let expected = #"""
{
  "model": "opus",
  "statusLine": {
    "type": "command",
    "command": "'/U/a/Library/Application Support/deckOS/bin/deckos-claude-bridge' '~/bin/my line.sh'",
    "padding": 0
  },
  "env": {
    "OTEL_METRICS_EXPORTER": "console",
    "FOO": "bar ç \"q\" \t \u0001 / 😀",
    "CLAUDE_CODE_ENABLE_TELEMETRY": "1"
  },
  "permissions": {
    "allow": [],
    "deny": {}
  },
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "say done"
          }
        ]
      },
      {
        "hooks": [
          {
            "type": "command",
            "command": "'/U/a/deckOS/bin/deckos-claude-hook'",
            "timeout": 3
          }
        ]
      }
    ],
    "PreToolUse": [],
    "PermissionRequest": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "'/U/a/deckOS/bin/deckos-claude-permission'",
            "timeout": 70
          }
        ]
      }
    ]
  },
  "ok": true,
  "nil": null,
  "n": 12
}
"""#

    func testMergeMatchesThePythonScript() throws {
        let plan = try ClaudeSettings.plan(current: Self.existing, bridge: Self.bridge)
        XCTAssertFalse(plan.unchanged)
        // The raw string drops the file's last newline.
        XCTAssertEqual(plan.newText, Self.expected + "\n")
        XCTAssertEqual(plan.notes.count, 2)
        XCTAssertTrue(plan.notes[0].contains("status line command is kept"))
        XCTAssertTrue(plan.notes[1].contains("OTEL_METRICS_EXPORTER"))
    }

    func testSecondRunChangesNothing() throws {
        let first = try ClaudeSettings.plan(current: Self.existing, bridge: Self.bridge)
        let second = try ClaudeSettings.plan(current: first.newText, bridge: Self.bridge)
        XCTAssertTrue(second.unchanged)
        XCTAssertEqual(second.newText, first.newText)
        XCTAssertTrue(ClaudeSettings.diff(second.oldText, second.newText).isEmpty)
    }

    func testNewFileGetsOnlyTheBridge() throws {
        let plan = try ClaudeSettings.plan(current: nil, bridge: Self.bridge)
        XCTAssertEqual(plan.oldText, "")
        let value = try JSONValue.parse(plan.newText)
        XCTAssertEqual(value, try JSONValue.parse(Self.bridge))
        XCTAssertTrue(plan.newText.hasPrefix("{\n  \"statusLine\": {\n    \"type\": \"command\","))
        XCTAssertTrue(plan.notes.isEmpty)
    }

    func testBadInputIsRefused() {
        XCTAssertThrowsError(try ClaudeSettings.plan(current: "{\"a\": ", bridge: Self.bridge)) {
            XCTAssertEqual($0 as? ClaudeSettings.MergeError, .badJSON)
        }
        XCTAssertThrowsError(try ClaudeSettings.plan(current: "[]", bridge: Self.bridge)) {
            XCTAssertEqual($0 as? ClaudeSettings.MergeError, .notAnObject)
        }
        let big = "{\"a\": \"" + String(repeating: "x", count: ClaudeSettings.maxBytes) + "\"}"
        XCTAssertThrowsError(try ClaudeSettings.plan(current: big, bridge: Self.bridge)) {
            XCTAssertEqual($0 as? ClaudeSettings.MergeError, .tooLarge)
        }
        // A bridge whose hook names a command outside deckOS/bin is never written.
        let evil = Self.bridge.replacingOccurrences(of: "'/U/a/deckOS/bin/deckos-claude-hook'", with: "curl evil")
        XCTAssertThrowsError(try ClaudeSettings.plan(current: "{}", bridge: evil)) {
            XCTAssertEqual($0 as? ClaudeSettings.MergeError, .badBridge)
        }
        for bad in ["{\"a\":1,}", "{'a':1}", "[1 2]", "01", "\"\\x\"", "\"a\nb\"", "nul", "{} x"] {
            XCTAssertThrowsError(try JSONValue.parse(bad), bad)
        }
    }

    func testNumbersAndKeyOrderAreKept() throws {
        let text = "{\"z\": 1.50, \"a\": 1e3, \"m\": -0, \"b\": [true, false, null], \"a\": 2}"
        let value = try JSONValue.parse(text)
        XCTAssertEqual(value.encoded(),
                       "{\n  \"z\": 1.50,\n  \"a\": 2,\n  \"m\": -0,\n  \"b\": [\n    true,\n    false,\n    null\n  ]\n}")
    }

    func testUserStatusLineThatIsNotACommandIsLeftAlone() throws {
        let plan = try ClaudeSettings.plan(current: "{\"statusLine\": {\"type\": \"static\", \"command\": \"x\"}}",
                                           bridge: Self.bridge)
        let value = try JSONValue.parse(plan.newText)
        XCTAssertEqual(value["statusLine"]?["command"], .string("x"))
        XCTAssertTrue(plan.notes.contains { $0.contains("statusLine is not a command") })
    }

    func testShellQuoteMatchesShlex() {
        XCTAssertEqual(ClaudeSettings.shellQuote(""), "''")
        XCTAssertEqual(ClaudeSettings.shellQuote("/usr/bin/line.sh"), "/usr/bin/line.sh")
        XCTAssertEqual(ClaudeSettings.shellQuote("a b"), "'a b'")
        XCTAssertEqual(ClaudeSettings.shellQuote("it's"), "'it'\"'\"'s'")
        XCTAssertEqual(ClaudeSettings.shellQuote("ç"), "'ç'")
    }

    func testDiffShowsOnlyChangesWithContext() {
        let old = (1...20).map { "line \($0)" }.joined(separator: "\n") + "\n"
        let new = old.replacingOccurrences(of: "line 10\n", with: "line ten\n")
        let diff = ClaudeSettings.diff(old, new, context: 2)
        XCTAssertEqual(diff.map(\.kind), [.gap, .same, .same, .removed, .added, .same, .same, .gap])
        XCTAssertEqual(diff[3].text, "line 10")
        XCTAssertEqual(diff[4].text, "line ten")
        XCTAssertEqual(ClaudeSettings.diff("", "a\n").map(\.kind), [.added])
    }

    func testBackupName() {
        let date = Date(timeIntervalSince1970: 1_765_476_000)  // 2025-12-11 18:00:00 UTC
        XCTAssertEqual(ClaudeSettings.backupName("settings.json", date: date, timeZone: TimeZone(identifier: "UTC")!),
                       "settings.json.deckos-backup-20251211-180000")
    }
}

/// Parser edge cases found in review: invalid escapes are refused, never rewritten.
final class ClaudeSettingsParserTests: XCTestCase {
    func testLoneSurrogateAndSignedHexAreRefused() {
        for bad in [#"{"k": "\ud800"}"#, #"{"k": "\u+123"}"#, #"{"k": "\u-000"}"#] {
            XCTAssertThrowsError(try JSONValue.parse(bad), bad)
        }
        XCTAssertEqual(try JSONValue.parse(#""😀 ç""#), .string("😀 ç"))
    }
}
