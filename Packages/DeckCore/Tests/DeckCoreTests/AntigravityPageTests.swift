import Foundation
import XCTest
@testable import DeckCore

/// The Antigravity page (security.md 5.21, protocol.md 7.6): hook bodies, the activity tracker,
/// the tiles, the hooks.json merge, the hook script, Needs You, tabs, theme and adding the page.
final class AntigravityPageTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!

    func body(_ fields: String) -> Data { Data("{\(fields)}".utf8) }

    // MARK: Hook bodies

    func testParseMapsAntigravityEventsToSessionStates() {
        let cases: [(String, ClaudeHookEvent.Kind)] = [
            ("SessionStart", .sessionStart),
            ("PreInvocation", .userPromptSubmit),
            ("PostToolUse", .postToolUse),
            ("PostInvocation", .postToolUse),
            ("Stop", .stop),
        ]
        for (name, kind) in cases {
            let hook = AntigravityHook.parse(body(
                #""session_id":"8ebb561f-8f10","hook_event_name":"\#(name)","cwd":"/Users/e/Developer/deckOS""#))
            XCTAssertEqual(hook?.event.kind, kind, name)
            XCTAssertEqual(hook?.event.folder, "deckOS", name)
            XCTAssertEqual(hook?.completesTurn, name == "Stop")
        }
        XCTAssertEqual(Set(AntigravityHook.kinds.keys), Set(AntigravityHooks.events))
    }

    func testParseRejectsBadInput() {
        XCTAssertNil(AntigravityHook.parse(Data("not json".utf8)))
        XCTAssertNil(AntigravityHook.parse(body(#""session_id":"a/b","hook_event_name":"Stop""#)))
        XCTAssertNil(AntigravityHook.parse(body(#""session_id":"a","hook_event_name":"UnknownEvent""#)))
        XCTAssertNil(AntigravityHook.parse(body(#""hook_event_name":"Stop""#)))
        XCTAssertNil(AntigravityHook.parse(Data(repeating: 32, count: LocalHTTP.maxBodyBytes + 1)))
    }

    func testParseTakesTokensOnlyFromPostInvocation() throws {
        let fields = #""session_id":"s1","input_tokens":12000,"cached_input_tokens":9000,"output_tokens":300,"context_window":200000,"model":"gemini-3-pro\u0007""#
        let post = try XCTUnwrap(AntigravityHook.parse(body(#""hook_event_name":"PostInvocation","# + fields)))
        XCTAssertEqual(post.usage, AntigravityTokenUsage(input: 12000, cached: 9000, output: 300,
                                                         contextWindow: 200000))
        XCTAssertEqual(post.model, "gemini-3-pro")
        XCTAssertEqual(post.usage?.contextShare ?? 0, 0.06, accuracy: 1e-9)
        XCTAssertEqual(post.usage?.points.map(\.value), [3000, 9000, 300])
        XCTAssertEqual(post.usage?.points.map(\.seriesKey),
                       ["antigravity.input", "antigravity.cached", "antigravity.output"])
        let stop = try XCTUnwrap(AntigravityHook.parse(body(#""hook_event_name":"Stop","# + fields)))
        XCTAssertNil(stop.usage)
        let bad = try XCTUnwrap(AntigravityHook.parse(body(
            #""session_id":"s1","hook_event_name":"PostInvocation","input_tokens":"12","cached_input_tokens":50,"output_tokens":-1,"context_window":1e30"#)))
        XCTAssertNil(bad.usage)
        let capped = try XCTUnwrap(AntigravityHook.parse(body(
            #""session_id":"s1","hook_event_name":"PostInvocation","input_tokens":10,"cached_input_tokens":50,"output_tokens":null"#)))
        XCTAssertEqual(capped.usage, AntigravityTokenUsage(input: 10, cached: 10, output: 0))
        XCTAssertNil(capped.usage?.contextShare)
    }

    // MARK: Tracker and tiles

    func hook(_ name: String, _ id: String = "s1", time: Double? = nil,
              tokens: (Double, Double, Double)? = nil, window: Double? = nil) -> AntigravityHook {
        var fields = #""session_id":"\#(id)","hook_event_name":"\#(name)","cwd":"/x/\#(id)-dir","model":"gemini-3-pro""#
        if let time { fields += #","time":\#(time)"# }
        if let t = tokens { fields += #","input_tokens":\#(t.0),"cached_input_tokens":\#(t.1),"output_tokens":\#(t.2)"# }
        if let window { fields += #","context_window":\#(window)"# }
        return AntigravityHook.parse(body(fields))!
    }

    func testActivityTracksSessionsTokensAndToday() {
        var a = AntigravityActivity()
        let t0 = 1_765_000_000.0
        a.apply(hook("SessionStart"), at: t0, timeZone: utc)
        a.apply(hook("PreInvocation", time: t0 + 1), at: t0 + 1, timeZone: utc)
        a.apply(hook("PostInvocation", time: t0 + 5, tokens: (1000, 600, 100), window: 10000),
                at: t0 + 5, timeZone: utc)
        a.apply(hook("PostToolUse", "s2", time: t0 + 6), at: t0 + 6, timeZone: utc)
        var snap = a.snapshot(now: t0 + 10, timeZone: utc)
        XCTAssertEqual(snap.sessions?.map(\.status), [.running, .running])
        XCTAssertEqual(snap.sessions?.first { $0.sessionID == "s1" }?.tokens?.input, 400)
        XCTAssertEqual(snap.sessions?.first { $0.sessionID == "s1" }?.tokens?.cached, 600)
        XCTAssertEqual(snap.tokens?.perMinute, 1100)
        XCTAssertEqual(snap.today.tokens, 1100)
        XCTAssertEqual(snap.today.turns, 0)
        XCTAssertEqual(snap.models["s1"], "gemini-3-pro")
        XCTAssertEqual(snap.latestContext, 0.1)
        // Stop completes the turn and counts it.
        a.apply(hook("Stop", time: t0 + 20), at: t0 + 20, timeZone: utc)
        a.apply(hook("PostInvocation", time: t0 + 19, tokens: (10, 0, 5)), at: t0 + 21, timeZone: utc)
        snap = a.snapshot(now: t0 + 22, timeZone: utc)
        XCTAssertEqual(snap.sessions?.first { $0.sessionID == "s1" }?.status, .idle)
        XCTAssertEqual(snap.today.tokens, 1115)
        XCTAssertEqual(snap.today.turns, 1)
        // Midnight rollover clears today's counts.
        let next = a.snapshot(now: t0 + 86_400, timeZone: utc)
        XCTAssertEqual(next.today.tokens, 0)
        XCTAssertEqual(next.today.turns, 0)
    }

    func testTilesBeforeAnyHookPointToSetup() {
        let state = DashboardState(now: 1000)
        for source in [DashboardSource.antigravitySessionList, .antigravityTokenRate, .antigravityToday] {
            XCTAssertTrue(source.isAntigravityHookTile)
            let s = state.state(for: source, title: nil, overVPN: false, pairedDevices: 1)
            XCTAssertEqual(s.subtitle, "Waiting for data\nSet up Antigravity in deckOS on the Mac", source.rawValue)
            XCTAssertEqual(s.title, source.defaultTitle)
        }
        XCTAssertFalse(DashboardSource.codexSessionList.isAntigravityHookTile)
    }

    func testSessionListTodayAndTokenTiles() {
        var a = AntigravityActivity()
        let t0 = 1_765_000_000.0
        a.apply(hook("PreInvocation"), at: t0, timeZone: utc)
        a.apply(hook("PostInvocation", tokens: (2000, 0, 500)), at: t0 + 1, timeZone: utc)
        a.apply(hook("Stop", "s2"), at: t0 + 2, timeZone: utc)
        var state = DashboardState(timeZone: utc, now: t0 + 30)
        state.antigravityActivity = a.snapshot(now: t0 + 30, timeZone: utc)
        let list = state.state(for: .antigravitySessionList, title: nil, overVPN: false, pairedDevices: 1,
                               rowInfo: true)
        XCTAssertEqual(list.subtitle, "1 running\n1 idle")
        XCTAssertEqual(list.rows?.map(\.label), ["s1-dir", "s2-dir"])
        XCTAssertEqual(list.rows?.first?.info?.model, "gemini-3-pro")
        XCTAssertEqual(list.rows?.first?.info?.tokensOut, 500)
        XCTAssertNil(state.state(for: .antigravitySessionList, title: nil, overVPN: false, pairedDevices: 1)
                        .rows?.first?.info)
        let today = state.state(for: .antigravityToday, title: "Today", overVPN: false, pairedDevices: 1)
        XCTAssertEqual(today.subtitle, "2.5K\ntokens · 1 turn")
        XCTAssertEqual(today.title, "Today")
        let rate = state.state(for: .antigravityTokenRate, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(rate.subtitle, "2.5K\noutput 500 · cache 0")
        XCTAssertEqual(rate.series?.count, ClaudeTokenTracker.buckets)
    }

    func testNeedsYouIncludesAntigravityFinishedTurns() {
        let now = 1_765_000_000.0
        var state = DashboardState(timeZone: utc, now: now)
        state.antigravityActivity = AntigravityActivitySnapshot(sessions: [
            ClaudeSessionInfo(sessionID: "ag1", folder: "deckOS", status: .idle, since: now - 120,
                              lastSeen: now - 120, finishedAt: now - 120),
        ])
        let tile = state.state(for: .homeNeedsYou, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(tile.subtitle, "1 finished")
        XCTAssertEqual(tile.rows?.first?.tool, NeedsYou.antigravityTool)
        XCTAssertEqual(tile.rows?.first?.status, NeedsYou.finishedStatus)
        XCTAssertEqual(tile.rows?.first?.label, "deckOS")
    }

    // MARK: hooks.json

    func testHooksMergeKeepsUserGroupsAndReplacesOurs() throws {
        let path = "/Users/e/Library/Application Support/deckOS/bin/deckos-antigravity-hook"
        let fresh = try AntigravityHooks.plan(current: nil, scriptPath: path)
        XCTAssertFalse(fresh.unchanged)
        let parsed = try JSONValue.parse(fresh.newText)
        guard case .object(let group)? = parsed[AntigravityHooks.groupKey] else {
            return XCTFail("no deckos group")
        }
        XCTAssertEqual(group.first(where: { $0.0 == "enabled" })?.1, .bool(true))
        for event in AntigravityHooks.flatEvents {
            XCTAssertNotNil(parsed[AntigravityHooks.groupKey]?[event], event)
        }
        guard case .array(let postTool)? = parsed[AntigravityHooks.groupKey]?["PostToolUse"] else {
            return XCTFail("no PostToolUse")
        }
        XCTAssertEqual(postTool.first?["matcher"], .string("*"))
        // Applying again changes nothing.
        XCTAssertTrue(try AntigravityHooks.plan(current: fresh.newText, scriptPath: path).unchanged)
        // User's own groups stay; old deckOS handlers in other groups are removed.
        let own = """
        {
          "user-guard": {
            "enabled": true,
            "PreToolUse": [{"matcher": "run_command", "hooks": [{"type": "command", "command": "/bin/true"}]}],
            "Stop": [
              {"type": "command", "command": "say done"},
              {"type": "command", "command": "'/old/deckOS/bin/deckos-antigravity-hook' Stop"}
            ]
          },
          "old-deckos": {
            "Stop": [{"type": "command", "command": "'/old/deckOS/bin/deckos-antigravity-hook' Stop"}]
          }
        }
        """
        let plan = try AntigravityHooks.plan(current: own, scriptPath: path)
        let merged = try JSONValue.parse(plan.newText)
        XCTAssertNotNil(merged["user-guard"]?["PreToolUse"])
        XCTAssertNil(merged["old-deckos"])
        XCTAssertFalse(plan.newText.contains("/old/deckOS"))
        guard case .array(let stop)? = merged["user-guard"]?["Stop"] else { return XCTFail("no Stop") }
        XCTAssertEqual(stop.count, 1)
        XCTAssertEqual(stop[0]["command"], .string("say done"))
        XCTAssertThrowsError(try AntigravityHooks.plan(current: "[1]", scriptPath: path))
        XCTAssertThrowsError(try AntigravityHooks.plan(current: "{", scriptPath: path))
    }

    // MARK: Script

    func runScript(_ input: String, arguments: [String] = ["--dry-run"],
                   setup: ((URL) throws -> Void)? = nil) throws -> (status: Int32, out: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aghook-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try setup?(dir)
        // Never post to a live DeckHost on 127.0.0.1:4318 while running tests.
        let fakeCurl = dir.appendingPathComponent("curl")
        try Data("#!/bin/sh\nexit 7\n".utf8).write(to: fakeCurl)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeCurl.path)
        let body = AntigravityHooks.script.replacingOccurrences(of: "/usr/bin/curl",
                                                                with: ClaudeSettings.shellQuote(fakeCurl.path))
        XCTAssertNotEqual(body, AntigravityHooks.script, "test stub must replace /usr/bin/curl")
        let script = dir.appendingPathComponent(AntigravityHooks.scriptName)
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

    func testScriptSendsOnlyAllowedFields() throws {
        let input = #"{"conversationId":"8ebb561f-8f10","workspacePaths":["/Users/e/Developer/my \"app\""],"modelName":"gemini-3-pro","prompt":"SECRET PROMPT","transcriptPath":"/Users/e/.gemini/transcript.jsonl","tokenUsage":{"promptTokenCount":12000,"cachedContentTokenCount":9000,"candidatesTokenCount":300,"contextWindow":200000}}"#
        let r = try runScript(input, arguments: ["--dry-run", "PostInvocation"])
        XCTAssertEqual(r.status, 0)
        XCTAssertFalse(r.out.contains("SECRET"))
        XCTAssertFalse(r.out.contains("transcript"))
        XCTAssertFalse(r.out.contains("Developer"))
        let hook = try XCTUnwrap(AntigravityHook.parse(Data(r.out.utf8)), r.out)
        XCTAssertEqual(hook.event.sessionID, "8ebb561f-8f10")
        XCTAssertEqual(hook.event.kind, .postToolUse)
        XCTAssertEqual(hook.model, "gemini-3-pro")
        XCTAssertEqual(hook.usage, AntigravityTokenUsage(input: 12000, cached: 9000, output: 300,
                                                         contextWindow: 200000))
        XCTAssertNotNil(hook.event.time)
        if let folder = hook.event.folder { XCTAssertTrue(folder.hasPrefix("my app"), folder) }
    }

    func testScriptReadsTokensFromTranscriptOnPostInvocation() throws {
        let line = #"{"step_index":5,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-13T19:22:30Z","model":"gemini-4-neon-medium","input_tokens":2000,"cache_read_tokens":10000,"output_tokens":300,"thinking":"SECRET THINKING","content":"SECRET CONTENT"}"#
        let writeTranscript: (URL) throws -> Void = { home in
            let geminiDir = home.appendingPathComponent(".gemini/antigravity/logs")
            try FileManager.default.createDirectory(at: geminiDir, withIntermediateDirectories: true)
            let transcript = geminiDir.appendingPathComponent("transcript.jsonl")
            try Data((line + "\n").utf8).write(to: transcript)
            let outside = home.appendingPathComponent("outside.jsonl")
            try Data((line + "\n").utf8).write(to: outside)
        }
        // Run with step_index (5) >= initialNumSteps (4): reads tokens and prefers model from transcript.
        let r = try runScript("", arguments: ["--dry-run", "PostInvocation"], setup: { _ in })
        XCTAssertEqual(r.out, "")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agtx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeTranscript(dir)
        let tp = dir.appendingPathComponent(".gemini/antigravity/logs/transcript.jsonl").path
        let outsidePath = dir.appendingPathComponent("outside.jsonl").path

        // Never post to a live DeckHost on 127.0.0.1:4318 while running tests.
        let fakeCurl = dir.appendingPathComponent("curl")
        try Data("#!/bin/sh\nexit 7\n".utf8).write(to: fakeCurl)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeCurl.path)
        let body = AntigravityHooks.script.replacingOccurrences(of: "/usr/bin/curl",
                                                                with: ClaudeSettings.shellQuote(fakeCurl.path))
        XCTAssertNotEqual(body, AntigravityHooks.script, "test stub must replace /usr/bin/curl")
        let script = dir.appendingPathComponent(AntigravityHooks.scriptName)
        try Data(body.utf8).write(to: script)
        func invoke(_ input: String) throws -> (Int32, String) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [script.path, "--dry-run", "PostInvocation"]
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

        let valid = try invoke(#"{"conversationId":"c1","workspacePaths":["/a/deckOS"],"modelName":"auto","initialNumSteps":4,"transcriptPath":"\#(tp)"}"#)
        XCTAssertEqual(valid.0, 0)
        XCTAssertFalse(valid.1.contains("SECRET"))
        XCTAssertFalse(valid.1.contains("transcript"))
        let hook = try XCTUnwrap(AntigravityHook.parse(Data(valid.1.utf8)), valid.1)
        XCTAssertEqual(hook.model, "gemini-4-neon-medium")
        XCTAssertEqual(hook.usage, AntigravityTokenUsage(input: 12000, cached: 10000, output: 300))

        // Older step_index (5 < initialNumSteps 6) is skipped to avoid double-counting.
        let stale = try invoke(#"{"conversationId":"c1","workspacePaths":["/a/deckOS"],"modelName":"auto","initialNumSteps":6,"transcriptPath":"\#(tp)"}"#)
        let staleHook = try XCTUnwrap(AntigravityHook.parse(Data(stale.1.utf8)), stale.1)
        XCTAssertNil(staleHook.usage)

        // Path outside $HOME/.gemini/ is rejected.
        let outside = try invoke(#"{"conversationId":"c1","workspacePaths":["/a/deckOS"],"modelName":"auto","initialNumSteps":4,"transcriptPath":"\#(outsidePath)"}"#)
        let outsideHook = try XCTUnwrap(AntigravityHook.parse(Data(outside.1.utf8)), outside.1)
        XCTAssertNil(outsideHook.usage)
    }

    func testScriptDropsBadInputAndPrintsEmptyJSONNormally() throws {
        XCTAssertEqual(try runScript(#"{"conversationId":"a b"}"#, arguments: ["--dry-run", "Stop"]).out, "")
        XCTAssertEqual(try runScript("not json", arguments: ["--dry-run", "Stop"]).out, "")
        let r = try runScript(#"{"conversationId":"s1","workspacePaths":["/a/b"]}"#, arguments: ["Stop"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.out, "{}\n")
        let stop = try runScript(#"{"conversationId":"s1","workspacePaths":["/a/b"]}"#,
                               arguments: ["--dry-run", "Stop"])
        let hook = try XCTUnwrap(AntigravityHook.parse(Data(stop.out.utf8)), stop.out)
        XCTAssertNil(hook.usage)
        XCTAssertEqual(hook.event.folder, "b")
    }

    func testScriptTextKeepsTheRules() {
        let s = AntigravityHooks.script
        XCTAssertTrue(s.hasPrefix("#!/bin/sh\n"))
        XCTAssertTrue(s.contains("http://127.0.0.1:4318" + AntigravityHooks.path))
        XCTAssertTrue(s.contains("-m 2 "))
        XCTAssertTrue(s.contains("\"$HOME\"/.gemini/*"))
        XCTAssertFalse(s.contains("exit 1"))
        XCTAssertFalse(s.contains("exit 2"))
        XCTAssertFalse(s.contains("lastUserInput"))
        XCTAssertFalse(s.contains("get prompt"))
        XCTAssertFalse(s.contains("get content"))
        XCTAssertFalse(s.contains("get thinking"))
    }

    // MARK: Adding the page, tabs, and theme

    func testAntigravityPageIsAddedOnceAfterCodexOrClaude() throws {
        let grid = Grid(columns: 5, rows: 3)
        let withCodex = try XCTUnwrap(HostConfig.defaultConfig.addingCodexPage(grid: grid))
        XCTAssertFalse(withCodex.hasAntigravityTile)
        let added = try XCTUnwrap(withCodex.addingAntigravityPage(grid: grid))
        let ids = added.pages.map(\.pageID)
        XCTAssertEqual(ids.firstIndex(of: "antigravity"), (ids.firstIndex(of: "codex") ?? -1) + 1)
        XCTAssertNoThrow(try added.validate(grid: grid))
        XCTAssertTrue(added.hasAntigravityTile)
        XCTAssertNil(added.addingAntigravityPage(grid: grid))
        let withoutCodex = try XCTUnwrap(HostConfig.defaultConfig.addingAntigravityPage(grid: grid))
        let noCodexIDs = withoutCodex.pages.map(\.pageID)
        XCTAssertEqual(noCodexIDs.firstIndex(of: "antigravity"), (noCodexIDs.firstIndex(of: "claude") ?? -1) + 1)
        XCTAssertNoThrow(try AntigravityPage.page.validateLayouts())
        XCTAssertEqual(Set(AntigravityPage.page.layouts.keys), [.padPortrait, .phonePortrait])
    }

    func testTabsAndThemeForAntigravity() {
        XCTAssertEqual(PageTheme(pageID: AntigravityPage.pageID), .antigravity)
        let pages = ["ana", "claude", CodexPage.pageID, AntigravityPage.pageID, "audio", "muzik", "main", "apps"]
            .map { PageLayout(pageID: $0, title: $0, controls: []) }
        let tabs = PageTabs.tabs(for: pages)
        let aiTab = tabs.first { $0.id == PageTabs.aiTabID }
        XCTAssertEqual(aiTab?.pageIDs, ["claude", CodexPage.pageID, AntigravityPage.pageID])
        let solo = PageTabs.tabs(for: [PageLayout(pageID: AntigravityPage.pageID, title: "Antigravity", controls: [])])
        XCTAssertEqual(solo.map(PageTabSymbols.symbol(for:)), ["atom"])
    }

    func testEnsuringAntigravityPageIgnoresHomeTileAndDeduplicatesIDs() throws {
        let grid = Grid(columns: 5, rows: 3)
        var config = HostConfig.defaultConfig
        config.pages[0].controls[1] = ControlConfig(controlID: "antigravityRings", kind: .key,
                                                    col: 3, row: 0, colSpan: 2, show: .antigravityToday)
        config.pages[0].layouts = [:]
        XCTAssertTrue(config.hasAntigravityTile)
        XCTAssertFalse(config.hasDedicatedAntigravityPage)
        XCTAssertNil(config.addingAntigravityPage(grid: grid))

        let ensured = try XCTUnwrap(config.ensuringAntigravityPage(grid: grid))
        XCTAssertNoThrow(try ensured.validate(grid: grid))
        let page = try XCTUnwrap(ensured.pages.first { $0.pageID == AntigravityPage.pageID })
        XCTAssertTrue(page.controls.contains {
            $0.controlID == "antigravityRings2" && $0.show == .antigravityRings
        })
        XCTAssertNotNil(page.layouts[.padPortrait]?["antigravityRings2"])
        XCTAssertNotNil(page.layouts[.phonePortrait]?["antigravityRings2"])
        XCTAssertNil(ensured.ensuringAntigravityPage(grid: grid))
    }

    func testAddTemplateAntigravityInsertsAfterCodexOrClaude() throws {
        let grid = Grid(columns: 5, rows: 3)
        let withoutCodex = try HostConfig.defaultConfig.applying(.addTemplate(.antigravity), grid: grid)
        let noCodexIDs = withoutCodex.pages.map(\.pageID)
        XCTAssertEqual(noCodexIDs.firstIndex(of: AntigravityPage.pageID),
                       (noCodexIDs.firstIndex(of: "claude") ?? -1) + 1)

        let withCodex = try HostConfig.defaultConfig.applying(.addTemplate(.codex), grid: grid)
            .applying(.addTemplate(.antigravity), grid: grid)
        let withCodexIDs = withCodex.pages.map(\.pageID)
        XCTAssertEqual(withCodexIDs.firstIndex(of: AntigravityPage.pageID),
                       (withCodexIDs.firstIndex(of: CodexPage.pageID) ?? -1) + 1)
        XCTAssertThrowsError(try withCodex.applying(.addTemplate(.antigravity), grid: grid))
    }

    // MARK: Usage rings & agy usage --json

    func testUsageCommandParsesAgyUsageJSON() throws {
        let now = 1_797_200_000.0
        let sample = """
        {"conversation_id":"","status":"SUCCESS","response":"SECRET","usage":{"total_tokens":0},"command":{"name":"usage","data":{"description":"desc","groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.86,"reset_time":"2026-12-20T17:43:25Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":0.47,"reset_time":"2026-12-13T22:43:25Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":1},{"id":"3p-5h","window":"5h","remaining_fraction":0.75,"reset_time":""}]}]}}}
        """
        let limits = try XCTUnwrap(AntigravityUsageCommand.parse(Data(sample.utf8), now: now))
        XCTAssertEqual(limits.updatedAt, now)
        XCTAssertEqual(limits.primary.short?.usedPercent ?? -1, 53, accuracy: 1e-6)
        XCTAssertEqual(limits.primary.short?.windowMinutes, 300)
        XCTAssertNotNil(limits.primary.short?.resetsAt)
        XCTAssertEqual(limits.primary.long?.usedPercent ?? -1, 14, accuracy: 1e-6)
        XCTAssertEqual(limits.primary.long?.windowMinutes, 10080)
        XCTAssertNotNil(limits.primary.long?.resetsAt)
        XCTAssertEqual(limits.thirdParty?.short?.usedPercent ?? -1, 25, accuracy: 1e-6)
        XCTAssertNil(limits.thirdParty?.short?.resetsAt)
        XCTAssertEqual(limits.thirdParty?.long?.usedPercent ?? -1, 0, accuracy: 1e-6)
        XCTAssertNil(limits.thirdParty?.long?.resetsAt)

        // Log lines before the JSON line are ignored via line fallback.
        let withLog = "I1213 server starting\n" + sample + "\n"
        let fromLog = try XCTUnwrap(AntigravityUsageCommand.parse(Data(withLog.utf8), now: now))
        XCTAssertEqual(fromLog, limits)
    }

    func testUsageCommandRejectsMalformedAndOversizedOutput() {
        let now = 1_797_200_000.0
        XCTAssertNil(AntigravityUsageCommand.parse(Data("not json".utf8), now: now))
        XCTAssertNil(AntigravityUsageCommand.parse(Data(
            #"{"status":"ERROR","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.5}]}]}}}"#.utf8),
            now: now))
        XCTAssertNil(AntigravityUsageCommand.parse(Data(
            #"{"status":"SUCCESS","command":{"name":"other","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.5}]}]}}}"#.utf8),
            now: now))
        XCTAssertNil(AntigravityUsageCommand.parse(Data(
            #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":1.5}]}]}}}"#.utf8),
            now: now))
        XCTAssertNil(AntigravityUsageCommand.parse(
            Data(repeating: 0x20, count: AntigravityUsageCommand.maxOutputBytes + 1), now: now))
    }

    func testAntigravityRingsStateAndTheme() throws {
        XCTAssertFalse(DashboardSource.antigravityRings.isAntigravityHookTile)
        XCTAssertEqual(DashboardSource.antigravityRings.defaultTitle, "Antigravity")

        let now = 1_797_200_000.0
        var state = DashboardState(timeZone: utc, now: now)
        let waiting = state.state(for: .antigravityRings, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(waiting.subtitle, "Waiting for data")
        XCTAssertEqual(waiting.theme, "antigravity")

        state.antigravity = .notInstalled
        XCTAssertEqual(state.state(for: .antigravityRings, title: nil, overVPN: false, pairedDevices: 1).subtitle,
                       "Antigravity CLI not found\nInstall agy CLI on the Mac")
        state.antigravity = .unavailable
        XCTAssertEqual(state.state(for: .antigravityRings, title: nil, overVPN: false, pairedDevices: 1).subtitle,
                       "Can't read limit\nSign in with agy login")
        state.antigravity = .failed
        XCTAssertEqual(state.state(for: .antigravityRings, title: nil, overVPN: false, pairedDevices: 1).subtitle,
                       "Antigravity CLI failed\nUpdate agy CLI")

        // Limits with Gemini 5-hour + Weekly + Claude/GPT 3rd ring (and missing short window variant).
        state.antigravity = .limits(AntigravityLimits(
            updatedAt: now,
            primary: AntigravityQuotaGroup(
                short: AntigravityRateWindow(usedPercent: 80, resetsAt: now + 4 * 3600, windowMinutes: 300),
                long: AntigravityRateWindow(usedPercent: 14, resetsAt: now - 10, windowMinutes: 10080)),
            thirdParty: AntigravityQuotaGroup(
                short: AntigravityRateWindow(usedPercent: 10, resetsAt: nil, windowMinutes: 300))))
        var s = state.state(for: .antigravityRings, title: nil, overVPN: false, pairedDevices: 1)
        var rings = try XCTUnwrap(s.rings)
        XCTAssertEqual(rings.map(\.label), ["5-hour", "Weekly", "Claude/GPT"])
        XCTAssertEqual(rings.map(\.text), ["80%", "0%", "10%"])
        XCTAssertEqual(rings[0].ahead, true)
        XCTAssertEqual(rings[0].mark, 0.2)
        XCTAssertEqual(rings[1].detail, "Reset")
        XCTAssertNil(rings[2].detail)
        XCTAssertEqual(s.subtitle, "5-hour 80% · Weekly 0% · Claude/GPT 10%")
        XCTAssertEqual(s.theme, "antigravity")

        // Active context from hooks takes the 3rd ring; missing short window reports "Not on this account".
        state.antigravity = .limits(AntigravityLimits(
            updatedAt: now,
            primary: AntigravityQuotaGroup(
                short: nil,
                long: AntigravityRateWindow(usedPercent: 25, resetsAt: now + 3 * 86400, windowMinutes: 10080)),
            thirdParty: AntigravityQuotaGroup(
                short: AntigravityRateWindow(usedPercent: 0, resetsAt: nil, windowMinutes: 300))))
        state.antigravityActivity = AntigravityActivitySnapshot(latestModel: "gemini-4-neon", latestContext: 0.42)
        s = state.state(for: .antigravityRings, title: nil, overVPN: false, pairedDevices: 1)
        rings = try XCTUnwrap(s.rings)
        XCTAssertEqual(rings.map(\.label), ["5-hour", "Weekly", "Context"])
        XCTAssertEqual(rings[0].text, "—")
        XCTAssertEqual(rings[0].detail, "Not on this account")
        XCTAssertEqual(rings[2].text, "42%")
        XCTAssertEqual(rings[2].detail, "gemini-4-neon")
    }

    func testAntigravityPageUsesRingsAndUpgradesUntouchedV1() throws {
        let grid = Grid(columns: 5, rows: 3)
        let page = AntigravityPage.page
        XCTAssertEqual(page.controls.map(\.show), [.antigravityRings, .antigravitySessionList, .antigravityToday])
        XCTAssertEqual(page.controls.first?.controlID, "antigravityRings")
        XCTAssertNoThrow(try page.validateLayouts())

        // Untouched pageV1 upgrades cleanly to page (with antigravity.rings).
        var withV1 = HostConfig.defaultConfig
        withV1.pages.insert(AntigravityPage.pageV1, at: 2)
        let upgraded = try XCTUnwrap(withV1.upgradingAntigravityPage(grid: grid))
        XCTAssertEqual(upgraded.pages[2], AntigravityPage.page)
        XCTAssertNoThrow(try upgraded.validate(grid: grid))
        XCTAssertNil(upgraded.upgradingAntigravityPage(grid: grid))

        // Edited pageV1 is left alone.
        var edited = withV1
        edited.pages[2].title = "My Antigravity"
        XCTAssertNil(edited.upgradingAntigravityPage(grid: grid))
    }
}
