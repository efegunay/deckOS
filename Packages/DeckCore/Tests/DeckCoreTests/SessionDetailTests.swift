import XCTest
@testable import DeckCore

/// Session detail on `claude.sessionList` rows (protocol.md 7.6 `TileRow.info`, security.md
/// 5.2-5.4): built on the Mac from hooks, status line files and OTLP, matched by session id,
/// which never goes on the wire.
final class SessionDetailTests: XCTestCase {
    let now: Double = 1_796_918_400
    let sid = "9f1c2d3e-aaaa-bbbb-cccc-0123456789ab"

    func event(_ name: String, session: String, cwd: String = "/Users/efe/Projects/deckOS") -> ClaudeHookEvent {
        let json = #"{"session_id":"\#(session)","hook_event_name":"\#(name)","cwd":"\#(cwd)"}"#
        return ClaudeHookEvent.parse(Data(json.utf8))!
    }

    func point(_ type: ClaudeTokenType, _ value: Double, session: String? = nil, model: String = "m",
               cumulative: Bool = false) -> ClaudeTokenPoint {
        let s = session ?? sid
        return ClaudeTokenPoint(seriesKey: "\(s)|\(model)|\(type.rawValue)", type: type, value: value,
                                cumulative: cumulative, sessionID: s)
    }

    // MARK: Limits

