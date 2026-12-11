import XCTest
@testable import DeckCore

/// Pace forecast on the Claude limit tiles (protocol.md 7.6): `mark` and `note`.
final class DashboardPaceTests: XCTestCase {
    let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    // 2026-12-10 16:00 UTC = 19:00 Istanbul (Thursday).
    let now: Double = 1_796_918_400

    func tile(_ source: DashboardSource, used: Double, resetsIn: Double) -> ControlState {
        let w = ClaudeRateWindow(usedPercent: used, resetsAt: now + resetsIn)
        let u = source == .claudeFiveHour ? ClaudeUsage(fiveHour: w, limitsUpdatedAt: now)
                                          : ClaudeUsage(sevenDay: w, limitsUpdatedAt: now)
        return DashboardState(claude: u, timeZone: istanbul, now: now)
            .state(for: source, title: nil, overVPN: false, pairedDevices: 1)
    }

    func testAheadOfPaceForecastsFullBeforeReset() throws {
        // 2 h of 5 h passed (40%), 60% used: 40% left at 30%/h -> full in 1 h 20 min, 20:20.
        let s = tile(.claudeFiveHour, used: 60, resetsIn: 3 * 3_600)
        XCTAssertEqual(try XCTUnwrap(s.mark), 0.4, accuracy: 1e-9)
        XCTAssertEqual(s.note, "At this pace, full around 20:20")
        XCTAssertGreaterThan(try XCTUnwrap(s.value), try XCTUnwrap(s.mark), "ahead of pace")
        XCTAssertEqual(s.subtitle, "60%\nResets 22:00", "subtitle keeps its form")
    }

    func testBehindPaceLasts() throws {
        let s = tile(.claudeFiveHour, used: 20, resetsIn: 2 * 3_600)
        XCTAssertEqual(try XCTUnwrap(s.mark), 0.6, accuracy: 1e-9)
        XCTAssertEqual(s.note, "At this pace, it lasts")
    }

    func testWeeklyForecastMoreThanADayAwayShowsWeekday() {
        // 1 of 7 days passed, 10% used: full after 9 more days -> after the reset: lasts.
        XCTAssertEqual(tile(.claudeSevenDay, used: 10, resetsIn: 6 * 86_400).note, "At this pace, it lasts")
        // 1 day passed, 50% used: full in 1 more day, Friday 19:00... exactly 86 400 s away.
        XCTAssertEqual(tile(.claudeSevenDay, used: 50, resetsIn: 6 * 86_400).note, "At this pace, full around Fri 19:00")
        // 2 days passed, 80% used: 0.5 day more -> 07:00 next morning (under a day: clock only).
        XCTAssertEqual(tile(.claudeSevenDay, used: 80, resetsIn: 5 * 86_400).note, "At this pace, full around 07:00")
    }

    func testNoForecastEarlyInWindowOrWithAlmostNoUse() {
        let early = tile(.claudeFiveHour, used: 30, resetsIn: 5 * 3_600 - 600)  // 10 min in (3%)
        XCTAssertNil(early.mark)
        XCTAssertNil(early.note)
        let idle = tile(.claudeFiveHour, used: 0.4, resetsIn: 3_600)
        XCTAssertNil(idle.mark)
        XCTAssertNil(idle.note)
    }

    func testFullWindow() {
        let s = tile(.claudeFiveHour, used: 100, resetsIn: 3_600)
        XCTAssertEqual(s.note, "Full")
        XCTAssertEqual(s.mark, 0.8)
    }

    func testOtherTilesHaveNoMark() {
        let s = DashboardState(tokens: ClaudeTokenRate(perMinute: 10, outputPerMinute: 1, cacheReadPerMinute: 2,
                                                       series: [0, 1]))
            .state(for: .claudeTokenRate, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertNil(s.mark)
        XCTAssertNil(s.note)
    }

    func testHostCopiesMarkAndNote() throws {
        let config = HostConfig(pages: [PageConfig(pageID: "pano", title: "Dashboard", controls: [
            ControlConfig(controlID: "limit", kind: .key, col: 0, row: 0, colSpan: 2, show: .claudeFiveHour),
        ])])
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config,
                            grid: Grid(columns: 5, rows: 3), app: AppInfo(name: "DeckHost", version: "0", build: "0"))
        core.dashboard = DashboardState(claude: ClaudeUsage(fiveHour: ClaudeRateWindow(usedPercent: 60, resetsAt: now + 3 * 3_600),
                                                            limitsUpdatedAt: now), timeZone: istanbul, now: now)
        let s = try XCTUnwrap(core.controlStates()["limit"])
        XCTAssertEqual(s.mark, 0.4)
        XCTAssertEqual(s.note, "At this pace, full around 20:20")
    }

    func testMarkAndNotePatchCoding() throws {
        let old = ControlState(title: "A", value: 0.5, mark: 0.4, note: "x")
        let new = ControlState(title: "A", value: 0.5, mark: 0.41)
        let patch = ControlStatePatch(diff: old, new)
        let data = try JSONEncoder().encode(patch)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"mark\":0.41"))
        XCTAssertTrue(text.contains("\"note\":null"))
        let decoded = try JSONDecoder().decode(ControlStatePatch.self, from: data)
        XCTAssertEqual(old.applying(decoded), new)
    }
}
