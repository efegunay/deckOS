import Foundation

// Weather tile (protocol.md 7.6, security.md 5.7): DeckHost asks Open-Meteo for the city set on
// the Mac and sends the iPad a finished card. The remote only draws it (K1).

/// A weather symbol from a fixed table; the remote draws the SF Symbol of the same name and
/// draws an unknown value as `cloud.fill` (protocol.md 7.6).
public enum WeatherSymbol: String, Codable, Sendable, CaseIterable {
    case clearDay = "sun.max.fill"
    case clearNight = "moon.stars.fill"
    case partlyCloudyDay = "cloud.sun.fill"
    case partlyCloudyNight = "cloud.moon.fill"
    case cloudy = "cloud.fill"
    case fog = "cloud.fog.fill"
    case drizzle = "cloud.drizzle.fill"
    case rain = "cloud.rain.fill"
    case heavyRain = "cloud.heavyrain.fill"
    case sleet = "cloud.sleet.fill"
    case snow = "cloud.snow.fill"
    case thunder = "cloud.bolt.rain.fill"

    /// An unknown name decodes as `cloudy`, so a newer host never breaks a snapshot; only names
    /// from this table can be drawn.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = WeatherSymbol(rawValue: raw) ?? .cloudy
    }

    /// WMO weather code (Open-Meteo `weather_code`) to symbol and English text.
    public static func from(code: Int, isDay: Bool) -> (symbol: WeatherSymbol, text: String) {
        switch code {
        case 0: return (isDay ? .clearDay : .clearNight, isDay ? "Sunny" : "Clear")
        case 1: return (isDay ? .clearDay : .clearNight, "Mostly clear")
        case 2: return (isDay ? .partlyCloudyDay : .partlyCloudyNight, "Partly cloudy")
        case 3: return (.cloudy, "Cloudy")
        case 45, 48: return (.fog, "Foggy")
        case 51, 53, 55: return (.drizzle, "Drizzle")
        case 56, 57, 66, 67: return (.sleet, "Freezing rain")
        case 61, 63, 80, 81: return (.rain, "Rain")
        case 65, 82: return (.heavyRain, "Heavy rain")
        case 71, 73, 75, 77, 85, 86: return (.snow, "Snow")
        case 95, 96, 99: return (.thunder, "Thunderstorm")
        default: return (.cloudy, "Cloudy")
        }
    }
}

/// One hour of the hourly strip.
public struct WeatherHour: Codable, Equatable, Sendable {
    /// "Now" or the hour, "23".
    public var label: String
    public var symbol: WeatherSymbol
    /// Whole degrees Celsius.
    public var temperature: Int

    public init(label: String, symbol: WeatherSymbol, temperature: Int) {
        self.label = label
        self.symbol = symbol
        self.temperature = temperature
    }
}

/// One day of the daily list.
public struct WeatherDay: Codable, Equatable, Sendable {
    /// "Today" or a short weekday, "Fri".
    public var label: String
    public var symbol: WeatherSymbol
    public var low: Int
    public var high: Int

    public init(label: String, symbol: WeatherSymbol, low: Int, high: Int) {
        self.label = label
        self.symbol = symbol
        self.low = low
        self.high = high
    }
}

/// The weather card (`ControlState.weather`, protocol.md 7.6).
public struct WeatherCard: Codable, Equatable, Sendable {
    public var city: String
    public var temperature: Int
    public var symbol: WeatherSymbol
    public var condition: String
    public var high: Int
    public var low: Int
    /// "Now" and the next hours, at most `maxHours`.
    public var hours: [WeatherHour]
    /// Today and the next days, at most `maxDays`.
    public var days: [WeatherDay]

    public static let maxHours = 6
    public static let maxDays = 7

