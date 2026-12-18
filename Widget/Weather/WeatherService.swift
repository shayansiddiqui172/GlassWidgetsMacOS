import CoreLocation
import Foundation

/// A compact, codable weather snapshot (also cached in the App Group for offline fallback).
struct WeatherSnapshot: Codable, Sendable {
    struct Hour: Codable, Sendable, Hashable { let time: Date; let temperature: Double; let code: Int; let isDay: Bool }
    struct Day: Codable, Sendable, Hashable { let date: Date; let high: Double; let low: Double; let code: Int }

    let place: String
    let temperature: Double
    let code: Int
    let isDay: Bool
    let high: Double
    let low: Double
    let hours: [Hour]
    let days: [Day]
    let timeZone: TimeZone
    let fetched: Date

    static let sample = WeatherSnapshot(
        place: "Cupertino", temperature: 14, code: 2, isDay: true, high: 17, low: 8,
        hours: (1...5).map { Hour(time: Date().addingTimeInterval(Double($0) * 3600), temperature: 14 - Double($0) * 0.6,
                                  code: [2, 3, 3, 61, 3][$0 - 1], isDay: true) },
        days: (0..<3).map { Day(date: Date().addingTimeInterval(Double($0) * 86_400), high: [17, 15, 12][$0],
                                low: [8, 7, 5][$0], code: [2, 61, 3][$0]) },
        timeZone: .current, fetched: .now)
}

enum WeatherError: Error { case noLocation, badResponse }

/// Open-Meteo (free, no API key). WeatherKit is not used: it needs a paid Apple Developer
/// Program membership and the WeatherKit capability on the App ID.
enum WeatherService {
    private static var cacheURL: URL { AppGroup.fileURL("weather-cache.json") }

    struct Place: Sendable { let latitude: Double; let longitude: Double; let name: String }

    static func resolvePlace(city: String?) async throws -> Place {
        if let city = city?.trimmingCharacters(in: .whitespacesAndNewlines), !city.isEmpty {
            return try await geocode(city)
        }
        if let shared = SharedLocation.load() {
            return Place(latitude: shared.latitude, longitude: shared.longitude, name: shared.name)
        }
        // Last resort: whatever the extension itself is allowed to see.
        if let loc = CLLocationManager().location {
            return Place(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude, name: "Current Location")
        }
        throw WeatherError.noLocation
    }

    static func fetch(city: String?, fahrenheit: Bool) async throws -> WeatherSnapshot {
        let place = try await resolvePlace(city: city)
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", place.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", place.longitude)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "4"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        let (data, response) = try await URLSession.shared.data(from: c.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw WeatherError.badResponse }
        let raw = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
        let snapshot = raw.snapshot(place: place.name)
        if let encoded = try? JSONEncoder.shared.encode(snapshot) { try? encoded.write(to: cacheURL, options: .atomic) }
        return snapshot
    }

    static func cached() -> WeatherSnapshot? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder.shared.decode(WeatherSnapshot.self, from: data)
    }

    private static func geocode(_ city: String) async throws -> Place {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"),
                        .init(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en")]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        struct Result: Decodable { let name: String; let latitude: Double; let longitude: Double }
        struct Response: Decodable { let results: [Result]? }
        guard let r = try JSONDecoder().decode(Response.self, from: data).results?.first else { throw WeatherError.noLocation }
        return Place(latitude: r.latitude, longitude: r.longitude, name: r.name)
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double; let weather_code: Int; let is_day: Int
    }
    struct Hourly: Decodable {
        let time: [String]; let temperature_2m: [Double?]; let weather_code: [Int?]; let is_day: [Int?]
    }
    struct Daily: Decodable {
        let time: [String]; let weather_code: [Int?]; let temperature_2m_max: [Double?]; let temperature_2m_min: [Double?]
    }
    let utc_offset_seconds: Int
    let current: Current
    let hourly: Hourly
    let daily: Daily

    func snapshot(place: String) -> WeatherSnapshot {
        let tz = TimeZone(secondsFromGMT: utc_offset_seconds) ?? .current
        let hourFmt = DateFormatter(); hourFmt.locale = Locale(identifier: "en_US_POSIX")
        hourFmt.timeZone = tz; hourFmt.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let dayFmt = DateFormatter(); dayFmt.locale = Locale(identifier: "en_US_POSIX")
        dayFmt.timeZone = tz; dayFmt.dateFormat = "yyyy-MM-dd"

        let now = Date()
        var hours: [WeatherSnapshot.Hour] = []
        for (i, t) in hourly.time.enumerated() {
            guard let date = hourFmt.date(from: t), date > now,
                  let temp = hourly.temperature_2m[i], let code = hourly.weather_code[i] else { continue }
            hours.append(.init(time: date, temperature: temp, code: code, isDay: (hourly.is_day[i] ?? 1) == 1))
            if hours.count == 5 { break }
        }
        var days: [WeatherSnapshot.Day] = []
        for (i, t) in daily.time.enumerated() {
            guard let date = dayFmt.date(from: t), let hi = daily.temperature_2m_max[i],
                  let lo = daily.temperature_2m_min[i], let code = daily.weather_code[i] else { continue }
            days.append(.init(date: date, high: hi, low: lo, code: code))
        }
        return WeatherSnapshot(place: place, temperature: current.temperature_2m, code: current.weather_code,
                               isDay: current.is_day == 1, high: days.first?.high ?? current.temperature_2m,
                               low: days.first?.low ?? current.temperature_2m, hours: hours,
                               days: Array(days.prefix(3)), timeZone: tz, fetched: now)
    }
}

/// WMO weather interpretation codes → words and SF Symbols.
enum WeatherCondition {
    static func text(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly Clear"
        case 2: return "Partly Cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing Drizzle"
        case 61, 63: return "Rain"
        case 65: return "Heavy Rain"
        case 66, 67: return "Freezing Rain"
        case 71, 73: return "Snow"
        case 75: return "Heavy Snow"
        case 77: return "Snow Grains"
        case 80, 81, 82: return "Showers"
        case 85, 86: return "Snow Showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Storm with Hail"
        default: return "—"
        }
    }

    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: return isDay ? "sun.max" : "moon.stars"
        case 1, 2: return isDay ? "cloud.sun" : "cloud.moon"
        case 3: return "cloud"
        case 45, 48: return "cloud.fog"
        case 51...57: return "cloud.drizzle"
        case 61, 63, 66, 67, 80, 81: return "cloud.rain"
        case 65, 82: return "cloud.heavyrain"
        case 71...77, 85, 86: return "cloud.snow"
        case 95...99: return "cloud.bolt.rain"
        default: return "cloud"
        }
    }
}
