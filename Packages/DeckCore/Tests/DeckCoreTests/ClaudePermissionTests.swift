import XCTest
@testable import DeckCore

/// Hook input rules of security.md 5.5 and protocol.md 7.7: allow list, deny-only file tools,
/// permission modes, `summary` limits, marking, the ASCII rule, the URL rule, malformed input,
/// the prompt registry, the iPad's card queue and the wire bodies.
final class ClaudePermissionTests: XCTestCase {
    let home = "/Users/efe"

    func hook(_ tool: Any, input: Any?, mode: Any? = "default", cwd: Any? = "/Users/efe/code/deckOS",
              event: Any? = "PermissionRequest", extra: [String: Any] = [:]) -> Data {
        var o: [String: Any] = ["session_id": "abc", "transcript_path": "/tmp/t.jsonl", "tool_name": tool]
        if let input { o["tool_input"] = input }
        if let mode { o["permission_mode"] = mode }
        if let cwd { o["cwd"] = cwd }
        if let event { o["hook_event_name"] = event }
        for (k, v) in extra { o[k] = v }
        return try! JSONSerialization.data(withJSONObject: o)
    }

    func bash(_ command: String, mode: String = "default") -> ClaudePermissionRequest? {
        ClaudePermissionRequest.parse(hook("Bash", input: ["command": command, "description": "x"], mode: mode),
                                      home: home)
    }

    func fetch(_ url: String) -> ClaudePermissionRequest? {
        ClaudePermissionRequest.parse(hook("WebFetch", input: ["url": url, "prompt": "summarize"]), home: home)
    }

    // MARK: Allow list (security.md 5.5)

    func testBashCommandCanBeAllowed() throws {
        let r = try XCTUnwrap(bash("rm -rf node_modules && npm install"))
        XCTAssertEqual(r.tool, "Bash")
        XCTAssertEqual(r.folder, "deckOS")
        XCTAssertEqual(r.summary, "rm -rf node_modules && npm install")
        XCTAssertFalse(r.truncated)
        XCTAssertTrue(r.canAllow)
        XCTAssertNil(r.reason)
    }

    func testOnlyAllowListedToolsReachTheIPad() {
        for tool in ["Read", "Glob", "Grep", "Task", "AskUserQuestion", "ExitPlanMode", "mcp__github__create_issue",
                     "bash", "BASH", "WebSearch", "Monitor", ""] {
            XCTAssertNil(ClaudePermissionRequest.parse(hook(tool, input: ["command": "ls", "file_path": "/a",
                                                                         "url": "https://a.com/"]), home: home), tool)
        }
        XCTAssertEqual(ClaudePermission.tools, Set(ClaudePermission.matcher.split(separator: "|").map(String.init)))
    }

    func testFileToolsAreDenyOnlyAndShowThePath() throws {
        let cases: [(String, [String: Any], String)] = [
            ("Edit", ["file_path": "/Users/efe/code/deckOS/Sources/a.swift", "old_string": "a", "new_string": "b"],
             "Sources/a.swift"),
            ("Write", ["file_path": "/Users/efe/.zshrc", "content": "evil"], "~/.zshrc"),
            ("MultiEdit", ["file_path": "/etc/hosts", "edits": []], "/etc/hosts"),
            ("NotebookEdit", ["notebook_path": "/Users/efe/code/deckOS/n.ipynb", "new_source": "x"], "n.ipynb"),
        ]
        for (tool, input, shown) in cases {
            let r = try XCTUnwrap(ClaudePermissionRequest.parse(hook(tool, input: input), home: home), tool)
            XCTAssertEqual(r.summary, shown, tool)
            XCTAssertFalse(r.canAllow, tool)
            XCTAssertEqual(r.reason, .file, tool)
        }
        // A sibling folder with the same prefix is not "inside the project".
        let r = try XCTUnwrap(ClaudePermissionRequest.parse(
            hook("Edit", input: ["file_path": "/Users/efe/code/deckOS-evil/a"]), home: home))
        XCTAssertEqual(r.summary, "~/code/deckOS-evil/a")
        // File content is never read.
        let w = try XCTUnwrap(ClaudePermissionRequest.parse(
            hook("Write", input: ["file_path": "/tmp/x", "content": "SECRET"]), home: home))
        XCTAssertFalse(w.summary.contains("SECRET"))
    }

