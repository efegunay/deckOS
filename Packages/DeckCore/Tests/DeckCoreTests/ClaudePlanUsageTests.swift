import XCTest
@testable import DeckCore

// Claude limits from `claude -p /usage` and the off-Mac estimate (security.md 5.17, protocol.md 7.6).
final class ClaudePlanUsageTests: XCTestCase {
    // The shape Claude Code 2.1.345 printed on a Mac (numbers changed).
    private let reportLine = """
    {"type":"assistant","message":{"model":"<synthetic>","content":[{"type":"text","text":"..."}]},\
    "usage_report":{"session":{"total_cost_usd":0,"model_usage":{}},"rate_limits":{"limits":[\
    {"kind":"session","group":"session","percent":44,"resets_at":"2026-12-11T18:10:00.419915+00:00",\
    "scope":null,"severity":"normal","is_active":false},\
    {"kind":"weekly_all","group":"weekly","percent":47,"resets_at":"2026-12-15T03:00:00.419936+00:00",\
    "scope":null,"severity":"normal","is_active":true},\
    {"kind":"weekly_scoped","group":"weekly","percent":5,"resets_at":"2026-12-15T03:00:00.420113+00:00",\
    "scope":{"model":{"display_name":"Fable"},"surface":null},"severity":"normal","is_active":false}],\
    "extra_usage":{"is_enabled":false,"monthly_limit":1000,"used_credits":10,"utilization":1,"currency":"USD"}}}}
    """

    private func output(_ lines: String...) -> Data { Data(lines.joined(separator: "\n").utf8) }

