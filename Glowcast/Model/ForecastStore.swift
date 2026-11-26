import Foundation
import CoreLocation
import Observation

struct DayForecast: Identifiable {
    let offset: Int              // days from today (negative = past)
    var id: Int { offset }
    let date: Date               // local midnight at the location
    let light: DayLight
    let sunrise: GlowScore?
    let sunset: GlowScore?
    let dayLengthChange: TimeInterval?
    let moon: MoonPhase

    var bestScore: Int? {
        [sunrise?.score, sunset?.score].compactMap { $0 }.max()
    }

    var confidence: String {
        switch offset {
        case ..<0: return "Archived forecast"
        case 0...2: return "High confidence"
        case 3...5: return "Medium confidence"
        default: return "Low confidence · long range"
        }
    }
}

@MainActor
@Observable
final class ForecastStore {
    // Persisted
    var savedLocations: [SavedLocation] = [] { didSet { persist() } }
    /// nil = use the device's current location.
    var selectedLocationID: UUID? { didSet { persist() } }

    // State
    var currentLocation: SavedLocation?
    var days: [DayForecast] = []
    var selectedOffset: Int = 0
    var timeZone: TimeZone = .current
    var isLoading = false
    var errorMessage: String?
    var lastUpdated: Date?

    private let locationProvider = LocationProvider()
    private let weather = WeatherService()
    @ObservationIgnored private var cache: [String: (fetched: Date, days: [DayForecast], tz: TimeZone)] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var restoring = true

