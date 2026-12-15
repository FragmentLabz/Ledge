import Foundation
import Observation

/// Current weather for the city you set in Settings, from Open-Meteo (open-meteo.com):
/// a free weather service that needs no account and no API key.
///
/// We look the city up by name instead of asking for your location, so Ledge
/// never needs Location permission.
@Observable
final class WeatherMonitor {
    private(set) var temperature: Int?
    private(set) var symbol = "cloud"
    private(set) var place: String?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pending: DispatchWorkItem?
    @ObservationIgnored private var city = ""
    @ObservationIgnored private var coordinates: (lat: Double, lon: Double)?

    init() {
        cityChanged(AppSettings.shared.weatherCity, delay: 0)
        // Weather doesn't change fast: every 15 minutes, with slack so macOS can bundle it.
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            self?.fetchWeather()
        }
        timer?.tolerance = 60
    }

    /// Called whenever the city in Settings changes. Waits until you stop typing.
    func cityChanged(_ newCity: String, delay: Double = 1.0) {
        let trimmed = newCity.trimmingCharacters(in: .whitespaces)
        guard trimmed != city else { return }
        city = trimmed
        coordinates = nil
        pending?.cancel()
        guard !trimmed.isEmpty else {
            temperature = nil
            place = nil
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.lookUpCity() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Open-Meteo

    private struct GeoResponse: Decodable {
        struct Place: Decodable {
            let name: String
            let latitude: Double
            let longitude: Double
        }
        let results: [Place]?
    }

    private struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int
        }
        let current: Current
    }

    /// City name -> coordinates.
    private func lookUpCity() {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [
            URLQueryItem(name: "name", value: city),
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "language", value: "en"),
        ]
        guard let url = parts?.url else { return }
        let asked = city
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let found = data.flatMap { try? JSONDecoder().decode(GeoResponse.self, from: $0) }?.results?.first
            DispatchQueue.main.async {
                guard let self, self.city == asked else { return }
                guard let found else {
                    self.temperature = nil
                    self.place = nil
                    return
                }
                self.coordinates = (found.latitude, found.longitude)
                self.place = found.name
                self.fetchWeather()
            }
        }.resume()
    }

    private func fetchWeather() {
        guard let coordinates else { return }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [
            URLQueryItem(name: "latitude", value: String(coordinates.lat)),
            URLQueryItem(name: "longitude", value: String(coordinates.lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
        ]
        guard let url = parts?.url else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let current = data.flatMap({ try? JSONDecoder().decode(ForecastResponse.self, from: $0) })?.current else { return }
            DispatchQueue.main.async {
                self?.temperature = Int(current.temperature_2m.rounded())
                self?.symbol = Self.symbol(code: current.weather_code, isDay: current.is_day == 1)
            }
        }.resume()
    }

    /// Open-Meteo uses the international "WMO" weather codes; turn them into SF Symbols.
    static func symbol(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 80...82: return "cloud.heavyrain.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}
