import XCTest
@testable import DeckCore

/// Weather tile (protocol.md 7.6 `weather`, security.md 5.7).
final class WeatherTests: XCTestCase {
    let grid = Grid(columns: 5, rows: 3)

    // 2026-12-10 19:00 UTC = 22:00 in Istanbul (UTC+3), a Thursday.
    let t0 = 1_796_929_200.0

    func forecastJSON(currentTemp: String = "9.4", code: Int = 2, isDay: Int = 0) -> Data {
        let hours = (0...6).map { String(t0 + Double($0) * 3_600) }.joined(separator: ",")
        let days = (0...6).map { String(1_796_850_000 + Double($0) * 86_400) }.joined(separator: ",")
        return Data("""
        {"latitude":41.0,"longitude":29.0,"utc_offset_seconds":10800,"timezone":"Europe/Istanbul",
         "current":{"time":\(t0),"temperature_2m":\(currentTemp),"weather_code":\(code),"is_day":\(isDay)},
         "hourly":{"time":[\(hours)],"temperature_2m":[9.4,8.6,8.1,null,7.2,6.9,6.4],
                   "weather_code":[2,2,3,61,61,3,3],"is_day":[0,0,0,0,0,0,0]},
         "daily":{"time":[\(days)],"temperature_2m_max":[12.3,9,7,8,11,13,10],
                  "temperature_2m_min":[5.6,5,5,3,4,6,7],"weather_code":[2,3,61,2,0,0,61]}}
        """.utf8)
    }

