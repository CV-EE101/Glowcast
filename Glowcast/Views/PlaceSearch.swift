import SwiftUI
import MapKit
import CoreLocation

/// Worldwide place search powered by Apple Maps: towns, addresses, zip/post codes,
/// parks, beaches, peaks and landmarks in any country.
final class PlaceSearchModel: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var completions: [MKLocalSearchCompletion] = []
    @Published var failed = false
    @Published var isSearching = false

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func search(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            completer.cancel()
            completions = []
            failed = false
            isSearching = false
        } else {
            isSearching = true
            completer.queryFragment = trimmed
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        failed = false
        isSearching = false
        completions = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        failed = true
        isSearching = false
        completions = []
    }

    /// Turns a search suggestion into coordinates.
    func resolve(_ completion: MKLocalSearchCompletion) async throws -> SavedLocation {
        let request = MKLocalSearch.Request(completion: completion)
        let response = try await MKLocalSearch(request: request).start()
        guard let item = response.mapItems.first else { throw URLError(.resourceUnavailable) }
        let coordinate = item.placemark.coordinate
        return SavedLocation(name: completion.title,
                             detail: completion.subtitle,
                             latitude: coordinate.latitude,
                             longitude: coordinate.longitude)
    }
}

/// Drop a pin anywhere on Earth.
struct MapPickerView: View {
    var onPick: (SavedLocation) -> Void

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var pin: CLLocationCoordinate2D?
    @State private var saving = false

    var body: some View {
        ZStack(alignment: .bottom) {
            MapReader { proxy in
                Map(position: $position) {
                    UserAnnotation()
                    if let pin {
                        Marker("Selected spot", systemImage: "sun.horizon.fill", coordinate: pin)
                            .tint(.orange)
                    }
                }
                .mapStyle(.hybrid(elevation: .realistic))
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                }
                .onTapGesture { point in
                    if let coordinate = proxy.convert(point, from: .local) {
                        withAnimation(.easeOut(duration: 0.2)) { pin = coordinate }
                    }
                }
            }
            .ignoresSafeArea(edges: .bottom)

            Group {
                if let pin {
                    Button {
                        save(pin)
                    } label: {
                        HStack {
                            if saving { ProgressView().tint(.black) }
                            Text(saving ? "Saving…" : "Use this spot")
                                .font(.headline)
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(Theme.golden))
                    }
                    .disabled(saving)
                } else {
                    Text("Tap anywhere on the map to drop a pin")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
        }
        .navigationTitle("Pick on Map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private func save(_ coordinate: CLLocationCoordinate2D) {
        saving = true
        Task { @MainActor in
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
            let name = placemark?.locality ?? placemark?.name ?? placemark?.administrativeArea ?? "Dropped Pin"
            let detail = [placemark?.administrativeArea, placemark?.country]
                .compactMap { $0 }
                .filter { $0 != name }
                .joined(separator: ", ")
            saving = false
            onPick(SavedLocation(name: name,
                                 detail: detail.isEmpty ? String(format: "%.3f, %.3f", coordinate.latitude, coordinate.longitude) : detail,
                                 latitude: coordinate.latitude,
                                 longitude: coordinate.longitude))
        }
    }
}
