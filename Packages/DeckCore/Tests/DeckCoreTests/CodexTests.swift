import XCTest
@testable import DeckCore

// Codex usage limit tiles (protocol.md 7.6, security.md 5.15).
final class CodexTests: XCTestCase {
    private func parse(_ s: String) -> CodexAppServer.Message { CodexAppServer.parse(Data(s.utf8)) }

    private let readAnswer = """
    {"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":42.4,"windowDurationMins":300,\
    "resetsAt":1765459200},"secondary":{"usedPercent":12,"windowDurationMins":10080,"resetsAt":1765900000},\
    "credits":{"hasCredits":false,"unlimited":false,"balance":null},"planType":"plus"}}}
    """

    func testFixedRequestLines() throws {
        let initLine = String(decoding: CodexAppServer.initializeLine, as: UTF8.self)
        XCTAssertTrue(initLine.hasSuffix("}\n"))
        let obj = try JSONSerialization.jsonObject(with: CodexAppServer.initializeLine) as? [String: Any]
        XCTAssertEqual(obj?["method"] as? String, "initialize")
        XCTAssertEqual(obj?["id"] as? Int, 1)
        let read = try JSONSerialization.jsonObject(with: CodexAppServer.readLine(id: 7)) as? [String: Any]
        XCTAssertEqual(read?["method"] as? String, "account/rateLimits/read")
        XCTAssertEqual(read?["id"] as? Int, 7)
        // Read ids never collide with `initialize`.
        let low = try JSONSerialization.jsonObject(with: CodexAppServer.readLine(id: 1)) as? [String: Any]
        XCTAssertEqual(low?["id"] as? Int, 2)
        XCTAssertEqual(String(decoding: CodexAppServer.initializedLine, as: UTF8.self), "{\"method\":\"initialized\"}\n")
        XCTAssertEqual(CodexAppServer.arguments, ["app-server"])
    }

    func testReadAnswerSortsWindowsByLength() {
        guard case .limits(let l) = parse(readAnswer) else { return XCTFail("no limits") }
        XCTAssertEqual(l.short, CodexRateWindow(usedPercent: 42.4, resetsAt: 1765459200, windowMinutes: 300))
        XCTAssertEqual(l.long, CodexRateWindow(usedPercent: 12, resetsAt: 1765900000, windowMinutes: 10080))
        // A weekly-only account: its one window is the long one, even as `primary`.
        let weekly = #"{"id":3,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":10080,"resetsAt":1765900000}}}}"#
        guard case .limits(let w) = parse(weekly) else { return XCTFail("no limits") }
        XCTAssertNil(w.short)
        XCTAssertEqual(w.long?.usedPercent, 5)
        // Without lengths: primary short, secondary long.
        let bare = #"{"id":3,"result":{"rateLimits":{"primary":{"usedPercent":1,"resetsAt":10},"secondary":{"usedPercent":2,"resetsAt":20}}}}"#
        guard case .limits(let b) = parse(bare) else { return XCTFail("no limits") }
        XCTAssertEqual(b.short?.usedPercent, 1)
        XCTAssertEqual(b.long?.usedPercent, 2)
        XCTAssertNil(b.short?.windowMinutes)
    }

