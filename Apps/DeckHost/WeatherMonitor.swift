import DeckCore
import Foundation
import os

/// Weather for the city set on the Mac (security.md 5.7): the city's coordinates from Open-Meteo's
/// geocoding once per city, then a forecast every 30 minutes (5 after a failure). Only while a
/// `weather` tile exists. Only the city name and rounded coordinates leave the Mac.
final class WeatherMonitor {
    /// A new card, or nil to clear it (city changed, card too old); on the main queue.
    var onChange: ((WeatherCard?) -> Void)?
    /// Why there is no weather (city not found, no network), for the Mac panel; nil when fine.
    private(set) var failure: String?
    var onFailureChange: (() -> Void)?

    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "weather")
    private var timer: Timer?
    private var enabled = false
    private var city = OpenMeteo.defaultCity
    private var place: OpenMeteo.Place?
    private var nextFetch: Double = 0
    private var fetching = false
    /// When the shown card was fetched; nil when none is shown.
    private var cardAt: Double?
    /// A card older than this is cleared (security.md 5.7).
    static let maxCardAge: Double = 3 * 3_600

    /// Wall clock: refreshes are due right after the Mac wakes (security.md 5.7).
    private static var now: Double { Date().timeIntervalSince1970 }

    func start() {
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// From the config: is there a weather tile, and which city (`settings.weatherCity`).
    func configure(enabled: Bool, city setting: String?) {
        let city = OpenMeteo.city(setting)
        if city != self.city {
            self.city = city
            place = nil
            nextFetch = 0
            clearCard()
        }
        let turnedOn = enabled && !self.enabled
        self.enabled = enabled
        if turnedOn || nextFetch == 0 { tick() }
    }

    private func clearCard() {
        guard cardAt != nil else { return }
        cardAt = nil
        onChange?(nil)
    }

    private func tick() {
        // The clock was set back: fetch now rather than wait out the jump.
        if nextFetch - Self.now > OpenMeteo.refreshSeconds { nextFetch = 0 }
        if let cardAt, Self.now - cardAt > Self.maxCardAge || cardAt > Self.now { clearCard() }
        guard enabled, !fetching, Self.now >= nextFetch else { return }
        fetching = true
        let city = self.city
        if let place {
            fetchForecast(place, city: city)
            return
        }
        guard let url = OpenMeteo.geocodeURL(city: city) else { return finish(ok: false, "Invalid city name") }
        BoundedDownloader.weather.get(url) { [weak self] data in
            // The city changed meanwhile: fetch the new one now, not at the next timer.
            guard let self, city == self.city else { self?.fetching = false; self?.tick(); return }
            guard let data else { return self.finish(ok: false, "Could not get the weather (network)") }
            guard let place = OpenMeteo.parsePlace(data) else {
                return self.finish(ok: false, "City not found: \(city)")
            }
            self.place = place
            self.fetchForecast(place, city: city)
        }
    }

    private func fetchForecast(_ place: OpenMeteo.Place, city: String) {
        guard let url = OpenMeteo.forecastURL(latitude: place.latitude, longitude: place.longitude) else {
            return finish(ok: false, "Could not get the weather")
        }
        BoundedDownloader.weather.get(url) { [weak self] data in
            // The city changed meanwhile: fetch the new one now, not at the next timer.
            guard let self, city == self.city else { self?.fetching = false; self?.tick(); return }
            // The city as the user typed it is shown, not the geocoder's spelling.
            guard let card = data.flatMap({ OpenMeteo.parseForecast($0, city: city) }) else {
                return self.finish(ok: false, "Could not get the weather")
            }
            self.finish(ok: true, nil)
            self.cardAt = Self.now
            self.onChange?(card)
        }
    }

    private func finish(ok: Bool, _ problem: String?) {
        fetching = false
        nextFetch = Self.now + (ok ? OpenMeteo.refreshSeconds : OpenMeteo.retrySeconds)
        if let problem { log.notice("\(problem, privacy: .public)") }
        if failure != problem {
            failure = problem
            onFailureChange?()
        }
    }
}
