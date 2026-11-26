import Foundation
import Observation

enum TemperatureUnit: String, Codable, CaseIterable, Identifiable {
    case auto, celsius, fahrenheit
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }
}

enum DistanceUnit: String, Codable, CaseIterable, Identifiable {
    case auto, metric, imperial
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .metric: return "Kilometers (km, km/h)"
        case .imperial: return "Miles (mi, mph)"
        }
    }
}

enum ClockStyle: String, Codable, CaseIterable, Identifiable {
    case auto, twelveHour, twentyFourHour
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .twelveHour: return "12-hour"
        case .twentyFourHour: return "24-hour"
        }
    }
}

/// Everything the user can switch on or off. Every field has a default, so new
/// settings added later never wipe out the ones already saved.
struct DisplaySettings: Codable, Equatable {
    // Home screen
    var showFavoritesBar = true
    var showDayStripScores = true
    var showSunriseCard = true
    var showSunsetCard = true
    var showLightCard = true
    var showSunPath = true
    var showMoon = true
    var showUpdatedFooter = true

    // Sunrise & sunset cards
    var showQualityBlurb = true
    var showDirection = true
    var showPeakWindow = true
    var showConfidence = true
    var showFactors = true
    var factorCanvas = true
    var factorHorizon = true
    var factorLowCloud = true
    var factorClarity = true
    var factorRain = true

    // Light phases
    var showAstronomical = true
    var showNautical = true
    var showFirstLastLight = true
    var showBlueHour = true
    var showGoldenHour = true
    var showSunriseSunsetRows = true
    var showSolarNoon = true
    var showDaylight = true

    // Days
    var daysBack = 10
    var daysForward = 10

    // Units & feel
    var temperatureUnit: TemperatureUnit = .auto
    var distanceUnit: DistanceUnit = .auto
    var clockStyle: ClockStyle = .auto
    var animatedBackground = true
    var haptics = true

    func showsFactor(_ id: String) -> Bool {
        switch id {
        case "canvas": return factorCanvas
        case "horizon": return factorHorizon
        case "low": return factorLowCloud
        case "clarity": return factorClarity
        case "rain": return factorRain
        default: return true
        }
    }

    // MARK: Unit formatting

    var usesImperialDistance: Bool {
        switch distanceUnit {
        case .metric: return false
        case .imperial: return true
        case .auto: return Locale.current.measurementSystem != .metric
        }
    }

    func temperature(_ celsius: Double) -> String {
        let measurement = Measurement(value: celsius, unit: UnitTemperature.celsius)
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
        switch temperatureUnit {
        case .auto:
            return measurement.formatted(.measurement(width: .abbreviated, usage: .weather, numberFormatStyle: number))
        case .celsius:
            return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvidedUnit, numberFormatStyle: number))
        case .fahrenheit:
            return measurement.converted(to: .fahrenheit)
                .formatted(.measurement(width: .abbreviated, usage: .asProvidedUnit, numberFormatStyle: number))
        }
    }

    func speed(kmh: Double) -> String {
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
        var measurement = Measurement(value: kmh, unit: UnitSpeed.kilometersPerHour)
        if usesImperialDistance { measurement.convert(to: .milesPerHour) }
        return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvidedUnit, numberFormatStyle: number))
    }

    func distance(km: Double, decimals: Int = 0) -> String {
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...decimals))
        var measurement = Measurement(value: km, unit: UnitLength.kilometers)
        if usesImperialDistance { measurement.convert(to: .miles) }
        return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvidedUnit, numberFormatStyle: number))
    }
}

@MainActor
@Observable
final class AppSettings {
    var value: DisplaySettings { didSet { save() } }

    private static let storageKey = "displaySettings"

    init() {
        value = Self.load()
    }

    func reset() {
        value = DisplaySettings()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    /// Loads saved settings on top of the defaults, so missing keys fall back gracefully.
    private static func load() -> DisplaySettings {
        guard let savedData = UserDefaults.standard.data(forKey: storageKey),
              let saved = try? JSONSerialization.jsonObject(with: savedData) as? [String: Any],
              let defaultData = try? JSONEncoder().encode(DisplaySettings()),
              var merged = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any]
        else { return DisplaySettings() }

        for (key, value) in saved { merged[key] = value }

        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged),
              let result = try? JSONDecoder().decode(DisplaySettings.self, from: mergedData)
        else { return DisplaySettings() }
        return result
    }
}