    func testUpdatedNotification() {
        let note = #"{"method":"account/rateLimits/updated","params":{"rateLimits":{"primary":{"usedPercent":50,"windowDurationMins":300,"resetsAt":100}}}}"#
        guard case .limits(let l) = parse(note) else { return XCTFail("no limits") }
        XCTAssertEqual(l.short?.usedPercent, 50)
        // The same method sent as a request (with an id) is not taken.
        let asRequest = #"{"id":9,"method":"account/rateLimits/updated","params":{"rateLimits":{"primary":{"usedPercent":50,"resetsAt":100}}}}"#
        XCTAssertEqual(parse(asRequest), .ignored)
        XCTAssertEqual(parse(#"{"method":"account/updated","params":{"authMode":"chatgpt"}}"#), .ignored)
        XCTAssertEqual(parse(#"{"id":5,"method":"item/commandExecution/requestApproval","params":{}}"#), .ignored)
    }

    func testInitializeAndErrors() {
        XCTAssertEqual(parse(#"{"id":1,"result":{"userAgent":"codex"}}"#), .initialized)
        XCTAssertEqual(parse(#"{"id":1,"error":{"code":-32600,"message":"no"}}"#), .initializeFailed)
        XCTAssertEqual(parse(#"{"id":4,"error":{"code":-32600,"message":"not signed in"}}"#), .readFailed(id: 4))
        XCTAssertEqual(parse(#"{"id":4,"result":{}}"#), .readFailed(id: 4))
        XCTAssertEqual(parse(#"{"id":4,"result":{"rateLimits":{}}}"#), .readFailed(id: 4))
        XCTAssertEqual(parse(#"{"id":0,"result":{}}"#), .ignored)
        XCTAssertEqual(parse("not json"), .ignored)
        XCTAssertEqual(parse(#"{"id":"2","result":{}}"#), .ignored)
    }

    func testUntrustedNumbersAreCheckedAndClamped() {
        let s = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":250,"windowDurationMins":999999,"resetsAt":100},"secondary":{"usedPercent":"x","resetsAt":100}}}}"#
        guard case .limits(let l) = parse(s) else { return XCTFail("no limits") }
        XCTAssertEqual(l.short?.usedPercent, 100)
        XCTAssertNil(l.short?.windowMinutes)  // over 31 days: dropped, primary stays short
        XCTAssertNil(l.long)                   // wrong type: window dropped
        let neg = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":-4,"resetsAt":-1}}}}"#
        XCTAssertEqual(parse(neg), .limits(CodexLimits(short: CodexRateWindow(usedPercent: 0, resetsAt: nil))))
        let noUse = #"{"id":2,"result":{"rateLimits":{"primary":{"resetsAt":100}}}}"#
        XCTAssertEqual(parse(noUse), .readFailed(id: 2))
        let huge = Data(#"{"id":2,"result":{"pad":""#.utf8) + Data(repeating: 0x61, count: CodexAppServer.maxLineBytes)
            + Data(#""}}"#.utf8)
        XCTAssertEqual(CodexAppServer.parse(huge), .ignored)
    }

    func testLineBufferSplitsAndDropsLongLines() {
        var b = CodexLineBuffer()
        XCTAssertEqual(b.append(Data("ab".utf8)), [])
        XCTAssertEqual(b.append(Data("c\nde\nf".utf8)), [Data("abc".utf8), Data("de".utf8)])
        let long = Data(repeating: 0x61, count: CodexAppServer.maxLineBytes + 1)
        XCTAssertEqual(b.append(long), [])          // "f" + long: over the limit, dropped
        XCTAssertEqual(b.append(Data("aaa\nok\n".utf8)), [Data("ok".utf8)])
        XCTAssertEqual(b.append(Data("\n".utf8)), [Data()])
    }

    // MARK: Tiles

    private func dash(_ codex: CodexStatus?, now: Double = 1_000_000) -> DashboardState {
        var d = DashboardState(timeZone: TimeZone(identifier: "Europe/Istanbul")!, now: now)
        d.codex = codex
        return d
    }

    private func tile(_ d: DashboardState, _ source: DashboardSource, title: String? = nil) -> ControlState {
        d.state(for: source, title: title, overVPN: false, pairedDevices: 1)
    }

    func testCodexTilesShowLimitsLikeClaude() {
        let now = 1_000_000.0
        // 2 h into a 5 h window, 60% used: ahead of pace, full before the reset.
        let short = CodexRateWindow(usedPercent: 60, resetsAt: now + 3 * 3_600, windowMinutes: 300)
        let long = CodexRateWindow(usedPercent: 10, resetsAt: now + 6 * 86_400, windowMinutes: 10080)
        let d = dash(.limits(CodexLimits(short: short, long: long)), now: now)
        let five = tile(d, .codexFiveHour)
        XCTAssertEqual(five.title, "Codex 5-hour")
        XCTAssertEqual(five.value, 0.6)
        XCTAssertEqual(five.mark, 0.4)
        XCTAssertTrue(five.subtitle?.hasPrefix("60%\nResets ") == true)
        XCTAssertTrue(five.note?.hasPrefix("At this pace, full around ") == true)
        XCTAssertTrue(five.note?.hasSuffix(" 17:06") == true)
        // The same numbers give the same tile as Claude's 5-hour tile.
        var claude = DashboardState(timeZone: TimeZone(identifier: "Europe/Istanbul")!, now: now)
        claude.claude = ClaudeUsage(fiveHour: ClaudeRateWindow(usedPercent: 60, resetsAt: now + 3 * 3_600),
                                    limitsUpdatedAt: now)
        var claudeTile = claude.state(for: .claudeFiveHour, title: "Codex 5-hour", overVPN: false, pairedDevices: 1)
        claudeTile.title = five.title
        XCTAssertEqual(five, claudeTile)

        let week = tile(d, .codexSevenDay, title: "Week")
        XCTAssertEqual(week.title, "Week")
        XCTAssertEqual(week.value, 0.1)
        XCTAssertEqual(week.note, "At this pace, it lasts")
    }

    func testCodexPaceUsesTheWindowLengthCodexGives() {
        let now = 1_000_000.0
        // A 1-hour window, 30 min in: half passed.
        let w = CodexRateWindow(usedPercent: 20, resetsAt: now + 1_800, windowMinutes: 60)
        XCTAssertEqual(tile(dash(.limits(CodexLimits(short: w)), now: now), .codexFiveHour).mark, 0.5)
    }

    func testCodexTileStates() {
        XCTAssertEqual(tile(dash(nil), .codexFiveHour).subtitle, "Waiting for data")
        XCTAssertEqual(tile(dash(.notInstalled), .codexSevenDay).subtitle, "Codex not found\nInstall Codex CLI on the Mac")
        XCTAssertEqual(tile(dash(.unavailable), .codexFiveHour).subtitle,
                       "Can't read limit\nSign in to Codex with ChatGPT")
        let onlyLong = CodexLimits(long: CodexRateWindow(usedPercent: 3, resetsAt: 2_000_000))
        XCTAssertEqual(tile(dash(.limits(onlyLong)), .codexFiveHour).subtitle, "Not on this account")
        let past = CodexLimits(short: CodexRateWindow(usedPercent: 90, resetsAt: 999_000))
        let reset = tile(dash(.limits(past)), .codexFiveHour)
        XCTAssertEqual(reset.subtitle, "0% · reset")
        XCTAssertEqual(reset.value, 0)
        XCTAssertNil(reset.note)
    }

    func testConfigAcceptsCodexSources() throws {
        let json = """
        {"schemaVersion":1,"pages":[{"pageID":"p","title":"P","controls":[
          {"controlID":"c5","kind":"key","col":0,"row":0,"colSpan":2,"show":"codex.fiveHour"},
          {"controlID":"cw","kind":"key","col":2,"row":0,"show":"codex.sevenDay"}]}]}
        """
        let config = try JSONDecoder().decode(HostConfig.self, from: Data(json.utf8))
        XCTAssertEqual(config.pages[0].controls.map(\.show), [.codexFiveHour, .codexSevenDay])
    }
}

// Review follow-ups: optional `resetsAt`, the "did not start" state.
final class CodexFollowUpTests: XCTestCase {
    func testWindowWithoutResetTimeIsKept() {
        let s = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":40,"windowDurationMins":300}}}}"#
        guard case .limits(let l) = CodexAppServer.parse(Data(s.utf8)) else { return XCTFail("no limits") }
        XCTAssertEqual(l.short, CodexRateWindow(usedPercent: 40, resetsAt: nil, windowMinutes: 300))
        var d = DashboardState(now: 1_000)
        d.codex = .limits(l)
        let tile = d.state(for: .codexFiveHour, title: nil, overVPN: false, pairedDevices: 0)
        XCTAssertEqual(tile.subtitle, "40%")
        XCTAssertEqual(tile.value, 0.4)
        XCTAssertNil(tile.mark)
        XCTAssertNil(tile.note)
    }

    func testFailedStartTile() {
        var d = DashboardState(now: 1_000)
        d.codex = .failed
        XCTAssertEqual(d.state(for: .codexSevenDay, title: nil, overVPN: false, pairedDevices: 0).subtitle,
                       "Codex did not start\nUpdate Codex CLI")
    }
}