    private static let fallback = SavedLocation(name: "London", detail: "England, United Kingdom",
                                                latitude: 51.5074, longitude: -0.1278)

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "savedLocations"),
           let list = try? JSONDecoder().decode([SavedLocation].self, from: data) {
            savedLocations = list
        }
        if let idString = defaults.string(forKey: "selectedLocationID"), let id = UUID(uuidString: idString),
           savedLocations.contains(where: { $0.id == id }) {
            selectedLocationID = id
        }
        restoring = false
    }

    var usingCurrentLocation: Bool { selectedLocationID == nil }

    var activeLocation: SavedLocation? {
        if let id = selectedLocationID { return savedLocations.first { $0.id == id } }
        return currentLocation
    }

    var selectedDay: DayForecast? { days.first { $0.offset == selectedOffset } }

    // MARK: Actions

    func start() async {
        await refresh(force: false)
    }

    func select(_ location: SavedLocation?) {
        selectedLocationID = location?.id
        selectedOffset = 0
        days = []
        reload(force: false)
    }

    func add(_ location: SavedLocation) {
        if let existing = savedLocations.first(where: {
            abs($0.latitude - location.latitude) < 0.01 && abs($0.longitude - location.longitude) < 0.01
        }) {
            select(existing)
        } else {
            savedLocations.append(location)
            select(location)
        }
    }

    func remove(at offsets: IndexSet) {
        let removed = offsets.map { savedLocations[$0].id }
        for index in offsets.sorted(by: >) { savedLocations.remove(at: index) }
        if let sel = selectedLocationID, removed.contains(sel) { select(nil) }
    }

    func reload(force: Bool) {
        loadTask?.cancel()
        loadTask = Task { await refresh(force: force) }
    }

    func refresh(force: Bool) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        // Resolve where we are.
        var location = activeLocation
        if usingCurrentLocation {
            do {
                let fix = try await locationProvider.requestLocation()
                let place = await locationProvider.placeName(for: fix)
                let loc = SavedLocation(name: place.name, detail: place.detail,
                                        latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
                currentLocation = loc
                location = loc
            } catch {
                if currentLocation == nil {
                    errorMessage = (error as? LocationError)?.errorDescription
                        ?? "Couldn't get your location. Showing London — tap the place name to change."
                    currentLocation = Self.fallback
                }
                location = currentLocation
            }
        }
        guard let location, !Task.isCancelled else { return }

        if !force, let cached = cache[location.cacheKey],
           Date().timeIntervalSince(cached.fetched) < Config.cacheLifetime {
            apply(days: cached.days, tz: cached.tz, fetched: cached.fetched)
            return
        }

        do {
            let result = try await buildForecast(for: location)
            guard !Task.isCancelled else { return }
            cache[location.cacheKey] = (Date(), result.days, result.tz)
            apply(days: result.days, tz: result.tz, fetched: Date())
        } catch is CancellationError {
            return
        } catch let urlError as URLError where urlError.code == .cancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func apply(days: [DayForecast], tz: TimeZone, fetched: Date) {
        self.timeZone = tz
        self.days = days
        self.lastUpdated = fetched
        if !days.contains(where: { $0.offset == selectedOffset }) { selectedOffset = 0 }
    }

    // MARK: Forecast building

    private func buildForecast(for location: SavedLocation) async throws -> (days: [DayForecast], tz: TimeZone) {
        let lat = location.latitude
        let lon = location.longitude

        // Sun bearings for today decide where we sample the horizon (they change < 1°/day).
        let noonNow = SolarCalculator.solarNoon(near: Date(), latitude: lat, longitude: lon)
        let today = DayLight.compute(solarNoon: noonNow, dayStart: noonNow.addingTimeInterval(-12 * 3600),
                                     latitude: lat, longitude: lon)
        let riseBearing = today.sunriseAzimuth ?? 90
        let setBearing = today.sunsetAzimuth ?? 270

        let distances = Config.horizonSampleDistancesKm
        var points: [(latitude: Double, longitude: Double)] = [(lat, lon)]
        for d in distances { points.append(Geo.destination(latitude: lat, longitude: lon, bearing: riseBearing, distanceKm: d)) }
        for d in distances { points.append(Geo.destination(latitude: lat, longitude: lon, bearing: setBearing, distanceKm: d)) }

        let forecasts = try await weather.fetch(points: points)
        guard let observer = forecasts.first else { throw WeatherError.empty }
        let n = distances.count
        let riseHorizon = zip(distances, forecasts.dropFirst().prefix(n)).map { (distanceKm: $0, series: $1.series) }
        let setHorizon = zip(distances, forecasts.dropFirst(1 + n).prefix(n)).map { (distanceKm: $0, series: $1.series) }

        let tz = observer.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let todayStart = calendar.startOfDay(for: Date())

        let lights: [(Int, Date, DayLight)] = (-(Config.daysBack + 1)...Config.daysForward).compactMap { (offset: Int) -> (Int, Date, DayLight)? in
            guard let start = calendar.date(byAdding: .day, value: offset, to: todayStart) else { return nil }
            return (offset, start, DayLight.compute(dayStart: start, latitude: lat, longitude: lon))
        }

        var result: [DayForecast] = []
        for (i, entry) in lights.enumerated() where entry.0 >= -Config.daysBack {
            let (offset, start, light) = entry
            var change: TimeInterval?
            if i > 0, let a = light.dayLength, let b = lights[i - 1].2.dayLength { change = a - b }

            let sunrise = light.sunrise.flatMap { time in
                GlowScorer.score(kind: .sunrise, time: time, azimuth: light.sunriseAzimuth ?? riseBearing,
                                 peakWindow: light.sunrisePeakWindow, observer: observer.series, horizon: riseHorizon)
            }
            let sunset = light.sunset.flatMap { time in
                GlowScorer.score(kind: .sunset, time: time, azimuth: light.sunsetAzimuth ?? setBearing,
                                 peakWindow: light.sunsetPeakWindow, observer: observer.series, horizon: setHorizon)
            }
            result.append(DayForecast(offset: offset, date: start, light: light,
                                      sunrise: sunrise, sunset: sunset, dayLengthChange: change,
                                      moon: MoonCalculator.phase(at: light.sunset ?? light.solarNoon)))
        }
        return (result, tz)
    }

    // MARK: Persistence

    private func persist() {
        guard !restoring else { return }
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(savedLocations) {
            defaults.set(data, forKey: "savedLocations")
        }
        defaults.set(selectedLocationID?.uuidString, forKey: "selectedLocationID")
    }
}
