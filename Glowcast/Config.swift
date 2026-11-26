import Foundation

/// App-wide configuration.
///
/// Weather data comes from Open-Meteo (https://open-meteo.com).
/// • Personal / non-commercial use: NO API key needed — leave `openMeteoAPIKey` as nil.
/// • If you ever publish the app commercially, buy an Open-Meteo API plan and paste the key
///   here. The app will then automatically switch to the reserved "customer-" servers.
enum Config {
    static let openMeteoAPIKey: String? = nil

    /// How many days either side of today the app shows.
    static let daysBack = 10
    static let daysForward = 10

    /// Distances (km) along the sun's bearing where we sample clouds that could block the light.
    static let horizonSampleDistancesKm: [Double] = [50, 120, 200]
    /// Relative importance of each horizon sample (nearest matters most).
    static let horizonSampleWeights: [Double] = [0.5, 0.3, 0.2]

    /// Cached forecasts are reused for this long before refetching.
    static let cacheLifetime: TimeInterval = 30 * 60

    static var forecastBaseURL: String {
        openMeteoAPIKey == nil
            ? "https://api.open-meteo.com/v1/forecast"
            : "https://customer-api.open-meteo.com/v1/forecast"
    }

    static var geocodingBaseURL: String {
        openMeteoAPIKey == nil
            ? "https://geocoding-api.open-meteo.com/v1/search"
            : "https://customer-geocoding-api.open-meteo.com/v1/search"
    }
}
