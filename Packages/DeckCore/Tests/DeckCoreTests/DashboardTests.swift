import XCTest
@testable import DeckCore

/// Dashboard tiles and the Claude Code statusline bridge (protocol.md 7.6, security.md 5.2).
final class DashboardTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)
    let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    // 2026-12-10 16:00:00 UTC = 19:00 in Istanbul.
    let now = 1_796_918_400.0

    /// The example from the Claude Code statusline docs, plus fields we must drop.
    func statusJSON(fiveHour: Double = 23.5, fiveReset: Double = 1_796_926_800,
                    sevenDay: Double = 41.2, sevenReset: Double = 1_797_238_800) -> Data {
        """
        {"session_id":"abc123","transcript_path":"/Users/efe/.claude/projects/x/t.jsonl",
         "cwd":"/Users/efe/Developer/secret-project",
         "workspace":{"current_dir":"/Users/efe/Developer/secret-project"},
         "model":{"id":"claude-opus-5-5","display_name":"Opus 5.5"},
         "cost":{"total_cost_usd":0.01234,"total_duration_ms":45000},
         "context_window":{"total_input_tokens":15500,"context_window_size":200000,"used_percentage":8},
         "rate_limits":{"five_hour":{"used_percentage":\(fiveHour),"resets_at":\(fiveReset)},
                        "seven_day":{"used_percentage":\(sevenDay),"resets_at":\(sevenReset)}}}
        """.data(using: .utf8)!
    }

    // MARK: Parsing untrusted statusline files

    func testParseKeepsOnlyNumbersAndModel() throws {
        let s = try XCTUnwrap(ClaudeStatusSample.parse(statusJSON(), updatedAt: now))
        XCTAssertEqual(s.fiveHour, ClaudeRateWindow(usedPercent: 23.5, resetsAt: 1_796_926_800))
        XCTAssertEqual(s.sevenDay, ClaudeRateWindow(usedPercent: 41.2, resetsAt: 1_797_238_800))
        XCTAssertEqual(s.costUSD, 0.01234)
        XCTAssertEqual(s.contextPercent, 8)
        XCTAssertEqual(s.model, "Opus 5.5")
        XCTAssertEqual(s.updatedAt, now)
    }

    func testParseWithoutRateLimits() throws {
        // API-key users and the first moments of a session have no rate_limits (statusline docs).
        let json = #"{"model":{"display_name":"Sonnet"},"cost":{"total_cost_usd":1.5}}"#
        let s = try XCTUnwrap(ClaudeStatusSample.parse(Data(json.utf8), updatedAt: now))
        XCTAssertNil(s.fiveHour)
        XCTAssertNil(s.sevenDay)
        XCTAssertEqual(s.costUSD, 1.5)
    }

    func testParseRejectsOversizeAndNonJSON() {
        XCTAssertNil(ClaudeStatusSample.parse(Data("not json".utf8), updatedAt: now))
        XCTAssertNil(ClaudeStatusSample.parse(Data("[1,2]".utf8), updatedAt: now))
        var big = Data(#"{"model":{"display_name":""#.utf8)
        big.append(Data(repeating: UInt8(ascii: "a"), count: ClaudeStatusSample.maxBytes))
        big.append(Data(#""}}"#.utf8))
        XCTAssertNil(ClaudeStatusSample.parse(big, updatedAt: now))
    }

    func testParseDropsWrongTypesAndClampsRanges() throws {
        let json = """
        {"model":{"display_name":"  Evil\\u0000\\nName that is far too long for a tile, really  "},
         "cost":{"total_cost_usd":-5},
         "context_window":{"used_percentage":250},
         "rate_limits":{"five_hour":{"used_percentage":"42","resets_at":1796926800},
                        "seven_day":{"used_percentage":-3,"resets_at":true}}}
        """
        let s = try XCTUnwrap(ClaudeStatusSample.parse(Data(json.utf8), updatedAt: now))
        XCTAssertNil(s.fiveHour, "a string percentage is not a number")
        XCTAssertNil(s.sevenDay, "a bool reset time is not a number")
        XCTAssertNil(s.costUSD, "negative cost is dropped")
        XCTAssertEqual(s.contextPercent, 100)
        let model = try XCTUnwrap(s.model)
        XCTAssertLessThanOrEqual(model.count, ClaudeStatusSample.maxModelLength)
        XCTAssertFalse(model.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
        XCTAssertTrue(model.hasPrefix("Evil"))
    }

    func testParseWrongObjectTypesDoNotFailTheFile() throws {
        let json = #"{"rate_limits":"none","cost":[1],"model":{"display_name":"Opus"}}"#
        let s = try XCTUnwrap(ClaudeStatusSample.parse(Data(json.utf8), updatedAt: now))
        XCTAssertNil(s.fiveHour)
        XCTAssertNil(s.costUSD)
        XCTAssertEqual(s.model, "Opus")
    }

    // MARK: Combining sessions

    func testUsageTakesNewestLimitsAndCountsActiveSessions() {
        let old = ClaudeStatusSample(updatedAt: now - 300, fiveHour: ClaudeRateWindow(usedPercent: 10, resetsAt: now + 3600),
                                     costUSD: 1, contextPercent: 50, model: "Sonnet")
        let new = ClaudeStatusSample(updatedAt: now - 10, fiveHour: ClaudeRateWindow(usedPercent: 30, resetsAt: now + 3600),
                                     costUSD: 2, contextPercent: 20, model: "Opus")
        let stale = ClaudeStatusSample(updatedAt: now - 7200, costUSD: 100, model: "Old")
        let u = ClaudeUsage(samples: [old, stale, new], now: now)
        XCTAssertEqual(u.fiveHour?.usedPercent, 30)
        XCTAssertEqual(u.limitsUpdatedAt, now - 10)
        XCTAssertEqual(u.activeSessions, 2)
        XCTAssertEqual(u.activeCostUSD, 3)
        XCTAssertEqual(u.model, "Opus")
        XCTAssertEqual(u.contextPercent, 20)
    }

    func testUsageDropsWindowAfterReset() {
        let s = ClaudeStatusSample(updatedAt: now - 60,
                                   fiveHour: ClaudeRateWindow(usedPercent: 90, resetsAt: now - 1),
                                   sevenDay: ClaudeRateWindow(usedPercent: 40, resetsAt: now + 86_400 * 3))
        let u = ClaudeUsage(samples: [s], now: now)
        XCTAssertNil(u.fiveHour)
        XCTAssertEqual(u.sevenDay?.usedPercent, 40)
        XCTAssertNotNil(u.limitsUpdatedAt)
    }

    // MARK: Tile states

    func dashboard(_ usage: ClaudeUsage?) -> DashboardState {
        DashboardState(claude: usage, timeZone: istanbul, now: now)
    }

    func testFiveHourTile() {
        let u = ClaudeUsage(fiveHour: ClaudeRateWindow(usedPercent: 42.4, resetsAt: now + 8_400),
                            limitsUpdatedAt: now)
        let s = dashboard(u).state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.title, "Claude 5 saat")
        XCTAssertEqual(s.subtitle, "%42\nSıfırlanma 21:20")
        XCTAssertEqual(s.value ?? -1, 0.424, accuracy: 1e-9)
    }

    func testWeeklyTileShowsWeekdayWhenMoreThanADayAway() {
        // Monday 2026-12-14 06:00 UTC = 09:00 Istanbul.
        let u = ClaudeUsage(sevenDay: ClaudeRateWindow(usedPercent: 61, resetsAt: 1_797_228_000), limitsUpdatedAt: now)
        let s = dashboard(u).state(for: .claudeSevenDay, title: "Haftalık", overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.title, "Haftalık")
        XCTAssertEqual(s.subtitle, "%61\nSıfırlanma Pzt 09:00")
    }

    func testLimitTilesWithoutDataOrAfterReset() {
        let waiting = dashboard(nil).state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 0)
        XCTAssertEqual(waiting.subtitle, "Veri bekleniyor")
        XCTAssertNil(waiting.value)
        let reset = dashboard(ClaudeUsage(limitsUpdatedAt: now))
            .state(for: .claudeFiveHour, title: nil, overVPN: false, pairedDevices: 0)
        XCTAssertEqual(reset.subtitle, "%0 · sıfırlandı")
        XCTAssertEqual(reset.value, 0)
    }

    func testSessionsTile() {
        let u = ClaudeUsage(activeSessions: 2, activeCostUSD: 3.12, model: "Opus 5.5", contextPercent: 38)
        let s = dashboard(u).state(for: .claudeSessions, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(s.subtitle, "2 aktif · Opus 5.5\nBağlam %38 · $3,12")
        XCTAssertEqual(s.value ?? -1, 0.38, accuracy: 1e-9)
        let none = dashboard(ClaudeUsage()).state(for: .claudeSessions, title: nil, overVPN: false, pairedDevices: 1)
        XCTAssertEqual(none.subtitle, "Aktif oturum yok")
    }

    func testConnectionTileFollowsTheConnection() {
        let d = dashboard(nil)
        XCTAssertEqual(d.state(for: .deckosConnection, title: nil, overVPN: false, pairedDevices: 1).subtitle,
                       "Yerel ağ\n1 eşleşmiş cihaz")
        XCTAssertEqual(d.state(for: .deckosConnection, title: nil, overVPN: true, pairedDevices: 2).subtitle,
                       "VPN\n2 eşleşmiş cihaz")
    }

    // MARK: Config and host states

    func config(show: DashboardSource = .claudeFiveHour, kind: ControlKind = .key) -> HostConfig {
        HostConfig(pages: [PageConfig(pageID: "pano", title: "Pano", controls: [
            ControlConfig(controlID: "limit", kind: kind, col: 0, row: 0, colSpan: 2, show: show),
        ])])
    }

    func testConfigDecodesShowAndRejectsItOnFaders() throws {
        let json = """
        {"schemaVersion":1,"pages":[{"pageID":"pano","title":"Pano","controls":[
          {"controlID":"limit","kind":"key","col":0,"row":0,"colSpan":2,"show":"claude.fiveHour"}]}]}
        """
        let decoded = try JSONDecoder().decode(HostConfig.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.pages[0].controls[0].show, .claudeFiveHour)
        XCTAssertNoThrow(try decoded.validate(grid: grid))
        let roundTrip = try JSONDecoder().decode(HostConfig.self, from: decoded.encoded())
        XCTAssertEqual(roundTrip, decoded)
        XCTAssertThrowsError(try config(kind: .fader).validate(grid: grid)) {
            XCTAssertEqual($0 as? ConfigError, .dashboardNeedsKey(controlID: "limit"))
        }
        let unknown = json.replacingOccurrences(of: "claude.fiveHour", with: "shell.run")
        XCTAssertThrowsError(try JSONDecoder().decode(HostConfig.self, from: Data(unknown.utf8)))
    }

    func testHostFillsTileStateAndDisplayOnlyTileIsNotRunnable() {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: config(), grid: grid,
                            app: AppInfo(name: "DeckHost", version: "0", build: "0"))
        XCTAssertEqual(core.controlStates()["limit"]?.subtitle, "Veri bekleniyor")
        core.dashboard = dashboard(ClaudeUsage(fiveHour: ClaudeRateWindow(usedPercent: 50, resetsAt: now + 3600),
                                               limitsUpdatedAt: now))
        let s = core.controlStates()["limit"]
        XCTAssertEqual(s?.title, "Claude 5 saat")
        XCTAssertEqual(s?.value, 0.5)
        XCTAssertEqual(s?.subtitle, "%50\nSıfırlanma 20:00")
        XCTAssertEqual(s?.enabled, false, "a tile without an action has nothing to run")
    }

    func testSubtitlePatchCodingAndDiff() throws {
        let old = ControlState(title: "A", subtitle: "x")
        let new = ControlState(title: "A")
        let patch = ControlStatePatch(diff: old, new)
        XCTAssertEqual(patch.subtitle, .delete)
        let data = try JSONEncoder().encode(patch)
        XCTAssertEqual(String(data: data, encoding: .utf8), #"{"subtitle":null}"#)
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: data)
        XCTAssertEqual(old.applying(back), new)
        let set = ControlStatePatch(diff: new, ControlState(title: "A", subtitle: "y"))
        XCTAssertEqual(set.subtitle, .set("y"))
    }
}