    func testFixedArguments() {
        XCTAssertEqual(ClaudeUsageCommand.arguments, ["-p", "/usage", "--output-format", "stream-json", "--verbose",
                                                      "--no-session-persistence", "--strict-mcp-config",
                                                      "--settings",
                                                      #"{"disableAllHooks":true}"#])
        XCTAssertTrue(ClaudeUsageCommand.executableCandidates.allSatisfy { $0.hasPrefix("/") || $0.hasPrefix("~/") })
        XCTAssertGreaterThanOrEqual(ClaudeUsageCommand.interval, 600, "the usage endpoint is rate limited")
    }

    func testParsesSessionAndWeeklyRows() throws {
        let out = output(#"{"type":"system","subtype":"init","cwd":"/Users/x"}"#, reportLine,
                         #"{"type":"result","total_cost_usd":0,"num_turns":0}"#)
        let l = try XCTUnwrap(ClaudeUsageCommand.parse(out, now: 100))
        XCTAssertEqual(l.updatedAt, 100)
        XCTAssertEqual(l.fiveHour, ClaudeRateWindow(usedPercent: 44, resetsAt: 1_797_012_600))
        XCTAssertEqual(l.sevenDay, ClaudeRateWindow(usedPercent: 47, resetsAt: 1_797_303_600))
    }

    func testNoReportGivesNil() {
        // API-key session or rate limited: the text comes without `usage_report`.
        XCTAssertNil(ClaudeUsageCommand.parse(output(#"{"type":"assistant","message":{"content":[]}}"#), now: 1))
        XCTAssertNil(ClaudeUsageCommand.parse(Data("not json\n{]".utf8), now: 1))
        XCTAssertNil(ClaudeUsageCommand.parse(Data(), now: 1))
        // Only scoped rows: nothing the tiles show.
        let scoped = #"{"type":"assistant","usage_report":{"rate_limits":{"limits":[{"kind":"weekly_scoped","percent":5,"resets_at":"2026-12-15T03:00:00Z"}]}}}"#
        XCTAssertNil(ClaudeUsageCommand.parse(output(scoped), now: 1))
        // `usage_report` on a line that is not an assistant message is ignored.
        let other = reportLine.replacingOccurrences(of: #""type":"assistant""#, with: #""type":"user""#)
        XCTAssertNil(ClaudeUsageCommand.parse(output(other), now: 1))
        // Over-size output is not read.
        var big = Data(reportLine.utf8)
        big.append(Data(repeating: 0x20, count: ClaudeUsageCommand.maxOutputBytes))
        XCTAssertNil(ClaudeUsageCommand.parse(big, now: 1))
    }

    func testUntrustedRowValues() throws {
        func row(_ pct: String, _ reset: String) -> Data {
            output(#"{"type":"assistant","usage_report":{"rate_limits":{"limits":[{"kind":"session","percent":\#(pct),"resets_at":\#(reset)}]}}}"#)
        }
        XCTAssertEqual(ClaudeUsageCommand.parse(row("250", #""2026-12-11T18:10:00Z""#), now: 0)?.fiveHour?.usedPercent, 100)
        XCTAssertEqual(ClaudeUsageCommand.parse(row("-3", #""2026-12-11T18:10:00Z""#), now: 0)?.fiveHour?.usedPercent, 0)
        XCTAssertNil(ClaudeUsageCommand.parse(row(#""44""#, #""2026-12-11T18:10:00Z""#), now: 0))
        XCTAssertNil(ClaudeUsageCommand.parse(row("44", "1765476600"), now: 0))
        XCTAssertNil(ClaudeUsageCommand.parse(row("44", #""tomorrow""#), now: 0))
        XCTAssertNil(ClaudeUsageCommand.parse(row("44", #""1970-01-01T00:00:00Z""#), now: 0))
        // A wrong-typed row is skipped, the good one kept.
        let mixed = #"{"type":"assistant","usage_report":{"rate_limits":{"limits":[7,{"kind":"weekly_all","percent":3,"resets_at":"2026-12-15T03:00:00+03:00"}]}}}"#
        let l = try XCTUnwrap(ClaudeUsageCommand.parse(output(mixed), now: 0))
        XCTAssertEqual(l.sevenDay?.resetsAt, 1_797_292_800)
    }

    func testISOSeconds() {
        XCTAssertEqual(ClaudeUsageCommand.isoSeconds("2026-12-11T18:10:00Z"), 1_797_012_600)
        XCTAssertEqual(ClaudeUsageCommand.isoSeconds("2026-12-11T18:10:00.5Z"), 1_797_012_600)
        XCTAssertEqual(ClaudeUsageCommand.isoSeconds("2026-12-11T21:10:00.123456789+03:00"), 1_797_012_600)
        XCTAssertNil(ClaudeUsageCommand.isoSeconds("2026-12-11T18:10:00.Z"))
        XCTAssertNil(ClaudeUsageCommand.isoSeconds(String(repeating: "2", count: 41)))
    }

    // MARK: - Tiles

    func testLimitTilesUseNewerSource() {
        var d = DashboardState(now: 1_000)
        XCTAssertEqual(d.state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 0).subtitle,
                       "Veri bekleniyor")
        // `/usage` alone fills the tiles (no Claude Code session on the Mac).
        d.plan = ClaudePlanLimits(updatedAt: 900, fiveHour: ClaudeRateWindow(usedPercent: 44, resetsAt: 5_000),
                                  sevenDay: ClaudeRateWindow(usedPercent: 47, resetsAt: 500_000))
        XCTAssertEqual(d.state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 0).value, 0.44)
        XCTAssertEqual(d.state(for: .claudeSevenDay, title: nil, overVPN: false, pairedDevices: 0).value, 0.47)
        // A newer status line value wins; an older one does not.
        d.claude = ClaudeUsage(fiveHour: ClaudeRateWindow(usedPercent: 50, resetsAt: 5_000), limitsUpdatedAt: 950)
        XCTAssertEqual(d.state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 0).value, 0.5)
        d.claude?.limitsUpdatedAt = 800
        XCTAssertEqual(d.state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 0).value, 0.44)
        // A report window whose reset passed shows as reset.
        d.now = 6_000
        XCTAssertEqual(d.state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 0).subtitle,
                       "%0 · sıfırlandı")
    }

    func testOffMacSourceDecodes() throws {
        XCTAssertEqual(DashboardSource(rawValue: "claude.offMac"), .claudeOffMac)
        XCTAssertEqual(DashboardSource.claudeOffMac.defaultTitle, "Claude bulut")
    }

    // MARK: - Local cost

    private func sample(_ cost: Double) -> ClaudeStatusSample { ClaudeStatusSample(updatedAt: 0, costUSD: cost) }

    func testLocalCostMeter() {
        var m = ClaudeLocalCostMeter()
        m.update(["a": sample(5)])
        XCTAssertEqual(m.total, 0, "cost before DeckHost started is not counted")
        m.update(["a": sample(5.5), "b": sample(0.25)])
        XCTAssertEqual(m.total, 0.75, accuracy: 1e-9)
        m.update(["a": sample(0.1), "b": sample(0.25)])  // a was cleared
        XCTAssertEqual(m.total, 0.85, accuracy: 1e-9)
        m.update(["b": sample(0.25)])
        // a was only missing from one update: just its increase counts.
        m.update(["a": sample(0.2), "b": sample(.infinity)])
        XCTAssertEqual(m.total, 0.95, accuracy: 1e-9)
        m.update(["c": sample(1)])  // started after DeckHost
        XCTAssertEqual(m.total, 1.95, accuracy: 1e-9)
    }

    // MARK: - Estimator

    private let reset = 1_765_476_600.0
    private func w(_ pct: Double, _ r: Double? = nil) -> ClaudeRateWindow { ClaudeRateWindow(usedPercent: pct, resetsAt: r ?? reset) }

    func testCalibrationAndEstimate() throws {
        let utc = TimeZone(identifier: "UTC")!
        let t0 = reset - 4 * 3_600  // 14:10 UTC
        var e = ClaudeOffMacEstimator()
        XCTAssertNil(e.estimate(now: t0, timeZone: utc, tokensPerDollar: nil))
        e.add(fiveHour: w(10), localTotal: 0, at: t0)
        // Mac only: +4% for $2 → $0.50 per 1%.
        e.add(fiveHour: w(12), localTotal: 1, at: t0 + 600)
        e.add(fiveHour: w(14), localTotal: 2, at: t0 + 1_200)
        XCTAssertEqual(e.dollarsPerPercent, 0.5)
        // Cloud only: +6% with no local spend.
        e.add(fiveHour: w(20), localTotal: 2, at: t0 + 1_800)
        // Mixed: +5% while the Mac spent $1 (2%): 3% off the Mac. Ratio 0.2 is low (mixed in).
        e.add(fiveHour: w(25), localTotal: 3, at: t0 + 2_400)
        let est = try XCTUnwrap(e.estimate(now: t0 + 2_400, timeZone: utc, tokensPerDollar: 100_000))
        XCTAssertEqual(e.dollarsPerPercent, 0.5, "upper quartile ignores the mixed stretch")
        XCTAssertEqual(est.todayPercent, 9, accuracy: 1e-9)
        XCTAssertEqual(est.windowPercent, 9, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(est.todayUSD), 4.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(est.todayTokens), 450_000, accuracy: 1e-3)
    }

    func testBeforeCalibrationAndNewWindow() throws {
        let utc = TimeZone(identifier: "UTC")!
        let t0 = reset - 3_600
        var e = ClaudeOffMacEstimator()
        e.add(fiveHour: w(10), localTotal: 0, at: t0)
        e.add(fiveHour: w(13), localTotal: 0, at: t0 + 600)       // off the Mac
        e.add(fiveHour: w(15), localTotal: 0.05, at: t0 + 1_200)  // Mac spent: unknown split, Mac's
        var est = try XCTUnwrap(e.estimate(now: t0 + 1_200, timeZone: utc, tokensPerDollar: 1))
        XCTAssertEqual(est.todayPercent, 3)
        XCTAssertNil(est.todayUSD)
        XCTAssertNil(est.todayTokens)
        // The window reset: everything in the new window is new use; the old window's share drops.
        e.add(fiveHour: w(2, reset + 18_000), localTotal: 0.05, at: reset + 600)
        est = try XCTUnwrap(e.estimate(now: reset + 600, timeZone: utc, tokensPerDollar: nil))
        XCTAssertEqual(est.windowPercent, 2)
        XCTAssertEqual(est.todayPercent, 5)
        // The next day starts at zero.
        est = try XCTUnwrap(e.estimate(now: reset + 86_400, timeZone: utc, tokensPerDollar: nil))
        XCTAssertEqual(est.todayPercent, 0)
    }

    func testStoredRatiosAreChecked() {
        let e = ClaudeOffMacEstimator(ratios: [.nan, -1, 0.3, 5_000] + Array(repeating: 0.4, count: 30))
        XCTAssertEqual(e.ratios.count, ClaudeOffMacEstimator.maxRatios)
        XCTAssertTrue(e.ratios.allSatisfy { $0 == 0.4 })
    }

    func testOffMacTile() {
        let utc = TimeZone(identifier: "UTC")!
        var d = DashboardState(timeZone: utc, now: reset - 3_000)
        XCTAssertEqual(d.state(for: .claudeOffMac, title: nil, overVPN: false, pairedDevices: 0).subtitle,
                       "Veri bekleniyor")
        d.offMac.add(fiveHour: w(10), localTotal: 0, at: reset - 4_000)
        d.offMac.add(fiveHour: w(14), localTotal: 0, at: reset - 3_400)
        XCTAssertEqual(d.state(for: .claudeOffMac, title: nil, overVPN: false, pairedDevices: 0).subtitle,
                       "Bugün %4 · pencere %4\nKalibrasyon bekleniyor")
        d.offMac = ClaudeOffMacEstimator(ratios: [0.5])
        d.offMac.add(fiveHour: w(10), localTotal: 0, at: reset - 4_000)
        d.offMac.add(fiveHour: w(14), localTotal: 0, at: reset - 3_400)
        let s = d.state(for: .claudeOffMac, title: nil, overVPN: false, pairedDevices: 0)
        XCTAssertEqual(s.title, "Claude bulut")
        XCTAssertEqual(s.subtitle, "~$2,00\nBugün %4 · pencere %4")
    }
}
