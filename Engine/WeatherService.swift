import Foundation

/// Hourly time series for one point, with interpolation at any moment.
struct HourlySeries {
    let times: [TimeInterval]            // unix seconds
    let values: [String: [Double?]]

    func value(_ key: String, at date: Date) -> Double? {
        guard let series = values[key], series.count == times.count,
              let first = times.first, let last = times.last else { return nil }
        let t = date.timeIntervalSince1970
        guard t >= first, t <= last else { return nil }

        var lo = 0
        var hi = times.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if times[mid] <= t { lo = mid } else { hi = mid }
        }
        switch (series[lo], series[hi]) {
        case let (a?, b?):
            let span = times[hi] - times[lo]
            let f = span > 0 ? (t - times[lo]) / span : 0
            return a + (b - a) * f
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }

    /// Sum of an hourly accumulated value (e.g. precipitation) over the hours ending in (from, to].
    func sum(_ key: String, from start: Date, to end: Date) -> Double? {
        guard let series = values[key], series.count == times.count else { return nil }
        let a = start.timeIntervalSince1970
        let b = end.timeIntervalSince1970
        var total = 0.0
        var found = false
        for (i, t) in times.enumerated() where t > a && t <= b {
            if let v = series[i] { total += v; found = true }
        }
        return found ? total : nil
    }
}

struct PointForecast {
    let latitude: Double
    let longitude: Double
    let timeZone: TimeZone
    let series: HourlySeries
}

enum WeatherError: LocalizedError {
    case server(String)
    case http(Int)
    case empty

    var errorDescription: String? {
        switch self {
        case .server(let reason): return "Weather service: \(reason)"
        case .http(let code): return "Weather service returned an error (\(code))."
        case .empty: return "No weather data was returned."
        }
    }
}

/// Open-Meteo forecast client. One request fetches every point we need (observer + horizon samples).
struct WeatherService {
    static let hourlyVariables = [
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high",
        "relative_humidity_2m", "dew_point_2m", "visibility",
        "precipitation", "precipitation_probability", "weather_code",
        "temperature_2m", "wind_speed_10m"
    ]

    private struct Response: Decodable {
        let latitude: Double
        let longitude: Double
        let timezone: String
        let utc_offset_seconds: Int
        let hourly: [String: [Double?]]
    }

    private struct ErrorResponse: Decodable {
        let reason: String
    }

    func fetch(points: [(latitude: Double, longitude: Double)]) async throws -> [PointForecast] {
        var components = URLComponents(string: Config.forecastBaseURL)!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "latitude", value: points.map { String(format: "%.4f", $0.latitude) }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: points.map { String(format: "%.4f", $0.longitude) }.joined(separator: ",")),
            URLQueryItem(name: "hourly", value: Self.hourlyVariables.joined(separator: ",")),
            // +1 day on each side so time-zone edges never fall outside the data.
            URLQueryItem(name: "past_days", value: String(Config.daysBack + 1)),
            URLQueryItem(name: "forecast_days", value: String(min(16, Config.daysForward + 2))),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime")
        ]
        if let key = Config.openMeteoAPIKey {
            items.append(URLQueryItem(name: "apikey", value: key))
        }
        components.queryItems = items

        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            if let err = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw WeatherError.server(err.reason)
            }
            throw WeatherError.http(http.statusCode)
        }

        let decoder = JSONDecoder()
        let decoded: [Response]
        if let list = try? decoder.decode([Response].self, from: data) {
            decoded = list
        } else {
            decoded = [try decoder.decode(Response.self, from: data)]
        }
        guard !decoded.isEmpty else { throw WeatherError.empty }

        return decoded.map { r in
            let times = (r.hourly["time"] ?? []).compactMap { $0 }
            var values = r.hourly
            values.removeValue(forKey: "time")
            let tz = TimeZone(identifier: r.timezone)
                ?? TimeZone(secondsFromGMT: r.utc_offset_seconds)
                ?? .current
            return PointForecast(latitude: r.latitude, longitude: r.longitude, timeZone: tz,
                                 series: HourlySeries(times: times, values: values))
        }
    }
}

// MARK: - Place search

struct GeocodingService {
    private struct Response: Decodable {
        let results: [Place]?
    }
    private struct Place: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
        let country: String?
        let admin1: String?
    }

    func search(_ query: String) async throws -> [SavedLocation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        var components = URLComponents(string: Config.geocodingBaseURL)!
        var items = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "15"),
            URLQueryItem(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        if let key = Config.openMeteoAPIKey {
            items.append(URLQueryItem(name: "apikey", value: key))
        }
        components.queryItems = items
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let response = try JSONDecoder().decode(Response.self, from: data)
        return (response.results ?? []).map { r in
            SavedLocation(name: r.name,
                          detail: [r.admin1, r.country].compactMap { $0 }.joined(separator: ", "),
                          latitude: r.latitude,
                          longitude: r.longitude)
        }
    }
}
