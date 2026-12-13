import XCTest
@testable import DeckCore

final class ScanFixTests: XCTestCase {
    func testHugeSpanIsOutsideGridNotATrap() {
        for control in [ControlConfig(controlID: "c", kind: .key, col: 1, row: 0, colSpan: Int.max),
                        ControlConfig(controlID: "c", kind: .key, col: 0, row: 1, rowSpan: Int.max)] {
            let config = HostConfig(pages: [PageConfig(pageID: "p", title: "", controls: [control])])
            XCTAssertThrowsError(try config.validate(grid: Grid(columns: 6, rows: 4))) {
                XCTAssertEqual($0 as? ConfigError, .controlOutsideGrid(controlID: "c"))
            }
        }
        XCTAssertTrue(GridSlot(col: 4, row: 3, colSpan: 2).fits(in: Grid(columns: 6, rows: 4)))
        XCTAssertFalse(GridSlot(col: 5, row: 3, colSpan: 2).fits(in: Grid(columns: 6, rows: 4)))
    }

    func testCompactGridCapsAHugeRowSpan() {
        let item = CompactGrid.Item(controlID: "a", kind: .key,
                                    slot: GridSlot(col: 0, row: 0, colSpan: 2, rowSpan: Int.max))
        let r = CompactGrid.reflow([item])
        XCTAssertEqual(r.slots["a"]?.rowSpan, CompactGrid.maxRows)
        XCTAssertEqual(r.rows, CompactGrid.maxRows)
    }

    func testOpenableURLRefusesEveryKindOfSpace() {
        XCTAssertNotNil(Action.openableURL("https://example.com/a?b=c"))
        for hidden in ["\u{3000}", "\u{2003}", "\u{20}", "\u{A0}", "\u{85}", "\u{200B}", "\u{2028}", "\u{FEFF}"] {
            XCTAssertNil(Action.openableURL("https://example.com/a\(hidden)b"), hidden.debugDescription)
        }
    }

    func testClockCardShowsTheNewerLimitsLikeTheTile() throws {
        let now = 1_000_000.0
        let sample = ClaudeStatusSample(updatedAt: now - 60,
                                        fiveHour: ClaudeRateWindow(usedPercent: 10, resetsAt: now + 3_600))
        var d = DashboardState(claude: ClaudeUsage(samples: [sample], now: now), now: now)
        d.plan = ClaudePlanLimits(updatedAt: now - 5,
                                  fiveHour: ClaudeRateWindow(usedPercent: 42, resetsAt: now + 3_600))
        XCTAssertEqual(d.claudeLimits()?.fiveHour?.usedPercent, 42)
        XCTAssertEqual(d.clockCard(promptsShown: 0, readsNowPlaying: false).summary.first?.text, "42%")
    }

    func testControlChangeBytes() {
        XCTAssertEqual(midiControlChange(channel: 5, 102, 7), .midi([0xB4, 102, 7]))
        XCTAssertEqual(PushEndpoint.encodeToken(Data([0xFB, 0xFF, 0xFE])), "-__-")
    }

    func testCleanStillCutsAtMaxScalars() throws {
        let long = String(repeating: "a", count: ClaudeChat.maxScalars + 10)
        let cleaned = try XCTUnwrap(ClaudeChat.clean("\u{200B}" + long))
        XCTAssertEqual(cleaned, String(repeating: "a", count: ClaudeChat.maxScalars) + "…")
        // Tabs count too: each becomes one space.
        let tabs = "b" + String(repeating: "\t", count: ClaudeChat.maxScalars) + "a"
        XCTAssertEqual(ClaudeChat.clean(tabs), "b…")
    }

    /// DeckHost's refusal log looks for these bytes before it decodes a frame (security.md 11).
    func testErrorFramesCarryTheirType() throws {
        let frame = try WireCoding.encode(Envelope(re: 1, .error(ErrorBody(code: .rateLimited))))
        XCTAssertNotNil(frame.range(of: Data(#""type":"error""#.utf8)))
    }
}