    func testFileToolsFileReasonWinsOverLong() throws {
        let long = "/tmp/" + String(repeating: "a", count: 400)
        let r = try XCTUnwrap(ClaudePermissionRequest.parse(hook("Write", input: ["file_path": long]), home: home))
        XCTAssertEqual(r.reason, .file)
        XCTAssertTrue(r.truncated)
    }

    // MARK: Permission mode (security.md 5.5)

    func testOnlyDefaultAndAcceptEditsModes() {
        XCTAssertNotNil(bash("ls", mode: "default"))
        XCTAssertNotNil(bash("ls", mode: "acceptEdits"))
        for mode in ["plan", "dontAsk", "bypassPermissions", "auto", "Default", "", "unknownMode"] {
            XCTAssertNil(bash("ls", mode: mode), mode)
        }
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["command": "ls"], mode: nil), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["command": "ls"], mode: 1), home: home))
    }

    // MARK: Malformed input (security.md 5.5)

    func testMalformedInputIsNone() {
        XCTAssertNil(ClaudePermissionRequest.parse(Data("not json".utf8), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(Data("[]".utf8), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(Data("{}".utf8), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook(5, input: ["command": "ls"]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: nil), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: "ls"), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["command": 1]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["command": ["ls"]]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["cmd": "ls"]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["command": ""]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("WebFetch", input: ["command": "ls"]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Edit", input: ["notebook_path": "/a"]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("NotebookEdit", input: ["file_path": "/a"]), home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["command": "ls"], event: "PreToolUse"),
                                                   home: home))
        XCTAssertNil(ClaudePermissionRequest.parse(hook("Bash", input: ["command": "ls"], event: nil), home: home))
        // Over 1 MiB.
        let big = hook("Bash", input: ["command": "ls", "pad": String(repeating: "a", count: 1024 * 1024)])
        XCTAssertNil(ClaudePermissionRequest.parse(big, home: home))
    }

    func testDescriptionAndSuggestionsAreNeverRead() throws {
        let data = hook("Bash", input: ["command": "ls", "description": "\u{202E}rm -rf /"],
                        extra: ["permission_suggestions": [["type": "addRules", "rules": ["Bash(*)"]]]])
        let r = try XCTUnwrap(ClaudePermissionRequest.parse(data, home: home))
        XCTAssertEqual(r.summary, "ls")
        XCTAssertTrue(r.canAllow)
    }

    func testMissingCwdMeansNoFolder() throws {
        let r = try XCTUnwrap(ClaudePermissionRequest.parse(hook("Bash", input: ["command": "ls"], cwd: nil),
                                                            home: home))
        XCTAssertNil(r.folder)
        XCTAssertNil(try XCTUnwrap(ClaudePermissionRequest.parse(hook("Bash", input: ["command": "ls"], cwd: "/"),
                                                                 home: home)).folder)
    }

    // MARK: Limits (protocol.md 7.7: 300 characters, 6 lines, before marking)

    func testThreeHundredCharactersAndSixLines() throws {
        let ok = try XCTUnwrap(bash(String(repeating: "a", count: 300)))
        XCTAssertTrue(ok.canAllow)
        XCTAssertFalse(ok.truncated)
        let long = try XCTUnwrap(bash(String(repeating: "a", count: 301)))
        XCTAssertEqual(long.summary.count, 300)
        XCTAssertTrue(long.truncated)
        XCTAssertFalse(long.canAllow)
        XCTAssertEqual(long.reason, .long)

        let six = try XCTUnwrap(bash("a\nb\nc\nd\ne\nf"))
        XCTAssertTrue(six.canAllow)
        XCTAssertEqual(six.summary, "a\nb\nc\nd\ne\nf")
        let seven = try XCTUnwrap(bash("a\nb\nc\nd\ne\nf\ng"))
        XCTAssertEqual(seven.summary, "a\nb\nc\nd\ne\nf")
        XCTAssertTrue(seven.truncated)
        XCTAssertEqual(seven.reason, .long)
        // A trailing line break opens a seventh line.
        XCTAssertEqual(try XCTUnwrap(bash("a\nb\nc\nd\ne\nf\n")).reason, .long)
    }

    func testLimitAppliesBeforeMarking() throws {
        // 300 tabs: not cut, every tab shown as a marker.
        let r = try XCTUnwrap(bash(String(repeating: "\t", count: 300)))
        XCTAssertFalse(r.truncated)
        XCTAssertEqual(r.summary, String(repeating: "⟨U+0009⟩", count: 300))
        XCTAssertEqual(r.reason, .characters)
    }

    func testLongWinsOverCharacters() throws {
        let r = try XCTUnwrap(bash("ş" + String(repeating: "a", count: 300)))
        XCTAssertEqual(r.reason, .long)
        XCTAssertFalse(r.canAllow)
    }

    // MARK: Marking and the ASCII rule (protocol.md 7.7, security.md 5.5)

    func testControlFormatAndSeparatorCharactersAreMarkedNotDeleted() throws {
        let cases: [(String, String)] = [
            ("rm -rf ./build\t~", "rm -rf ./build⟨U+0009⟩~"),
            ("echo \u{202E}txt.exe", "echo ⟨U+202E⟩txt.exe"),
            ("ls\u{200B}-la", "ls⟨U+200B⟩-la"),
            ("a\u{2028}b\u{2029}c", "a⟨U+2028⟩b⟨U+2029⟩c"),
            ("a\rb", "a⟨U+000D⟩b"),
            ("a\u{7F}b", "a⟨U+007F⟩b"),
            ("tag\u{E0041}", "tag⟨U+E0041⟩"),
            ("a\u{FEFF}b", "a⟨U+FEFF⟩b"),
        ]
        for (raw, shown) in cases {
            let r = try XCTUnwrap(bash(raw), raw)
            XCTAssertEqual(r.summary, shown, raw)
            XCTAssertFalse(r.canAllow, raw)
            XCTAssertEqual(r.reason, .characters, raw)
        }
    }

    func testNonASCIILettersAndSpacesBlockAllowButAreShownAsIs() throws {
        for raw in ["git commit -m 'düzeltme'", "ls /tmp/\u{0430}pple", "echo a\u{00A0}b", "echo שלום",
                    "ls\u{3000}x"] {
            let r = try XCTUnwrap(bash(raw), raw)
            XCTAssertEqual(r.summary, raw, raw)
            XCTAssertEqual(r.reason, .characters, raw)
        }
    }

    func testNewlineStaysInSummaryButIsMarkedInFolder() throws {
        let r = try XCTUnwrap(ClaudePermissionRequest.parse(
            hook("Bash", input: ["command": "cd a\nmake"], cwd: "/tmp/bad\nname\u{202E}"), home: home))
        XCTAssertEqual(r.summary, "cd a\nmake")
        XCTAssertTrue(r.canAllow)
        XCTAssertEqual(r.folder, "bad⟨U+000A⟩name⟨U+202E⟩")
    }

    func testFolderIsLastComponentAtMost32Characters() throws {
        let r = try XCTUnwrap(ClaudePermissionRequest.parse(
            hook("Bash", input: ["command": "ls"], cwd: "/x/" + String(repeating: "f", count: 40)), home: home))
        XCTAssertEqual(r.folder, String(repeating: "f", count: 32))
        // Markers are never cut in half and count toward 32.
        let m = try XCTUnwrap(ClaudePermissionRequest.parse(
            hook("Bash", input: ["command": "ls"], cwd: "/x/" + String(repeating: "a", count: 25) + "\t\t"),
            home: home))
        XCTAssertEqual(m.folder, String(repeating: "a", count: 25))
        XCTAssertLessThanOrEqual(m.folder!.count, 32)
    }

    func testPlainASCIIRule() {
        XCTAssertTrue(ClaudePermission.isPlainASCII(" ~azAZ09!\n"))
        XCTAssertFalse(ClaudePermission.isPlainASCII("\t"))
        XCTAssertFalse(ClaudePermission.isPlainASCII("\u{7F}"))
        XCTAssertFalse(ClaudePermission.isPlainASCII("é"))
        XCTAssertFalse(ClaudePermission.isPlainASCII("\r\n"))
    }

    // MARK: URL rule (security.md 5.5)

    func testURLRuleAccepts() throws {
        for url in ["https://github.com/anthropics/claude-code", "http://example.com/", "https://docs.python.org/3/?q=a#x",
                    "https://example.com:8443/path"] {
            let r = try XCTUnwrap(fetch(url), url)
            XCTAssertEqual(r.summary, url)
            XCTAssertTrue(r.canAllow, url)
        }
    }

    func testURLRuleRefuses() throws {
        let bad = [
            "https://attacker.com\\x@github.com/",  // backslash and @
            "https://attacker.com\\github.com/",    // backslash
            "https://user@github.com/",              // @
            "https://github.com/a b",                // space
            "https://github.com/\tx",                // control character
            "https://github.com/a\u{0}",             // NUL
            "ftp://github.com/",                     // not http(s)
            "file:///etc/passwd",
            "javascript:alert(1)",
            "HTTPS://github.com/",                   // scheme not lowercase
            "Https://github.com/",
            "https:github.com",                      // WHATWG would add the slashes
            "https:///github.com",                   // no host here, WHATWG finds one
            "https://",                              // nothing to parse
            "https://github.com/%zz",                // rebuilt URL differs from the raw string
            "https://github.com%2eevil.com/",        // % in the host
            "https://gıthub.com/",                   // non-ASCII
            " https://github.com/",
        ]
        for url in bad {
            XCTAssertFalse(ClaudePermission.isVerifiableURL(url), url)
            let r = try XCTUnwrap(fetch(url), url)
            XCTAssertFalse(r.canAllow, url)
            XCTAssertEqual(r.reason, .url, url)
        }
    }

    func testURLReasonWinsOverLongAndCharacters() throws {
        let long = try XCTUnwrap(fetch("https://example.com/" + String(repeating: "a", count: 400)))
        XCTAssertEqual(long.reason, .long, "a long URL that passes the rule is `long`")
        let both = try XCTUnwrap(fetch("ftp://example.com/" + String(repeating: "a", count: 400)))
        XCTAssertEqual(both.reason, .url)
        let chars = try XCTUnwrap(fetch("https://example.com/\u{202E}"))
        XCTAssertEqual(chars.reason, .url)
        XCTAssertEqual(chars.summary, "https://example.com/⟨U+202E⟩")
    }

    // MARK: Registry (security.md 5.5: 128-bit one-use IDs, 60 s, at most 4)

    let request = ClaudePermissionRequest(tool: "Bash", folder: "deckOS", summary: "ls", truncated: false,
                                          canAllow: true, reason: nil)

    func testPromptIDsAreRandom128BitHex() {
        let a = ClaudePromptRegistry.newPromptID()
        let b = ClaudePromptRegistry.newPromptID()
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(ClaudePromptRegistry.isValidPromptID(a))
        XCTAssertEqual(a.count, 32)
        for bad in ["", String(repeating: "A", count: 32), String(repeating: "a", count: 31),
                    String(repeating: "a", count: 33), String(repeating: "g", count: 32)] {
            XCTAssertFalse(ClaudePromptRegistry.isValidPromptID(bad), bad)
        }
    }

    func testAtMostFourOpenPrompts() {
        var reg = ClaudePromptRegistry()
        for _ in 0..<4 { XCTAssertNotNil(reg.open(request, now: 0)) }
        XCTAssertNil(reg.open(request, now: 1))
        // An expired one frees a place, but stays until `expire` hands it over for its answer.
        XCTAssertNotNil(reg.open(request, now: 61))
        XCTAssertEqual(reg.active(now: 61).count, 1)
        XCTAssertEqual(reg.expire(now: 61).count, 4)
        XCTAssertEqual(reg.open.count, 1)
    }

    func testAnswerIsSingleUse() throws {
        var reg = ClaudePromptRegistry()
        let p = try XCTUnwrap(reg.open(request, now: 0))
        XCTAssertEqual(reg.answer(p.promptID, allow: true, now: 1), .allow)
        XCTAssertNil(reg.answer(p.promptID, allow: true, now: 1))
        XCTAssertNil(reg.answer(p.promptID, allow: false, now: 1))
        XCTAssertNil(reg.answer(ClaudePromptRegistry.newPromptID(), allow: true, now: 1))
    }

    func testPromptExpiresAfterSixtySeconds() throws {
        var reg = ClaudePromptRegistry()
        let p = try XCTUnwrap(reg.open(request, now: 100))
        XCTAssertEqual(p.showBody(now: 100)?.expiresIn, 60)
        XCTAssertEqual(p.showBody(now: 130.2)?.expiresIn, 30)
        XCTAssertEqual(p.showBody(now: 159.5)?.expiresIn, 1)
        XCTAssertNil(p.showBody(now: 160))
        XCTAssertNil(reg.answer(p.promptID, allow: false, now: 160))
        XCTAssertEqual(reg.expire(now: 160).map(\.promptID), [p.promptID])
        XCTAssertTrue(reg.open.isEmpty)
    }

    func testAllowIsIgnoredWhenCanAllowIsFalse() throws {
        var reg = ClaudePromptRegistry()
        var r = request
        r.canAllow = false
        r.reason = .file
        let p = try XCTUnwrap(reg.open(r, now: 0))
        XCTAssertNil(reg.answer(p.promptID, allow: true, now: 1))
        XCTAssertEqual(reg.answer(p.promptID, allow: false, now: 1), .deny)
    }

    func testCancel() throws {
        var reg = ClaudePromptRegistry()
        let p = try XCTUnwrap(reg.open(request, now: 0))
        let q = try XCTUnwrap(reg.open(request, now: 0))
        XCTAssertEqual(reg.cancel(p.promptID)?.promptID, p.promptID)
        XCTAssertNil(reg.cancel(p.promptID))
        XCTAssertNil(reg.answer(p.promptID, allow: false, now: 1))
        XCTAssertEqual(reg.cancelAll().map(\.promptID), [q.promptID])
        XCTAssertTrue(reg.open.isEmpty)
    }

    // MARK: Fixed hook output (security.md 5.5)

    func testHookOutputIsFixedJSON() throws {
        XCTAssertEqual(ClaudePermission.allowOutput,
                       #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#)
        XCTAssertEqual(ClaudePermission.denyOutput,
                       #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Denied from iPad"}}}"#)
        for (text, behavior) in [(ClaudePermission.allowOutput, "allow"), (ClaudePermission.denyOutput, "deny")] {
            let o = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            let h = try XCTUnwrap(o["hookSpecificOutput"] as? [String: Any])
            XCTAssertEqual(h["hookEventName"] as? String, "PermissionRequest")
            let d = try XCTUnwrap(h["decision"] as? [String: Any])
            XCTAssertEqual(d["behavior"] as? String, behavior)
            // Allow once only: never a changed input or a permanent rule.
            XCTAssertNil(d["updatedInput"])
            XCTAssertNil(d["updatedPermissions"])
            XCTAssertEqual(Set(o.keys), ["hookSpecificOutput"])
        }
        XCTAssertEqual(ClaudePermission.hookOutput(forAnswer: "allow"), ClaudePermission.allowOutput)
        XCTAssertEqual(ClaudePermission.hookOutput(forAnswer: "deny"), ClaudePermission.denyOutput)
        for other in ["none", "", "allow ", "ALLOW", "allowed", "{}", "deny\n"] {
            XCTAssertNil(ClaudePermission.hookOutput(forAnswer: other), other)
        }
    }

    func testResponseCarriesOneWord() {
        for answer in [ClaudeHookAnswer.allow, .deny, .noDecision] {
            let text = String(decoding: ClaudePermission.response(answer), as: UTF8.self)
            XCTAssertTrue(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
            XCTAssertTrue(text.hasSuffix("\r\n\r\n\(answer.rawValue)"))
        }
        XCTAssertEqual(ClaudeHookAnswer.noDecision.rawValue, "none")
    }

    func testRequestCheck() {
        let ok = LocalHTTPRequest(method: "POST", path: "/v1/permission", headers: [:], body: Data())
        XCTAssertNil(ClaudePermission.checkRequest(ok))
        XCTAssertEqual(ClaudePermission.checkRequest(LocalHTTPRequest(method: "GET", path: "/v1/permission",
                                                                      headers: [:], body: Data())), 405)
        XCTAssertEqual(ClaudePermission.checkRequest(LocalHTTPRequest(method: "POST", path: "/v1/metrics",
                                                                      headers: [:], body: Data())), 404)
    }

    // MARK: Local socket (security.md 5.5)

    func testSunPathLimit() {
        XCTAssertTrue(ClaudePermission.fitsSunPath("/Users/efe/" + ClaudePermission.socketPathInHome))
        XCTAssertTrue(ClaudePermission.fitsSunPath(String(repeating: "a", count: 103)))
        XCTAssertFalse(ClaudePermission.fitsSunPath(String(repeating: "a", count: 104)))
        XCTAssertFalse(ClaudePermission.fitsSunPath(""))
        XCTAssertEqual(ClaudePermission.socketSetup(path: String(repeating: "a", count: 104), state: .missing),
                       .refuse("Socket path too long (104-byte limit)."))
    }

    func testStaleSocketRule() {
        let path = "/Users/efe/" + ClaudePermission.socketPathInHome
        XCTAssertEqual(ClaudePermission.socketSetup(path: path, state: .missing), .create)
        XCTAssertEqual(ClaudePermission.socketSetup(path: path, state: .socket(ownedByMe: true, accepting: false)),
                       .removeStaleThenCreate)
        for state: ClaudePermission.SocketPathState in [.notSocket, .socket(ownedByMe: true, accepting: true),
                                                        .socket(ownedByMe: false, accepting: false),
                                                        .socket(ownedByMe: false, accepting: true)] {
            guard case .refuse = ClaudePermission.socketSetup(path: path, state: state) else {
                return XCTFail("\(state) must leave the path alone")
            }
        }
    }

    // MARK: Settings (config.md, security.md 5.5, 6, K4)

    func testClaudeApprovalsSettingIsOffByDefaultAndOnImport() throws {
        XCTAssertFalse(HostSettings().claudeApprovals)
        let json = #"{"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[]}],"settings":{"claudeApprovals":true}}"#
        let config = try HostConfig.decode(Data(json.utf8))
        XCTAssertTrue(config.settings.claudeApprovals)
        XCTAssertTrue(try HostConfig.decode(config.encoded()).settings.claudeApprovals)
        XCTAssertFalse(config.preparedForImport().settings.claudeApprovals)
        let old = #"{"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[]}],"settings":{"allowVPN":true}}"#
        XCTAssertFalse(try HostConfig.decode(Data(old.utf8)).settings.claudeApprovals)
    }

    func testDeviceFlagIsPerDeviceAndOffByDefault() throws {
        let old = #"{"schemaVersion":1,"devices":[{"deviceID":"a","name":"iPad","publicKey":"k","pairedAt":"2026-01-01T00:00:00Z"}]}"#
        var registry = try DeviceRegistry.decode(Data(old.utf8))
        XCTAssertEqual(registry.devices.first?.claudeApprovals, false)
        registry.add(PairedDevice(deviceID: "b", name: "Family", publicKey: "k2", pairedAt: Date(timeIntervalSince1970: 0)))
        registry.setClaudeApprovals(id: "a", true)
        XCTAssertEqual(registry.device(id: "a")?.claudeApprovals, true)
        XCTAssertEqual(registry.device(id: "b")?.claudeApprovals, false)
        XCTAssertEqual(try DeviceRegistry.decode(registry.encoded()), registry)
        // Re-pairing the same key starts with the flag off.
        registry.add(PairedDevice(deviceID: "a", name: "iPad", publicKey: "k", pairedAt: Date(timeIntervalSince1970: 0)))
        XCTAssertEqual(registry.device(id: "a")?.claudeApprovals, false)
    }

    // MARK: Wire bodies (protocol.md 7.7)

    func testPromptMessagesRoundTrip() throws {
        let show = PromptShowBody(promptID: "9f2c0d7e5b1a4c3e8d6f0a2b4c6e8f10", folder: "deckOS", tool: "Bash",
                                  summary: "rm -rf node_modules && npm install", truncated: false, canAllow: true,
                                  reason: nil, expiresIn: 60)
        let data = try WireCoding.encode(Envelope(.promptShow(show)))
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""reason":null"#))
        XCTAssertEqual(try WireCoding.decode(data).message, .promptShow(show))
        let example = #"""
        { "type": "prompt.show", "body": {
          "promptID": "9f2c0d7e5b1a4c3e8d6f0a2b4c6e8f10",
          "folder": "deckOS", "tool": "Bash",
          "summary": "rm -rf node_modules && npm install",
          "truncated": false, "canAllow": true, "reason": null,
          "expiresIn": 60
        } }
        """#
        XCTAssertEqual(try WireCoding.decode(Data(example.utf8)).message, .promptShow(show))
        let clear = Envelope(.promptClear(PromptClearBody(promptID: show.promptID, reason: .answered)))
        XCTAssertEqual(try WireCoding.decode(WireCoding.encode(clear)), clear)
        let answer = Envelope(id: 3, .promptAnswer(PromptAnswerBody(promptID: show.promptID, allow: true)))
        XCTAssertEqual(try WireCoding.decode(WireCoding.encode(answer)), answer)
        for t in ["prompt.show", "prompt.clear", "prompt.answer"] {
            XCTAssertEqual(MessageType(rawValue: t).rawValue, t)
        }
    }

    func testPromptAnswerAllowMustBeBoolean() {
        for body in [#"{"promptID":"a","allow":1}"#, #"{"promptID":"a","allow":"true"}"#, #"{"promptID":"a"}"#] {
            XCTAssertThrowsError(try WireCoding.decode(Data(#"{"type":"prompt.answer","body":\#(body)}"#.utf8)), body)
        }
        // A promptID that is not a string is a malformed ID (ignored later), not an error.
        let env = try? WireCoding.decode(Data(#"{"type":"prompt.answer","body":{"promptID":7,"allow":true}}"#.utf8))
        XCTAssertEqual(env?.message, .promptAnswer(PromptAnswerBody(promptID: "", allow: true)))
    }

    func testPromptAnswerIsTheOnlyNewRemoteMessage() {
        XCTAssertEqual(MessageType.promptAnswer.hostHandlingFromRemote(authenticated: true), .accept)
        XCTAssertEqual(MessageType.promptAnswer.hostHandlingFromRemote(authenticated: false), .close)
        for t in [MessageType.promptShow, .promptClear] {
            XCTAssertEqual(t.hostHandlingFromRemote(authenticated: true), .reject(.badMessage))
            XCTAssertEqual(t.hostHandlingFromRemote(authenticated: false), .close)
        }
    }

    // MARK: The iPad's card (protocol.md 7.7)

    func body(_ id: String = ClaudePromptRegistry.newPromptID(), tool: String = "Bash", summary: String = "ls",
              canAllow: Bool = true, reason: PromptReason? = nil, expiresIn: Int = 60,
              truncated: Bool = false) -> PromptShowBody {
        PromptShowBody(promptID: id, folder: "deckOS", tool: tool, summary: summary, truncated: truncated,
                       canAllow: canAllow, reason: reason, expiresIn: expiresIn)
    }

    func testCardQueueAndAllowDelay() {
        var q = PromptQueue()
        let a = body(), b = body()
        XCTAssertTrue(q.show(a, now: 10))
        XCTAssertNil(q.position)
        XCTAssertFalse(q.allowEnabled(now: 10.4))
        XCTAssertTrue(q.allowEnabled(now: 10.5))
        // A new prompt queues behind the shown one and does not restart its delay.
        XCTAssertTrue(q.show(b, now: 11))
        XCTAssertEqual(q.current?.body, a)
        XCTAssertEqual(q.position, "1/2")
        XCTAssertTrue(q.allowEnabled(now: 11))
        // The next prompt gets its own 0.5 s.
        q.remove(a.promptID, now: 12)
        XCTAssertEqual(q.current?.body, b)
        XCTAssertNil(q.position)
        XCTAssertFalse(q.allowEnabled(now: 12.3))
        XCTAssertTrue(q.allowEnabled(now: 12.5))
        q.remove("unknown", now: 13)
        XCTAssertEqual(q.items.count, 1)
    }

    func testCardClosesByItselfWhenTimeRunsOut() {
        var q = PromptQueue()
        q.show(body(expiresIn: 5), now: 0)
        XCTAssertEqual(q.secondsLeft(now: 0.2), 5)
        XCTAssertFalse(q.allowEnabled(now: 5))
        q.tick(now: 5)
        XCTAssertNil(q.current)
    }

    func testShownAgainAfterReconnectReplacesNotDuplicates() {
        var q = PromptQueue()
        let a = body(expiresIn: 60)
        q.show(a, now: 0)
        var again = a
        again.expiresIn = 30
        q.show(again, now: 31)
        XCTAssertEqual(q.items.count, 1)
        XCTAssertEqual(q.secondsLeft(now: 31), 30)
        q.removeAll()
        XCTAssertNil(q.current)
    }

    func testCardNeverOffersAllowWhereHostRulesForbidIt() {
        var q = PromptQueue()
        q.show(body(tool: "Edit", canAllow: true), now: 0)
        XCTAssertFalse(q.current!.allowShown)
        q.removeAll()
        q.show(body(summary: "ls ⟨U+0009⟩", canAllow: true), now: 0)
        XCTAssertFalse(q.current!.allowShown)
        q.removeAll()
        q.show(body(canAllow: true, truncated: true), now: 0)
        XCTAssertFalse(q.current!.allowShown)
        q.removeAll()
        q.show(body(canAllow: false, reason: .long), now: 0)
        XCTAssertFalse(q.allowEnabled(now: 5))
        q.removeAll()
        q.show(body(summary: "ls\n-la"), now: 0)
        XCTAssertTrue(q.allowEnabled(now: 1))
    }

    func testCardIgnoresBodiesThatBreakTheProtocol() {
        var q = PromptQueue()
        XCTAssertFalse(q.show(body("BAD"), now: 0))
        XCTAssertFalse(q.show(body(tool: "Read"), now: 0))
        XCTAssertFalse(q.show(body(expiresIn: 0), now: 0))
        XCTAssertFalse(q.show(body(expiresIn: 61), now: 0))
        XCTAssertFalse(q.show(body(summary: String(repeating: "a", count: 3001)), now: 0))
        for _ in 0..<4 { XCTAssertTrue(q.show(body(), now: 0)) }
        XCTAssertFalse(q.show(body(), now: 0))
        XCTAssertEqual(q.items.count, 4)
    }

    func testReasonTexts() {
        XCTAssertEqual(PromptReason.file.message, "File change: approve on Mac")
        XCTAssertEqual(PromptReason.url.message, "Address could not be verified: approve on Mac")
        XCTAssertEqual(PromptReason.long.message, "Long text: approve on Mac")
        XCTAssertEqual(PromptReason.characters.message, "Special characters: approve on Mac")
    }
}
