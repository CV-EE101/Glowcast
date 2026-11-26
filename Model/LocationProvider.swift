import Foundation
import CoreLocation

struct SavedLocation: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var detail: String
    var latitude: Double
    var longitude: Double

    var cacheKey: String { String(format: "%.3f,%.3f", latitude, longitude) }
}

enum LocationError: LocalizedError {
    case denied
    var errorDescription: String? {
        "Location access is off. Search for a place instead, or enable location in Settings."
    }
}

/// Small async wrapper around CLLocationManager for one-shot location requests.
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var isDenied: Bool {
        let s = manager.authorizationStatus
        return s == .denied || s == .restricted
    }

    @MainActor
    func requestLocation() async throws -> CLLocation {
        var status = manager.authorizationStatus
        if status == .notDetermined {
            status = await withCheckedContinuation { continuation in
                authContinuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            throw LocationError.denied
        }
        return try await withCheckedThrowingContinuation { continuation in
            locationContinuation?.resume(throwing: CancellationError())
            locationContinuation = continuation
            manager.requestLocation()
        }
    }

    @MainActor
    func placeName(for location: CLLocation) async -> (name: String, detail: String) {
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        let name = placemark?.locality ?? placemark?.name ?? "Current Location"
        let detail = [placemark?.administrativeArea, placemark?.country].compactMap { $0 }.joined(separator: ", ")
        return (name, detail)
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        guard status != .notDetermined, let c = authContinuation else { return }
        authContinuation = nil
        c.resume(returning: status)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, let c = locationContinuation else { return }
        locationContinuation = nil
        c.resume(returning: location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let c = locationContinuation else { return }
        locationContinuation = nil
        c.resume(throwing: error)
    }
}