    public init(city: String, temperature: Int, symbol: WeatherSymbol, condition: String, high: Int, low: Int,
                hours: [WeatherHour] = [], days: [WeatherDay] = []) {
        self.city = city
        self.temperature = temperature
        self.symbol = symbol
        self.condition = condition
        self.high = high
        self.low = low
        self.hours = hours
        self.days = days
    }

    /// Tile text for an older remote and the compact line: "9° · Partly cloudy" /
    /// "Istanbul · H:12° L:6°".
    public var subtitle: String {
        "\(temperature)° · \(condition)\n\(city) · H:\(high)° L:\(low)°"
    }
}

// MARK: - Open-Meteo (security.md 5.7)

public enum OpenMeteo {
    /// Answers larger than this are ignored.
    public static let maxBytes = 256 * 1024
    public static let defaultCity = "İstanbul"  // tr-ok: place name, kept as the default
    public static let maxCityLength = 64
    /// Forecast refresh, and the retry after a failure.
    public static let refreshSeconds: Double = 30 * 60
    public static let retrySeconds: Double = 5 * 60

    /// The city from `settings.weatherCity`: printable, trimmed, at most 64 characters; the
    /// default when unset or empty.
    public static func city(_ setting: String?) -> String {
        guard let setting else { return defaultCity }
        let printable = String(String.UnicodeScalarView(setting.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        }))
        let cut = String(printable.trimmingCharacters(in: .whitespaces).prefix(maxCityLength))
            .trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? defaultCity : cut
    }

    /// Geocoding request for the city: only its name leaves the Mac.
    public static func geocodeURL(city: String) -> URL? {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        c?.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1"),
                         URLQueryItem(name: "language", value: "en"), URLQueryItem(name: "format", value: "json")]
        return c?.url
    }

    /// Forecast request; coordinates rounded to 2 decimals (about 1 km).
    public static func forecastURL(latitude: Double, longitude: Double) -> URL? {
        func two(_ v: Double) -> String { String(format: "%.2f", v) }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        c?.queryItems = [
            URLQueryItem(name: "latitude", value: two(latitude)),
            URLQueryItem(name: "longitude", value: two(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "forecast_hours", value: String(WeatherCard.maxHours + 1)),
        ]
        return c?.url
    }

    /// Only these hosts are asked, over https (security.md 5.7).
    public static func isAllowed(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil && url.port == nil
            && ["api.open-meteo.com", "geocoding-api.open-meteo.com"].contains(url.host ?? "")
    }

    /// Place from a geocoding answer: the first result's coordinates and name.
    public struct Place: Equatable, Sendable {
        public var name: String
        public var latitude: Double
        public var longitude: Double

        public init(name: String, latitude: Double, longitude: Double) {
            self.name = name
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    public static func parsePlace(_ data: Data) -> Place? {
        guard data.count <= maxBytes, let raw = try? JSONDecoder().decode(RawGeocode.self, from: data),
              let first = raw.results?.value?.first,
              let lat = first.latitude?.value, let lon = first.longitude?.value,
              lat.isFinite, lon.isFinite, (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        let name = first.name?.value.map { city($0) } ?? defaultCity
        return Place(name: name, latitude: lat, longitude: lon)
    }

    /// Builds the card from a forecast answer. Untrusted: wrong types, short arrays or values
    /// outside -100...100 °C give nil; extra entries are ignored.
    public static func parseForecast(_ data: Data, city: String) -> WeatherCard? {
        guard data.count <= maxBytes, let raw = try? JSONDecoder().decode(RawForecast.self, from: data),
              let current = raw.current?.value, let temp = degrees(current.temperature_2m?.value),
              let code = current.weather_code?.value else { return nil }
        let offset = raw.utc_offset_seconds?.value ?? 0
        guard abs(offset) <= 18 * 3_600 else { return nil }
        let now = WeatherSymbol.from(code: code, isDay: (current.is_day?.value ?? 1) != 0)

        var hours = [WeatherHour(label: "Now", symbol: now.symbol, temperature: temp)]
        if let h = raw.hourly?.value, let times = h.time?.value, let temps = h.temperature_2m?.value,
           let codes = h.weather_code?.value {
            let days = h.is_day?.value ?? []
            let n = min(times.count, temps.count, codes.count, WeatherCard.maxHours + 1)
            for i in stride(from: 1, to: n, by: 1) {
                guard let t = degrees(temps[i]), let c = codes[i],
                      let label = hourLabel(times[i], offset: offset) else { continue }
                let isDay = i < days.count ? (days[i] ?? 1) != 0 : true
                hours.append(WeatherHour(label: label,
                                         symbol: WeatherSymbol.from(code: c, isDay: isDay).symbol, temperature: t))
            }
        }

        var days: [WeatherDay] = []
        var today: WeatherDay?
        if let d = raw.daily?.value, let times = d.time?.value, let highs = d.temperature_2m_max?.value,
           let lows = d.temperature_2m_min?.value, let codes = d.weather_code?.value {
            for i in 0..<max(0, min(times.count, highs.count, lows.count, codes.count, WeatherCard.maxDays)) {
                guard let hi = degrees(highs[i]), let lo = degrees(lows[i]), let c = codes[i],
                      let label = i == 0 ? "Today" : weekday(times[i], offset: offset) else { continue }
                let day = WeatherDay(label: label, symbol: WeatherSymbol.from(code: c, isDay: true).symbol,
                                     low: lo, high: hi)
                if i == 0 { today = day }
                days.append(day)
            }
        }
        // High and low are today's only; without today, the current temperature.
        return WeatherCard(city: city, temperature: temp, symbol: now.symbol, condition: now.text,
                           high: today?.high ?? temp, low: today?.low ?? temp, hours: hours, days: days)
    }

    static func degrees(_ v: Double?) -> Int? {
        guard let v, v.isFinite, (-100...100).contains(v) else { return nil }
        return Int(v.rounded())
    }

    private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// Times outside 2000...2100 are garbage (and could not be turned into an `Int`).
    static let timeRange = 946_684_800.0...4_102_444_800.0

    static func hourLabel(_ unix: Double, offset: Double) -> String? {
        guard timeRange.contains(unix) else { return nil }
        let local = Int((unix + offset).rounded(.down))
        let hour = ((local % 86_400) + 86_400) % 86_400 / 3_600
        return String(format: "%02d", hour)
    }

    static func weekday(_ unix: Double, offset: Double) -> String? {
        guard timeRange.contains(unix) else { return nil }
        // 1970-01-01 was a Thursday (index 4).
        let day = Int(((unix + offset) / 86_400).rounded(.down))
        return weekdays[((day + 4) % 7 + 7) % 7]
    }
}

// Only the fields used; everything else is never decoded.
private struct RawGeocode: Decodable { var results: Lossy<[RawPlace]>? }
private struct RawPlace: Decodable {
    var name: Lossy<String>?
    var latitude: Lossy<Double>?
    var longitude: Lossy<Double>?
}
private struct RawForecast: Decodable {
    var utc_offset_seconds: Lossy<Double>?
    var current: Lossy<RawCurrent>?
    var hourly: Lossy<RawHourly>?
    var daily: Lossy<RawDaily>?
}
private struct RawCurrent: Decodable {
    var temperature_2m: Lossy<Double>?
    var weather_code: Lossy<Int>?
    var is_day: Lossy<Int>?
}
private struct RawHourly: Decodable {
    var time: Lossy<[Double]>?
    var temperature_2m: Lossy<[Double?]>?
    var weather_code: Lossy<[Int?]>?
    var is_day: Lossy<[Int?]>?
}
private struct RawDaily: Decodable {
    var time: Lossy<[Double]>?
    var temperature_2m_max: Lossy<[Double?]>?
    var temperature_2m_min: Lossy<[Double?]>?
    var weather_code: Lossy<[Int?]>?
}
