import XCTest
@testable import DeckCore

/// `claude.rings` and the `rings` state field (protocol.md 7.6).
final class TileRingsTests: XCTestCase {
    private func rings(_ d: DashboardState) -> ControlState {
        d.state(for: .claudeRings, title: nil, overVPN: false, pairedDevices: 0)
    }

    func testWaitsForLimits() {
        let s = rings(DashboardState(now: 1_000))
        XCTAssertEqual(s.subtitle, "Waiting for data")
        XCTAssertNil(s.rings)
    }

    func testThreeRingsFromLimitsAndContext() {
        var d = DashboardState(now: 10_000)
        d.claude = ClaudeUsage(fiveHour: ClaudeRateWindow(usedPercent: 34, resetsAt: 15_000),
                               sevenDay: ClaudeRateWindow(usedPercent: 61, resetsAt: 500_000),
                               limitsUpdatedAt: 9_000, activeSessions: 1, model: "Opus", contextPercent: 20)
        let s = rings(d)
        XCTAssertEqual(s.title, "Claude")
        XCTAssertEqual(s.rings?.map(\.label), ["5-hour", "Weekly", "Context"])
        XCTAssertEqual(s.rings?.map(\.text), ["34%", "61%", "20%"])
        XCTAssertEqual(s.rings?[0].value, 0.34)
        XCTAssertEqual(s.rings?[2].detail, "Opus")
        XCTAssertNotNil(s.rings?[0].detail)
        // An older remote draws the 5-hour ring and one line.
        XCTAssertEqual(s.value, 0.34)
        XCTAssertEqual(s.subtitle, "5-hour 34% · Weekly 61% · Context 20%")
    }

    func testNoSessionAndMissingWindow() {
        var d = DashboardState(now: 10_000)
        d.claude = ClaudeUsage(fiveHour: ClaudeRateWindow(usedPercent: 100, resetsAt: 15_000),
                               limitsUpdatedAt: 9_000)
        let s = rings(d)
        XCTAssertEqual(s.rings?[0].ahead, true)
        XCTAssertEqual(s.rings?[1].text, "0%")
        XCTAssertEqual(s.rings?[1].value, 0)
        XCTAssertEqual(s.rings?[2].text, "—")
        XCTAssertEqual(s.rings?[2].detail, "No active session")
    }

    func testRingClampsWhatItDecodes() throws {
        let json = #"{"label":"\#(String(repeating: "L", count: 40))","value":7,"mark":-1,"text":"123456789012345","detail":"\#(String(repeating: "d", count: 80))","ahead":false}"#
        let ring = try JSONDecoder().decode(TileRing.self, from: Data(json.utf8))
        XCTAssertEqual(ring.label.count, TileRing.maxLabel)
        XCTAssertEqual(ring.value, 1)
        XCTAssertEqual(ring.mark, 0)
        XCTAssertEqual(ring.text.count, TileRing.maxText)
        XCTAssertEqual(ring.detail?.count, TileRing.maxDetail)
        XCTAssertNil(ring.ahead)
        XCTAssertEqual(TileRing(label: "x", value: .nan, text: "").value, 0)
    }

    func testPatchCarriesRings() throws {
        let old = ControlState(title: "Claude")
        let new = ControlState(title: "Claude", rings: [TileRing(label: "5-hour", value: 0.5, text: "50%")])
        let patch = ControlStatePatch(diff: old, new)
        let data = try JSONEncoder().encode(patch)
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: data)
        XCTAssertEqual(old.applying(back), new)
        let removed = ControlStatePatch(diff: new, old)
        XCTAssertEqual(new.applying(removed), old)
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(removed), as: UTF8.self).contains("\"rings\":null"))
    }
}
