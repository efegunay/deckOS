import XCTest
@testable import DeckCore

/// Calendar tile (protocol.md 7.6 `calendar.next`, security.md 5.9).
final class CalendarTileTests: XCTestCase {
    let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    // 2026-12-10 19:00 UTC = Thursday 22:00 in Istanbul.
    let now = 1_796_929_200.0

    func event(_ title: String, in minutes: Double, length: Double = 30, allDay: Bool = false,
               rgb: (Double, Double, Double) = (0.6, 0.3, 0.9)) -> CalendarEventInfo {
        CalendarEventInfo(title: title, start: now + minutes * 60, end: now + (minutes + length) * 60,
                          allDay: allDay, red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    func testCardOrdersAndLabels() {
        let card = CalendarTile.card(events: [
            event("Sprint", in: 11 * 60 + 30),           // Fri 09:30
            event("Call", in: 25, rgb: (0.2, 0.8, 0.3)), // Thu 22:25
            event("Festival", in: 120, length: 24 * 60, allDay: true),
            event("Past", in: -60),
            event("Far away", in: 72 * 60),
        ], now: now, timeZone: istanbul, hideTitles: false)
        XCTAssertEqual(card.weekday, "THURSDAY")
        XCTAssertEqual(card.day, 10)
        XCTAssertEqual(card.items.map(\.title), ["Call", "Sprint", "Festival"], "timed first, all-day last")
        XCTAssertEqual(card.items[0].day, "Today")
        XCTAssertEqual(card.items[0].time, "22:25 – 22:55")
        XCTAssertEqual(card.items[0].tint, .green)
        XCTAssertEqual(card.items[1].day, "Tomorrow")
        XCTAssertEqual(card.items[1].time, "09:30 – 10:00")
        XCTAssertEqual(card.items[1].tint, .purple)
        XCTAssertEqual(card.items[2].time, "All day")
        XCTAssertEqual(card.countdown, "in 25 min")
    }

    func testRunningEventAndNothing() {
        let card = CalendarTile.card(events: [event("Meeting", in: -10)], now: now, timeZone: istanbul,
                                     hideTitles: false)
        XCTAssertEqual(card.countdown, "Now")
        let empty = CalendarTile.card(events: [], now: now, timeZone: istanbul, hideTitles: false)
        XCTAssertEqual(empty.items, [])
        XCTAssertNil(empty.countdown)
    }

    func testTitlesHiddenOverVPNAndCleaned() {
        let hidden = CalendarTile.card(events: [event("Doctor appointment", in: 30)], now: now, timeZone: istanbul,
                                       hideTitles: true)
        XCTAssertEqual(hidden.items.map(\.title), ["Event"])
        let long = String(repeating: "x", count: 100)
        let card = CalendarTile.card(events: [event(" \u{7}\(long)", in: 30), event("  ", in: 40)], now: now,
                                     timeZone: istanbul, hideTitles: false)
        XCTAssertEqual(card.items[0].title.count, CalendarTile.maxTitleLength)
        XCTAssertEqual(card.items[1].title, "Untitled event")
    }

    func testAtMostThreeAndAllDayHasNoCountdown() {
        let many = CalendarTile.card(events: (1...6).map { event("E\($0)", in: Double($0) * 30) }, now: now,
                                     timeZone: istanbul, hideTitles: false)
        XCTAssertEqual(many.items.map(\.title), ["E1", "E2", "E3"])
        let allDay = CalendarTile.card(events: [event("Vacation", in: 60, length: 24 * 60, allDay: true)], now: now,
                                       timeZone: istanbul, hideTitles: false)
        XCTAssertEqual(allDay.items.count, 1)
        XCTAssertNil(allDay.countdown)
    }

    func testTitleLosesLineSeparatorsAndStackedMarks() {
        let stacked = "a" + String(repeating: "\u{301}", count: 5_000)
        let card = CalendarTile.card(events: [event("Bir\u{2028}iki\nüç", in: 30), event(stacked, in: 40)],
                                     now: now, timeZone: istanbul, hideTitles: false)
        XCTAssertEqual(card.items[0].title, "Birikiüç")
        XCTAssertLessThanOrEqual(card.items[1].title.unicodeScalars.count, CalendarTile.maxTitleLength * 4)
    }

    func testDayLabelsAcrossDaylightSaving() {
        // 2026-03-28 22:00 UTC = Saturday 23:00 in Berlin; clocks go forward that night.
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let t = 1_774_735_200.0
        let card = CalendarTile.card(events: [CalendarEventInfo(title: "Breakfast", start: t + 10 * 3_600,
                                                                end: t + 11 * 3_600)],
                                     now: t, timeZone: berlin, hideTitles: false)
        XCTAssertEqual(card.weekday, "SATURDAY")
        XCTAssertEqual(card.items[0].day, "Tomorrow")
        XCTAssertEqual(card.items[0].time, "10:00 – 11:00", "09:00 UTC is 10:00 CEST after the change")
    }

    func testTints() {
        XCTAssertEqual(CalendarTile.tint(red: 1, green: 0.2, blue: 0.2), .pink)
        XCTAssertEqual(CalendarTile.tint(red: 1, green: 0.6, blue: 0), .orange)
        XCTAssertEqual(CalendarTile.tint(red: 0.1, green: 0.5, blue: 1), .blue)
        XCTAssertEqual(CalendarTile.tint(red: 0.5, green: 0.5, blue: 0.5), .blue, "grey")
    }

    func core() -> HostCore {
        HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: HostConfig(pages: [
            PageConfig(pageID: "pano", title: "Dashboard", controls: [
                ControlConfig(controlID: "cal", kind: .key, col: 0, row: 0, colSpan: 2, show: .calendarNext),
            ]),
        ]), grid: Grid(columns: 5, rows: 3), app: AppInfo(name: "DeckHost", version: "0", build: "0"))
    }

    func testHostTileOverLANAndVPN() throws {
        let core = core()
        XCTAssertEqual(core.controlStates()["cal"]?.subtitle, "Waiting for data")
        core.dashboard.calendarAllowed = false
        XCTAssertEqual(core.controlStates()["cal"]?.subtitle, "Calendar permission needed\nMac: Settings → Privacy → Calendars")
        core.dashboard.calendarAllowed = true
        core.dashboard.timeZone = istanbul
        core.dashboard.now = now
        core.dashboard.calendarEvents = [event("Sprint", in: 30)]
        let lan = try XCTUnwrap(core.controlStates()["cal"])
        XCTAssertEqual(lan.title, "Calendar")
        XCTAssertEqual(lan.subtitle, "Sprint\nToday 22:30 – 23:00")
        XCTAssertEqual(lan.calendar?.items.first?.title, "Sprint")
        let vpn = try XCTUnwrap(core.controlStates(overVPN: true)["cal"])
        XCTAssertEqual(vpn.subtitle, "Event\nToday 22:30 – 23:00")
        XCTAssertEqual(vpn.calendar?.items.first?.title, "Event")
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(vpn), as: UTF8.self).contains("Sprint"))
        let patch = ControlStatePatch(diff: ControlState(title: "Calendar"), lan)
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(ControlState(title: "Calendar").applying(back), lan)
    }
}
