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
    /// Saved places the user starred, in the order they were starred.
    var favoriteIDs: [UUID] = [] { didSet { persist() } }
    /// nil = use the device's current location.
    var selectedLocationID: UUID? { didSet { persist() } }

    // State
    var currentLocation: SavedLocation?
    var days: [DayForecast] = []
    /// Only ever changed by the user tapping a day (or "Today").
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
    @ObservationIgnored private var lastLocationKey: String?
    @ObservationIgnored private var lastSelectedDate: Date?

    private static let maxRecents = 12

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "savedLocations"),
           let list = try? JSONDecoder().decode([SavedLocation].self, from: data) {
            savedLocations = list
        }
        if let ids = defaults.stringArray(forKey: "favoriteIDs") {
            favoriteIDs = ids.compactMap { UUID(uuidString: $0) }.filter { id in savedLocations.contains { $0.id == id } }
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

    // MARK: Favorites & recents

    var favorites: [SavedLocation] {
        favoriteIDs.compactMap { id in savedLocations.first { $0.id == id } }
    }

    var recents: [SavedLocation] {
        savedLocations.filter { !favoriteIDs.contains($0.id) }
    }

    func isFavorite(_ location: SavedLocation) -> Bool {
        favoriteIDs.contains(location.id)
    }

    /// Whether the place currently on screen is starred.
    var isActiveFavorite: Bool {
        guard let active = activeLocation else { return false }
        if usingCurrentLocation { return favorites.contains { Self.isNear($0, active) } }
        return favoriteIDs.contains(active.id)
    }

    func toggleFavorite(_ location: SavedLocation) {
        if let index = favoriteIDs.firstIndex(of: location.id) {
            favoriteIDs.remove(at: index)
            trimRecents()
        } else {
            favoriteIDs.append(location.id)
        }
    }

    /// Star / unstar whatever is on screen. Starring "Current Location" saves a copy of that spot.
    func toggleActiveFavorite() {
        guard let active = activeLocation else { return }
        if usingCurrentLocation {
            if let existing = favorites.first(where: { Self.isNear($0, active) }) {
                favoriteIDs.removeAll { $0 == existing.id }
            } else {
                var copy = active
                copy.id = UUID()
                savedLocations.insert(copy, at: 0)
                favoriteIDs.append(copy.id)
            }
        } else {
            toggleFavorite(active)
        }
    }

    // MARK: Actions

    func start() async {
        await refresh(force: false)
    }

    func select(_ location: SavedLocation?) {
        guard location?.id != selectedLocationID || days.isEmpty else { return }
        selectedLocationID = location?.id
        days = []
        reload(force: false)
    }

    func add(_ location: SavedLocation, favorite: Bool = false) {
        if let existing = savedLocations.first(where: { Self.isNear($0, location) }) {
            if favorite && !favoriteIDs.contains(existing.id) { favoriteIDs.append(existing.id) }
            select(existing)
        } else {
            savedLocations.insert(location, at: 0)
            if favorite { favoriteIDs.append(location.id) }
            select(location)
            trimRecents()
        }
    }

    func delete(_ location: SavedLocation) {
        favoriteIDs.removeAll { $0 == location.id }
        savedLocations.removeAll { $0.id == location.id }
        if selectedLocationID == location.id { select(nil) }
    }

    func reload(force: Bool) {
        loadTask?.cancel()
        loadTask = Task { await refresh(force: force) }
    }

    private func trimRecents() {
        let extra = recents.dropFirst(Self.maxRecents).map(\.id).filter { $0 != selectedLocationID }
        if !extra.isEmpty { savedLocations.removeAll { extra.contains($0.id) } }
    }

    private static func isNear(_ a: SavedLocation, _ b: SavedLocation) -> Bool {
        abs(a.latitude - b.latitude) < 0.01 && abs(a.longitude - b.longitude) < 0.01
    }

    // MARK: Loading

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
                        ?? "Couldn't get your location. Tap the place name to choose one."
                }
                location = currentLocation
            }
        }
        guard let location, !Task.isCancelled else { return }

        if !force, let cached = cache[location.cacheKey],
           Date().timeIntervalSince(cached.fetched) < Config.cacheLifetime {
            apply(days: cached.days, tz: cached.tz, fetched: cached.fetched, locationKey: location.cacheKey)
            return
        }

        do {
            let result = try await buildForecast(for: location)
            guard !Task.isCancelled else { return }
            cache[location.cacheKey] = (Date(), result.days, result.tz)
            apply(days: result.days, tz: result.tz, fetched: Date(), locationKey: location.cacheKey)
        } catch is CancellationError {
            return
        } catch let urlError as URLError where urlError.code == .cancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Swaps in fresh data without moving the user off the day they're looking at.
    private func apply(days newDays: [DayForecast], tz: TimeZone, fetched: Date, locationKey: String) {
        let previousDate = selectedDay?.date ?? lastSelectedDate
        let sameLocation = locationKey == lastLocationKey

        timeZone = tz
        days = newDays
        lastUpdated = fetched
        lastLocationKey = locationKey

        // Same place: keep the same calendar day, even if "today" rolled over at midnight.
        if sameLocation, let previousDate,
           let match = newDays.first(where: { abs($0.date.timeIntervalSince(previousDate)) < 3 * 3600 }) {
            selectedOffset = match.offset
        } else if !newDays.contains(where: { $0.offset == selectedOffset }) {
            selectedOffset = 0
        }
        lastSelectedDate = selectedDay?.date
    }

    /// Called when the user taps a day.
    func selectDay(_ offset: Int) {
        selectedOffset = offset
        lastSelectedDate = selectedDay?.date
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
        defaults.set(favoriteIDs.map(\.uuidString), forKey: "favoriteIDs")
        defaults.set(selectedLocationID?.uuidString, forKey: "selectedLocationID")
    }
}
