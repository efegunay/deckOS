import Foundation
import XCTest
@testable import DeckCore

/// The Codex page (security.md 5.15, protocol.md 7.6): hook bodies, the activity tracker, the
/// tiles, the hooks.json merge, the hook script and adding the page to config.json.
final class CodexPageTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!

    func body(_ fields: String) -> Data { Data("{\(fields)}".utf8) }

    // MARK: Hook bodies

    func testParseMapsCodexEventsToSessionStates() {
        let cases: [(String, ClaudeHookEvent.Kind, String?)] = [
            ("SessionStart", .sessionStart, nil), ("UserPromptSubmit", .userPromptSubmit, nil),
            ("PostModelRequest", .postToolUse, nil), ("PostToolUse", .postToolUse, nil), ("PermissionRequest", .notification, "permission_prompt"),
            ("Stop", .stop, nil), ("Interrupt", .stop, nil), ("SessionEnd", .sessionEnd, nil),
        ]
        for (name, kind, type) in cases {
            let hook = CodexHook.parse(body(#""session_id":"0199a-b","hook_event_name":"\#(name)","cwd":"/Users/e/Developer/mixr""#))
            XCTAssertEqual(hook?.event.kind, kind, name)
            XCTAssertEqual(hook?.event.notificationType, type, name)
            XCTAssertEqual(hook?.event.folder, "mixr", name)
        }
        XCTAssertEqual(Set(CodexHook.kinds.keys), Set(CodexHooks.events))
    }

    func testParseRejectsBadInput() {
        XCTAssertNil(CodexHook.parse(Data("not json".utf8)))
        XCTAssertNil(CodexHook.parse(body(#""session_id":"a/b","hook_event_name":"Stop""#)))
        XCTAssertNil(CodexHook.parse(body(#""session_id":"a","hook_event_name":"PreToolUse""#)))
        XCTAssertNil(CodexHook.parse(body(#""hook_event_name":"Stop""#)))
        XCTAssertNil(CodexHook.parse(Data(repeating: 32, count: LocalHTTP.maxBodyBytes + 1)))
    }

    func testParseTakesTokensOnlyFromModelRequests() throws {
        let fields = #""session_id":"s1","input_tokens":12000,"cached_input_tokens":9000,"output_tokens":300,"context_window":200000,"model":"gpt-5.5\u0007""#
        let post = try XCTUnwrap(CodexHook.parse(body(#""hook_event_name":"PostModelRequest","# + fields)))
        XCTAssertEqual(post.usage, CodexTokenUsage(input: 12000, cached: 9000, output: 300, contextWindow: 200000))
        XCTAssertEqual(post.model, "gpt-5.5")
        XCTAssertEqual(post.usage?.contextShare ?? 0, 0.06, accuracy: 1e-9)
        XCTAssertEqual(post.usage?.points.map(\.value), [3000, 9000, 300])
        let stop = try XCTUnwrap(CodexHook.parse(body(#""hook_event_name":"Stop","# + fields)))
        XCTAssertNil(stop.usage)
        // Wrong types, negatives and huge numbers are dropped; cached never exceeds input.
        let bad = try XCTUnwrap(CodexHook.parse(body(
            #""session_id":"s1","hook_event_name":"PostModelRequest","input_tokens":"12","cached_input_tokens":50,"output_tokens":-1,"context_window":1e30"#)))
        XCTAssertNil(bad.usage)
        let capped = try XCTUnwrap(CodexHook.parse(body(
            #""session_id":"s1","hook_event_name":"PostModelRequest","input_tokens":10,"cached_input_tokens":50,"output_tokens":null"#)))
        XCTAssertEqual(capped.usage, CodexTokenUsage(input: 10, cached: 10, output: 0))
        XCTAssertNil(capped.usage?.contextShare)
    }

    // MARK: Tracker and tiles

    func hook(_ name: String, _ id: String = "s1", time: Double? = nil, tokens: (Double, Double, Double)? = nil,
              window: Double? = nil) -> CodexHook {
        var fields = #""session_id":"\#(id)","hook_event_name":"\#(name)","cwd":"/x/\#(id)-dir","model":"gpt-5.5""#
        if let time { fields += #","time":\#(time)"# }
        if let t = tokens { fields += #","input_tokens":\#(t.0),"cached_input_tokens":\#(t.1),"output_tokens":\#(t.2)"# }
        if let window { fields += #","context_window":\#(window)"# }
        return CodexHook.parse(body(fields))!
    }

    func testActivityTracksSessionsTokensAndToday() {
        var a = CodexActivity()
        let t0 = 1_765_000_000.0  // 2025-12-06 05:46 UTC
        a.apply(hook("SessionStart"), at: t0, timeZone: utc)
        a.apply(hook("UserPromptSubmit", time: t0 + 1), at: t0 + 1, timeZone: utc)
        a.apply(hook("PostModelRequest", time: t0 + 5, tokens: (1000, 600, 100), window: 10000), at: t0 + 5, timeZone: utc)
        a.apply(hook("PermissionRequest", "s2", time: t0 + 6), at: t0 + 6, timeZone: utc)
        var snap = a.snapshot(now: t0 + 10, timeZone: utc)
        XCTAssertEqual(snap.sessions?.map(\.status), [.waiting, .running])
        XCTAssertEqual(snap.sessions?.last?.tokens?.input, 400)
        XCTAssertEqual(snap.sessions?.last?.tokens?.cached, 600)
        XCTAssertEqual(snap.tokens?.perMinute, 1100)
        XCTAssertEqual(snap.today.tokens, 1100)
        XCTAssertEqual(snap.today.turns, 1)
        XCTAssertEqual(snap.models["s1"], "gpt-5.5")
        XCTAssertEqual(snap.latestContext, 0.1)
        // A model request that Codex ran before the Stop but that arrived after it stays late.
        a.apply(hook("Stop", time: t0 + 20), at: t0 + 20, timeZone: utc)
        a.apply(hook("PostModelRequest", time: t0 + 19, tokens: (10, 0, 5)), at: t0 + 21, timeZone: utc)
        snap = a.snapshot(now: t0 + 22, timeZone: utc)
        XCTAssertEqual(snap.sessions?.first { $0.sessionID == "s1" }?.status, .idle)
        XCTAssertEqual(snap.today.tokens, 1115)
        // The context ring goes after 10 quiet minutes; the next day starts from zero.
        XCTAssertNil(a.snapshot(now: t0 + 21 + ClaudeUsage.activeWindow + 1, timeZone: utc).latestContext)
        let next = a.snapshot(now: t0 + 86_400, timeZone: utc)
        XCTAssertEqual(next.today.tokens, 0)
        XCTAssertEqual(next.today.turns, 0)
        // SessionEnd drops the session and its model.
        a.apply(hook("SessionEnd", "s2"), at: t0 + 30, timeZone: utc)
        XCTAssertEqual(a.snapshot(now: t0 + 31, timeZone: utc).sessions?.map(\.sessionID), ["s1"])
    }

    func testTilesBeforeAnyHookPointToSetup() {
        let state = DashboardState(now: 1000)
        for source in [DashboardSource.codexSessionList, .codexTokenRate, .codexToday] {
            XCTAssertTrue(source.isCodexHookTile)
            let s = state.state(for: source, title: nil, overVPN: false, pairedDevices: 1)
            XCTAssertEqual(s.subtitle, "Waiting for data\nSet up Codex in deckOS on the Mac", source.rawValue)
            XCTAssertEqual(s.title, source.defaultTitle)
        }
        XCTAssertFalse(DashboardSource.codexRings.isCodexHookTile)
    }

    func testSessionListTodayAndTokenTiles() {
        var a = CodexActivity()
        let t0 = 1_765_000_000.0
        a.apply(hook("UserPromptSubmit"), at: t0, timeZone: utc)
        a.apply(hook("PostModelRequest", tokens: (2000, 0, 500)), at: t0 + 1, timeZone: utc)
        a.apply(hook("PermissionRequest", "s2"), at: t0 + 2, timeZone: utc)
        var state = DashboardState(timeZone: utc, now: t0 + 30)
        state.codexActivity = a.snapshot(now: t0 + 30, timeZone: utc)
        let list = state.state(for: .codexSessionList, title: nil, overVPN: false, pairedDevices: 1, rowInfo: true)
        XCTAssertEqual(list.subtitle, "1 waiting\n1 running")
        XCTAssertEqual(list.rows?.map(\.label), ["s2-dir", "s1-dir"])
        XCTAssertEqual(list.rows?.first?.status, "waiting")
        XCTAssertEqual(list.rows?.last?.info?.model, "gpt-5.5")
        XCTAssertEqual(list.rows?.last?.info?.tokensOut, 500)
        XCTAssertNil(state.state(for: .codexSessionList, title: nil, overVPN: false, pairedDevices: 1)
                        .rows?.first?.info)
        XCTAssertTrue(state.raises(.codexSessionList))
        let today = state.state(for: .codexToday, title: "Today", overVPN: false, pairedDevices: 1)
        XCTAssertEqual(today.subtitle, "2.5K\ntokens · 1 prompt")
        XCTAssertEqual(today.title, "Today")
        let rate = state.state(for: .codexTokenRate, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(rate.subtitle, "2.5K\noutput 500 · cache 0")
        XCTAssertEqual(rate.series?.count, ClaudeTokenTracker.buckets)
    }

    func testRingsFromLimitsAndContext() throws {
        let now = 1_765_000_000.0
        var state = DashboardState(timeZone: utc, now: now)
        XCTAssertEqual(state.state(for: .codexRings, title: nil, overVPN: false, pairedDevices: 1).subtitle,
                       "Waiting for data")
        state.codex = .notInstalled
        XCTAssertEqual(state.state(for: .codexRings, title: nil, overVPN: false, pairedDevices: 1).subtitle,
                       "Codex not found\nInstall Codex CLI on the Mac")
        state.codex = .limits(CodexLimits(
            short: CodexRateWindow(usedPercent: 80, resetsAt: now + 4 * 3600, windowMinutes: 300),
            long: CodexRateWindow(usedPercent: 10, resetsAt: nil, windowMinutes: 10080)))
        var s = state.state(for: .codexRings, title: nil, overVPN: false, pairedDevices: 1)
        var rings = try XCTUnwrap(s.rings)
        XCTAssertEqual(rings.map(\.label), ["5-hour", "Weekly"])
        XCTAssertEqual(rings.map(\.text), ["80%", "10%"])
        XCTAssertEqual(rings[0].ahead, true, "80% used after a fifth of the window is ahead of pace")
        XCTAssertEqual(rings[0].mark, 0.2)
        XCTAssertNil(rings[1].detail)
        XCTAssertEqual(s.subtitle, "5-hour 80% · Weekly 10%")
        XCTAssertEqual(s.title, "Codex")
        state.codexActivity = CodexActivitySnapshot(latestModel: "gpt-5.5", latestContext: 0.42)
        s = state.state(for: .codexRings, title: nil, overVPN: false, pairedDevices: 1)
        rings = try XCTUnwrap(s.rings)
        XCTAssertEqual(rings.count, 3)
        XCTAssertEqual(rings[2].text, "42%")
        XCTAssertEqual(rings[2].detail, "gpt-5.5")
        XCTAssertEqual(DashboardState.windowLabel(CodexRateWindow(usedPercent: 1, resetsAt: nil, windowMinutes: 180),
                                                  long: false), "3-hour")
        XCTAssertEqual(DashboardState.windowLabel(nil, long: true), "Weekly")
    }

    // MARK: hooks.json

    func testHooksMergeKeepsTheUsersHooksAndReplacesOurs() throws {
        let path = "/Users/e/Library/Application Support/deckOS/bin/deckos-codex-hook"
        let fresh = try CodexHooks.plan(current: nil, scriptPath: path)
        XCTAssertFalse(fresh.unchanged)
        let parsed = try JSONValue.parse(fresh.newText)
        guard case .object(let events)? = parsed["hooks"] else { return XCTFail("no hooks") }
        XCTAssertEqual(events.map(\.0), CodexHooks.events)
        XCTAssertTrue(fresh.newText.contains(#""command": "'\#(path)'""#))
        XCTAssertTrue(fresh.newText.contains(#""async": true"#))
        // Applying again changes nothing.
        XCTAssertTrue(try CodexHooks.plan(current: fresh.newText, scriptPath: path).unchanged)
        // The user's own hooks and other keys stay; an old deckOS handler is replaced, not doubled.
        let own = """
        {"description": "mine", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"},
          {"type": "command", "command": "'/old/deckOS/bin/deckos-codex-hook'"}]}],
          "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "/bin/true"}]}],
          "Removed": [{"hooks": [{"type": "command", "command": "/x/deckOS/bin/deckos-codex-hook"}]}]}}
        """
        let plan = try CodexHooks.plan(current: own, scriptPath: path)
        let merged = try JSONValue.parse(plan.newText)
        XCTAssertEqual(merged["description"], .string("mine"))
        XCTAssertNotNil(merged["hooks"]?["PreToolUse"])
        XCTAssertNil(merged["hooks"]?["Removed"])
        XCTAssertFalse(plan.newText.contains("/old/deckOS"))
        guard case .array(let stop)? = merged["hooks"]?["Stop"] else { return XCTFail("no Stop") }
        XCTAssertEqual(stop.count, 2)
        XCTAssertEqual(stop[0]["hooks"], .array([.object([("type", .string("command")), ("command", .string("say done"))])]))
        XCTAssertThrowsError(try CodexHooks.plan(current: "[1]", scriptPath: path))
        XCTAssertThrowsError(try CodexHooks.plan(current: "{", scriptPath: path))
    }

    // MARK: Script

    func runScript(_ input: String, arguments: [String] = ["--dry-run"]) throws -> (status: Int32, out: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codexhook-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Never post to a live DeckHost on 127.0.0.1:4318 while running tests.
        let fakeCurl = dir.appendingPathComponent("curl")
        try Data("#!/bin/sh\nexit 7\n".utf8).write(to: fakeCurl)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeCurl.path)
        let body = CodexHooks.script.replacingOccurrences(of: "/usr/bin/curl",
                                                          with: ClaudeSettings.shellQuote(fakeCurl.path))
        XCTAssertNotEqual(body, CodexHooks.script, "test stub must replace /usr/bin/curl")
        let script = dir.appendingPathComponent(CodexHooks.scriptName)
        try Data(body.utf8).write(to: script)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script.path] + arguments
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": dir.path]
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        try p.run()
        inPipe.fileHandleForWriting.write(Data(input.utf8))
        try? inPipe.fileHandleForWriting.close()
        let out = outPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: out, as: UTF8.self))
    }

    func testScriptSendsOnlyTheAllowedFields() throws {
        let input = #"{"session_id":"0199a-1f","hook_event_name":"PostModelRequest","cwd":"/Users/e/Developer/my \"app\"","model":"gpt-5.5","prompt":"SECRET PROMPT","transcript_path":"/Users/e/.codex/sessions/x.jsonl","turn_id":"t1","status":"ok","token_usage":{"input_tokens":12000,"cached_input_tokens":9000,"output_tokens":300,"reasoning_output_tokens":100,"total_tokens":12300}}"#
        let r = try runScript(input)
        XCTAssertEqual(r.status, 0)
        XCTAssertFalse(r.out.contains("SECRET"))
        XCTAssertFalse(r.out.contains("sessions/"))
        XCTAssertFalse(r.out.contains("Developer"))
        let hook = try XCTUnwrap(CodexHook.parse(Data(r.out.utf8)), r.out)
        XCTAssertEqual(hook.event.sessionID, "0199a-1f")
        XCTAssertEqual(hook.event.kind, .postToolUse)
        XCTAssertEqual(hook.model, "gpt-5.5")
        XCTAssertEqual(hook.usage, CodexTokenUsage(input: 12000, cached: 9000, output: 300))
        XCTAssertNotNil(hook.event.time)
        // plutil (macOS) reads the escaped quotes; the sed fallback (Linux) leaves such a cwd out.
        if let folder = hook.event.folder { XCTAssertTrue(folder.hasPrefix("my app"), folder) }
    }

    func testScriptDropsBadSessionsAndPrintsNothingWithoutArguments() throws {
        XCTAssertEqual(try runScript(#"{"session_id":"a b","hook_event_name":"Stop"}"#).out, "")
        XCTAssertEqual(try runScript("not json").out, "")
        // As Codex runs it: nothing on stdout (a PermissionRequest keeps Codex's own prompt).
        let r = try runScript(#"{"session_id":"s1","hook_event_name":"PermissionRequest","cwd":"/a/b"}"#, arguments: [])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.out, "")
        let stop = try runScript(#"{"session_id":"s1","hook_event_name":"Stop","cwd":"/a/b"}"#)
        let hook = try XCTUnwrap(CodexHook.parse(Data(stop.out.utf8)), stop.out)
        XCTAssertNil(hook.usage)
        XCTAssertEqual(hook.event.folder, "b")
    }

    func testScriptTextKeepsTheRules() {
        let s = CodexHooks.script
        XCTAssertTrue(s.hasPrefix("#!/bin/sh\n"))
        XCTAssertTrue(s.contains("http://127.0.0.1:4318" + CodexHooks.path))
        XCTAssertTrue(s.contains("-m 2 "))
        XCTAssertFalse(s.contains("exit 1"))
        XCTAssertFalse(s.contains("exit 2"))
        XCTAssertFalse(s.contains("hookSpecificOutput"))
        XCTAssertFalse(s.contains("transcript_path"))
        XCTAssertFalse(s.contains("get prompt"))
    }

    // MARK: Adding the page

    func testCodexPageIsAddedOnceAfterClaude() throws {
        let grid = Grid(columns: 5, rows: 3)
        let config = HostConfig.defaultConfig
        XCTAssertFalse(config.hasCodexTile)
        let added = try XCTUnwrap(config.addingCodexPage(grid: grid))
        let ids = added.pages.map(\.pageID)
        XCTAssertEqual(ids.firstIndex(of: "codex"), (ids.firstIndex(of: "claude") ?? -1) + 1)
        XCTAssertEqual(added.pages.count, config.pages.count + 1)
        XCTAssertNoThrow(try added.validate(grid: grid))
        XCTAssertTrue(added.hasCodexTile)
        XCTAssertNil(added.addingCodexPage(grid: grid))
        // Every other page is as it was.
        XCTAssertEqual(added.pages.filter { $0.pageID != "codex" }, config.pages)
        XCTAssertEqual(added.layoutVersion, config.layoutVersion)
        // The page's layouts are valid for every variant.
        let page = CodexPage.page
        XCTAssertNoThrow(try page.validateLayouts())
        XCTAssertEqual(Set(page.layouts.keys), [.padPortrait, .phonePortrait])
        // A taken page ID, or an existing Codex tile, means no page is added.
        var taken = config
        taken.pages.append(PageConfig(pageID: "codex", title: "Mine", controls: []))
        XCTAssertNil(taken.addingCodexPage(grid: grid))
        var tile = config
        tile.pages[0].controls.append(ControlConfig(controlID: "cx", kind: .key, col: 4, row: 2, show: .codexFiveHour))
        XCTAssertTrue(tile.hasCodexTile)
        XCTAssertNil(tile.addingCodexPage(grid: grid))
        // No Claude page: after the last page that is not dynamic.
        let plain = HostConfig(pages: [PageConfig(pageID: "main", title: "Deck", controls: []),
                                       PageConfig(pageID: "apps", title: "Apps", controls: [], dynamic: .apps)])
        XCTAssertEqual(plain.addingCodexPage(grid: grid)?.pages.map(\.pageID), ["main", "codex", "apps"])
    }

    func testEnsuringCodexPageAddsPageWhenCodexTileExistsOnlyOnHome() throws {
        let grid = Grid(columns: 5, rows: 3)
        var config = HostConfig.defaultConfig
        // Home ("ana") has a Codex tile whose controlID collides with CodexPage.page.
        config.pages[0].controls[1] = ControlConfig(controlID: "codexHalkalar", kind: .key,
                                                    col: 3, row: 0, colSpan: 2, show: .codexRings)
        config.pages[0].layouts = [:]
        XCTAssertTrue(config.hasCodexTile)
        XCTAssertFalse(config.hasDedicatedCodexPage)
        XCTAssertNil(config.addingCodexPage(grid: grid))

        let ensured = try XCTUnwrap(config.ensuringCodexPage(grid: grid))
        XCTAssertNoThrow(try ensured.validate(grid: grid))
        let ids = ensured.pages.map(\.pageID)
        XCTAssertEqual(ids.firstIndex(of: "codex"), (ids.firstIndex(of: "claude") ?? -1) + 1)
        let codex = try XCTUnwrap(ensured.pages.first { $0.pageID == "codex" })
        XCTAssertTrue(codex.controls.contains { $0.controlID == "codexHalkalar2" && $0.show == .codexRings })
        XCTAssertNotNil(codex.layouts[.padPortrait]?["codexHalkalar2"])
        XCTAssertNotNil(codex.layouts[.phonePortrait]?["codexHalkalar2"])
    }

    func testEnsuringCodexPageSkipsDedicatedCodexPage() throws {
        let grid = Grid(columns: 5, rows: 3)
        let withCodex = try XCTUnwrap(HostConfig.defaultConfig.ensuringCodexPage(grid: grid))
        XCTAssertTrue(withCodex.hasDedicatedCodexPage)
        XCTAssertNil(withCodex.ensuringCodexPage(grid: grid))

        // A Codex tile on a non-Home page (like Deck) counts as a dedicated Codex surface.
        var onDeck = HostConfig.defaultConfig
        let deckIndex = try XCTUnwrap(onDeck.pages.firstIndex { $0.pageID == "main" })
        onDeck.pages[deckIndex].controls.append(ControlConfig(controlID: "deckCodex", kind: .key,
                                                            col: 4, row: 2, show: .codexFiveHour))
        XCTAssertTrue(onDeck.hasDedicatedCodexPage)
        XCTAssertNil(onDeck.ensuringCodexPage(grid: grid))
    }

    func testAddTemplateCodexInsertsAndPreventsDuplicate() throws {
        let grid = Grid(columns: 5, rows: 3)
        let added = try HostConfig.defaultConfig.applying(.addTemplate(.codex), grid: grid)
        let ids = added.pages.map(\.pageID)
        XCTAssertEqual(ids.firstIndex(of: "codex"), (ids.firstIndex(of: "claude") ?? -1) + 1)
        XCTAssertThrowsError(try added.applying(.addTemplate(.codex), grid: grid))
    }
}