    func testParseForecast() throws {
        let card = try XCTUnwrap(OpenMeteo.parseForecast(forecastJSON(), city: "İstanbul"))
        XCTAssertEqual(card.city, "İstanbul")
        XCTAssertEqual(card.temperature, 9)
        XCTAssertEqual(card.symbol, .partlyCloudyNight)
        XCTAssertEqual(card.condition, "Partly cloudy")
        XCTAssertEqual(card.high, 12)
        XCTAssertEqual(card.low, 6)
        XCTAssertEqual(card.hours.map(\.label), ["Now", "23", "00", "02", "03", "04"], "null hour skipped")
        XCTAssertEqual(card.hours[1].temperature, 9)
        XCTAssertEqual(card.hours.count, WeatherCard.maxHours)
        XCTAssertEqual(card.days.count, 7)
        XCTAssertEqual(card.days.map(\.label), ["Today", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"])
        XCTAssertEqual(card.days[2].symbol, .rain)
        XCTAssertEqual(card.subtitle, "9° · Partly cloudy\nİstanbul · H:12° L:6°")
    }

    func testParseRejectsGarbage() {
        XCTAssertNil(OpenMeteo.parseForecast(Data("nope".utf8), city: "X"))
        XCTAssertNil(OpenMeteo.parseForecast(forecastJSON(currentTemp: "\"warm\""), city: "X"))
        XCTAssertNil(OpenMeteo.parseForecast(forecastJSON(currentTemp: "999"), city: "X"), "out of range")
        XCTAssertNil(OpenMeteo.parseForecast(Data(count: OpenMeteo.maxBytes + 1), city: "X"))
        // Only `current`: still a card, without strip or days.
        let minimal = #"{"current":{"temperature_2m":-3.5,"weather_code":71,"is_day":1},"hourly":"x","daily":[]}"#
        let card = OpenMeteo.parseForecast(Data(minimal.utf8), city: "Kars")
        XCTAssertEqual(card?.temperature, -4, "rounded half away from zero")
        XCTAssertEqual(card?.symbol, .snow)
        XCTAssertEqual(card?.hours.count, 1)
        XCTAssertEqual(card?.days, [])
        let shortArrays = #"{"current":{"temperature_2m":1,"weather_code":0},"hourly":{"time":[],"temperature_2m":[],"weather_code":[]}}"#
        XCTAssertEqual(OpenMeteo.parseForecast(Data(shortArrays.utf8), city: "X")?.hours.count, 1, "no crash")
    }

    func testHugeOrNegativeTimesAreSkippedNotFatal() {
        let json = """
        {"current":{"temperature_2m":1,"weather_code":0},
         "hourly":{"time":[0,1e300,-1e300,-5,\(t0)],"temperature_2m":[1,1,1,1,1],"weather_code":[0,0,0,0,0]},
         "daily":{"time":[1e300,-1e300,\(t0)],"temperature_2m_max":[1,2,3],"temperature_2m_min":[0,0,0],
                  "weather_code":[0,0,0]}}
        """
        let card = OpenMeteo.parseForecast(Data(json.utf8), city: "X")
        XCTAssertEqual(card?.hours.map(\.label), ["Now", "19"], "no offset given: UTC")
        XCTAssertEqual(card?.days.map(\.label), ["Today", "Thu"], "day 0 is Today whatever its time")
    }

    func testHighAndLowAreTodaysOnly() {
        let json = """
        {"current":{"temperature_2m":4,"weather_code":0},
         "daily":{"time":[\(t0),\(t0 + 86_400)],"temperature_2m_max":[null,20],"temperature_2m_min":[null,10],
                  "weather_code":[0,0]}}
        """
        let card = OpenMeteo.parseForecast(Data(json.utf8), city: "X")
        XCTAssertEqual(card?.high, 4, "tomorrow's high is not shown as today's")
        XCTAssertEqual(card?.low, 4)
        XCTAssertEqual(card?.days.map(\.label), ["Fri"])
    }

    func testSymbolsAreAFixedTable() {
        XCTAssertEqual(WeatherSymbol.from(code: 0, isDay: true).symbol, .clearDay)
        XCTAssertEqual(WeatherSymbol.from(code: 0, isDay: false).symbol, .clearNight)
        XCTAssertEqual(WeatherSymbol.from(code: 95, isDay: true).symbol, .thunder)
        XCTAssertEqual(WeatherSymbol.from(code: 12345, isDay: true).symbol, .cloudy)
        let unknown = #"{"label":"x","symbol":"trash.fill","temperature":1}"#
        XCTAssertEqual(try JSONDecoder().decode(WeatherHour.self, from: Data(unknown.utf8)).symbol, .cloudy,
                       "an unknown name is drawn as a cloud, never as the given name")
    }

    func testParsePlace() {
        let json = #"{"results":[{"name":"İstanbul","latitude":41.01384,"longitude":28.94966,"country":"Turkey"}]}"#
        XCTAssertEqual(OpenMeteo.parsePlace(Data(json.utf8)),
                       OpenMeteo.Place(name: "İstanbul", latitude: 41.01384, longitude: 28.94966))
        XCTAssertNil(OpenMeteo.parsePlace(Data(#"{"generationtime_ms":0.5}"#.utf8)), "city not found")
        XCTAssertNil(OpenMeteo.parsePlace(Data(#"{"results":[{"name":"X","latitude":91,"longitude":0}]}"#.utf8)))
        XCTAssertNil(OpenMeteo.parsePlace(Data(#"{"results":[{"name":"X","latitude":0,"longitude":181}]}"#.utf8)))
    }

    func testURLsAndAllowList() throws {
        let geo = try XCTUnwrap(OpenMeteo.geocodeURL(city: "Bad&city=x#"))
        XCTAssertTrue(OpenMeteo.isAllowed(geo))
        XCTAssertEqual(URLComponents(url: geo, resolvingAgainstBaseURL: false)?
                        .queryItems?.first { $0.name == "name" }?.value, "Bad&city=x#", "city is one encoded value")
        let forecast = try XCTUnwrap(OpenMeteo.forecastURL(latitude: 41.01384, longitude: 28.94966))
        XCTAssertTrue(OpenMeteo.isAllowed(forecast))
        XCTAssertTrue(forecast.absoluteString.contains("latitude=41.01&longitude=28.95"), "rounded")
        for bad in ["http://api.open-meteo.com/v1/forecast", "https://api.open-meteo.com.evil.io/",
                    "https://evil.io/api.open-meteo.com", "https://a@api.open-meteo.com/", "https://api.open-meteo.com:444/"] {
            XCTAssertFalse(OpenMeteo.isAllowed(URL(string: bad)!), bad)
        }
    }

    func testCitySetting() throws {
        XCTAssertEqual(OpenMeteo.city(nil), "İstanbul")
        XCTAssertEqual(OpenMeteo.city("  \n "), "İstanbul")
        XCTAssertEqual(OpenMeteo.city(" Ankara\u{7} "), "Ankara")
        XCTAssertEqual(OpenMeteo.city(String(repeating: "a", count: 100)).count, OpenMeteo.maxCityLength)
        XCTAssertEqual(OpenMeteo.city(String(repeating: "a", count: 63) + "  b"), String(repeating: "a", count: 63),
                       "no trailing space after cutting")
        let json = #"{"allowScripts":false,"weatherCity":"İzmir"}"#
        XCTAssertEqual(try JSONDecoder().decode(HostSettings.self, from: Data(json.utf8)).weatherCity, "İzmir")
        let wrong = #"{"weatherCity":5}"#
        XCTAssertNil(try JSONDecoder().decode(HostSettings.self, from: Data(wrong.utf8)).weatherCity)
        let round = try JSONDecoder().decode(HostSettings.self,
                                             from: JSONEncoder().encode(HostSettings(weatherCity: "Bursa")))
        XCTAssertEqual(round.weatherCity, "Bursa")
    }

    func testTileStateAndPatch() throws {
        let core = HostCore(hostID: DeckCrypto.newHostID(), registry: DeviceRegistry(), config: HostConfig(pages: [
            PageConfig(pageID: "pano", title: "Dashboard", controls: [
                ControlConfig(controlID: "hava", kind: .key, col: 0, row: 0, colSpan: 2, rowSpan: 2, show: .weather),
            ]),
        ]), grid: grid, app: AppInfo(name: "DeckHost", version: "0", build: "0"))
        XCTAssertEqual(core.controlStates()["hava"]?.subtitle, "Waiting for data")
        XCTAssertNil(core.controlStates()["hava"]?.weather)
        let card = try XCTUnwrap(OpenMeteo.parseForecast(forecastJSON(), city: "İstanbul"))
        core.dashboard.weather = card
        let s = core.controlStates()["hava"]
        XCTAssertEqual(s?.title, "Weather")
        XCTAssertEqual(s?.weather, card)
        XCTAssertEqual(s?.subtitle, card.subtitle)
        XCTAssertEqual(s?.enabled, false)
        let patch = ControlStatePatch(diff: ControlState(title: "Weather"), s!)
        let back = try JSONDecoder().decode(ControlStatePatch.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(ControlState(title: "Weather").applying(back).weather, card)
    }
}