    func testInfoLimits() {
        let i = TileRowInfo(started: -5, active: .nan, model: String(repeating: "x", count: 40), context: 1.7,
                            cost: 2e6, tokensIn: 5e12, tokensCached: -1, tokensOut: .infinity)
        XCTAssertEqual(i.started, 0)
        XCTAssertNil(i.active)
        XCTAssertEqual(i.model?.count, TileRowInfo.maxModelLength)
        XCTAssertEqual(i.context, 1)
        XCTAssertEqual(i.cost, TileRowInfo.maxCost)
        XCTAssertEqual(i.tokensIn, TileRowInfo.maxTokens)
        XCTAssertEqual(i.tokensCached, 0)
        XCTAssertNil(i.tokensOut)
        XCTAssertNil(TileRowInfo(model: "").model)
        // Off the wire, the remote applies the same limits.
        let wire = Data(#"{"context":4,"cost":-3,"model":"\#(String(repeating: "y", count: 50))"}"#.utf8)
        let decoded = try? JSONDecoder().decode(TileRowInfo.self, from: wire)
        XCTAssertEqual(decoded?.checked, TileRowInfo(model: String(repeating: "y", count: 32), context: 1, cost: 0))
    }

    func testRowWithoutInfoHasNoKey() throws {
        let data = try JSONEncoder().encode(TileRow(label: "a", status: "idle"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("info"))
        let row = TileRow(label: "a", status: "idle", info: TileRowInfo(started: 1, tokensOut: 2))
        XCTAssertEqual(try JSONDecoder().decode(TileRow.self, from: JSONEncoder().encode(row)), row)
    }

    // MARK: Status line file names

    func testFileNameGivesSessionID() {
        XCTAssertEqual(ClaudeStatusSample.sessionID(fileName: "\(sid).json"), sid)
        XCTAssertNil(ClaudeStatusSample.sessionID(fileName: "unknown.json"), "matches no session")
        XCTAssertNil(ClaudeStatusSample.sessionID(fileName: "a b.json"))
        XCTAssertNil(ClaudeStatusSample.sessionID(fileName: ".json"))
        XCTAssertNil(ClaudeStatusSample.sessionID(fileName: "\(sid).tmp"))
    }

    func testUsageKeepsNewestSamplePerSession() {
        let old = ClaudeStatusSample(updatedAt: now - 100, costUSD: 1, model: "Old", sessionID: "a")
        let new = ClaudeStatusSample(updatedAt: now - 10, costUSD: 2, model: "New", sessionID: "a")
        let other = ClaudeStatusSample(updatedAt: now - 5, costUSD: 3)
        let u = ClaudeUsage(samples: [old, new, other], now: now)
        XCTAssertEqual(u.bySession.keys.sorted(), ["a"])
        XCTAssertEqual(u.bySession["a"]?.model, "New")
    }

    // MARK: OTLP

    func testOTLPPointCarriesValidSessionIDOnly() throws {
        func export(_ session: String) -> Data {
            Data(#"""
            {"resourceMetrics":[{"scopeMetrics":[{"metrics":[{"name":"claude_code.token.usage",
             "sum":{"dataPoints":[{"attributes":[{"key":"session.id","value":{"stringValue":"\#(session)"}},
              {"key":"type","value":{"stringValue":"output"}}],"asInt":"5"}]}}]}]}]}
            """#.utf8)
        }
        XCTAssertEqual(try XCTUnwrap(OTLPTokenUsage.parse(export(sid))).first?.sessionID, sid)
        XCTAssertNil(try XCTUnwrap(OTLPTokenUsage.parse(export("../x"))).first?.sessionID)
    }

    // MARK: Accumulators

    func testTotalsPerSessionAndType() {
        var t = ClaudeSessionTracker()
        t.apply(event("SessionStart", session: sid), at: now)
        t.apply(event("SessionStart", session: "other"), at: now)
        t.record([point(.input, 100), point(.cacheCreation, 20), point(.cacheRead, 5_000), point(.output, 7),
                  point(.output, 3, session: "other"), point(.output, 9, session: "notListed")], at: now + 1)
        t.record([point(.input, 1)], at: now + 2)
        let tokens = t.sessions[sid]?.tokens
        XCTAssertEqual(tokens?.input, 121)
        XCTAssertEqual(tokens?.cached, 5_000)
        XCTAssertEqual(tokens?.output, 7)
        XCTAssertEqual(t.sessions["other"]?.tokens?.output, 3)
        XCTAssertNil(t.sessions["notListed"], "points never add a session")
        XCTAssertEqual(t.sessions["other"]?.tokens?.input, 0)
    }

    func testTotalsCapped() {
        var tokens = ClaudeSessionTokens()
        for _ in 0..<1_500 { tokens.add(point(.output, 1e9)) }
        XCTAssertEqual(tokens.output, ClaudeSessionTokens.maxTotal)
    }

    func testCumulativeBaselinePerSeries() {
        var t = ClaudeSessionTracker()
        t.apply(event("SessionStart", session: sid), at: now)
        // First value of a series is its baseline, as in the rate tracker.
        t.record([point(.output, 1_000, cumulative: true)], at: now)
        t.record([point(.output, 1_400, cumulative: true)], at: now + 10)
        XCTAssertEqual(t.sessions[sid]?.tokens?.output, 400)
        // Independent of the rate tracker's series cap: the session keeps its own baseline.
        t.record([point(.output, 1_500, cumulative: true)], at: now + 20)
        XCTAssertEqual(t.sessions[sid]?.tokens?.output, 500)
        // A smaller total means the series restarted.
        t.record([point(.output, 50, cumulative: true)], at: now + 30)
        XCTAssertEqual(t.sessions[sid]?.tokens?.output, 550)
    }

    func testAtMostSixteenSeriesPerSession() {
        var tokens = ClaudeSessionTokens()
        for i in 0..<ClaudeSessionTokens.maxSeries {
            tokens.add(point(.input, 10, model: "m\(i)", cumulative: true))
            tokens.add(point(.input, 11, model: "m\(i)", cumulative: true))
        }
        XCTAssertEqual(tokens.input, Double(ClaudeSessionTokens.maxSeries))
        // A 17th series is not remembered, so it never counts.
        tokens.add(point(.input, 10, model: "extra", cumulative: true))
        tokens.add(point(.input, 50, model: "extra", cumulative: true))
        XCTAssertEqual(tokens.input, Double(ClaudeSessionTokens.maxSeries))
        // Delta points need no baseline.
        tokens.add(point(.input, 4, model: "extra"))
        XCTAssertEqual(tokens.input, Double(ClaudeSessionTokens.maxSeries) + 4)
    }

    func testTotalsGoWithTheSession() {
        var t = ClaudeSessionTracker()
        t.apply(event("SessionStart", session: sid), at: now)
        t.record([point(.output, 10)], at: now)
        t.apply(event("SessionEnd", session: sid), at: now + 1)
        t.apply(event("SessionStart", session: sid), at: now + 2)
        XCTAssertNil(t.sessions[sid]?.tokens, "a new session with the same id starts from zero")
        t.record([point(.output, 10)], at: now + 3)
        // Stale: no hook for 2 hours.
        t.record([point(.output, 10)], at: now + 3 + ClaudeSessionTracker.staleAfter + 1)
        XCTAssertNil(t.sessions[sid])
    }

    func testStartedIsFirstHookAndActiveIsLast() {
        var t = ClaudeSessionTracker()
        t.apply(event("SessionStart", session: sid), at: now - 3_600)
        t.apply(event("UserPromptSubmit", session: sid), at: now - 60)
        let s = t.sessions[sid]
        XCTAssertEqual(s?.started, now - 3_600)
        XCTAssertEqual(s?.lastSeen, now - 60)
    }

    // MARK: Tile

    func dashboard() -> DashboardState {
        var t = ClaudeSessionTracker()
        t.apply(event("SessionStart", session: sid), at: now - 3_600.4)
        t.apply(event("UserPromptSubmit", session: sid), at: now - 60)
        t.apply(event("Stop", session: "other", cwd: "/Users/efe/mixr"), at: now - 30)
        t.record([point(.input, 1_000), point(.cacheCreation, 200), point(.cacheRead, 30_000),
                  point(.output, 450)], at: now - 20)
        let file = ClaudeStatusSample(updatedAt: now - 5, costUSD: 3.456, contextPercent: 41.26,
                                      model: "Opus 5.5", sessionID: ClaudeStatusSample.sessionID(fileName: "\(sid).json"))
        let unknown = ClaudeStatusSample(updatedAt: now - 1, costUSD: 99, contextPercent: 90, model: "Ghost",
                                         sessionID: ClaudeStatusSample.sessionID(fileName: "unknown.json"))
        var d = DashboardState(claude: ClaudeUsage(samples: [file, unknown], now: now), now: now,
                               sessions: t.list(now: now))
        d.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return d
    }

    func testRowInfoFromHooksStatusLineAndTokens() throws {
        let s = dashboard().state(for: .claudeSessionList, title: nil, overVPN: false, pairedDevices: 1,
                                  rowInfo: true)
        let rows = try XCTUnwrap(s.rows)
        let deck = try XCTUnwrap(rows.first { $0.label == "deckOS" }?.info)
        XCTAssertEqual(deck, TileRowInfo(started: (now - 3_600).rounded(), active: now - 60, model: "Opus 5.5",
                                         context: 0.413, cost: 3.46, tokensIn: 1_200, tokensCached: 30_000,
                                         tokensOut: 450))
        // No status line file of its own, no tokens: only the hook times. `unknown.json` matches nothing.
        let mixr = try XCTUnwrap(rows.first { $0.label == "mixr" }?.info)
        XCTAssertEqual(mixr, TileRowInfo(started: now - 30, active: now - 30))
    }

    func testNoInfoByDefault() {
        let s = dashboard().state(for: .claudeSessionList, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.rows?.compactMap(\.info), [])
    }

    func config(action: Action?) -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "p", title: "P", controls: [
            ControlConfig(controlID: "list", kind: .key, col: 0, row: 0, colSpan: 2, rowSpan: 2, action: action,
                          show: .claudeSessionList),
        ])])
    }

    func core(_ c: HostConfig) -> HostCore {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: c,
                            grid: Grid(columns: 5, rows: 3),
                            app: AppInfo(name: "DeckHost", version: "0.1.0", build: "1"))
        core.dashboard = dashboard()
        return core
    }

    func testHostSendsInfoOnlyWithoutAction() throws {
        let plain = core(config(action: nil)).controlStates()["list"]
        XCTAssertEqual(plain?.rows?.compactMap(\.info).count, 2)
        let withAction = core(config(action: .openApp(bundleID: "com.apple.Terminal"))).controlStates()["list"]
        XCTAssertEqual(withAction?.rows?.count, 2)
        XCTAssertEqual(withAction?.rows?.compactMap(\.info), [], "a tap on an action tile is `input` (7.6)")
    }

    func testNoSessionIDOrPathOnTheWire() throws {
        let state = try XCTUnwrap(core(config(action: nil)).controlStates()["list"])
        let wire = String(decoding: try JSONEncoder().encode(ControlStatePatch(diff: ControlState(), state)),
                          as: UTF8.self)
        XCTAssertTrue(wire.contains("tokensCached"))
        XCTAssertTrue(wire.contains("Opus 5.5"))
        for secret in [sid, "other", "/Users", "Projects", "unknown", "Ghost"] {
            XCTAssertFalse(wire.contains(secret), secret)
        }
    }
}
