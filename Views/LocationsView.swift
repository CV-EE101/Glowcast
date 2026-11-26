import SwiftUI

struct LocationsView: View {
    @Environment(ForecastStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [SavedLocation] = []
    @State private var searching = false
    @State private var searchError: String?

    private let geocoder = GeocodingService()

    var body: some View {
        NavigationStack {
            List {
                if !query.isEmpty {
                    Section("Results") {
                        if searching && results.isEmpty {
                            HStack { Spacer(); ProgressView().tint(.white); Spacer() }
                        } else if let searchError {
                            Text(searchError).opacity(0.7)
                        } else if results.isEmpty && query.count >= 2 {
                            Text("No places found").opacity(0.7)
                        }
                        ForEach(results) { place in
                            Button {
                                store.add(place)
                                dismiss()
                            } label: {
                                placeRow(place, symbol: "mappin.circle.fill", selected: false)
                            }
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.08))
                } else {
                    Section {
                        Button {
                            store.select(nil)
                            dismiss()
                        } label: {
                            placeRow(SavedLocation(name: "Current Location",
                                                   detail: store.currentLocation?.name ?? "Uses your GPS",
                                                   latitude: 0, longitude: 0),
                                     symbol: "location.fill",
                                     selected: store.usingCurrentLocation)
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    if !store.savedLocations.isEmpty {
                        Section("Saved places") {
                            ForEach(store.savedLocations) { place in
                                Button {
                                    store.select(place)
                                    dismiss()
                                } label: {
                                    placeRow(place, symbol: "mappin.and.ellipse",
                                             selected: store.selectedLocationID == place.id)
                                }
                            }
                            .onDelete { store.remove(at: $0) }
                        }
                        .listRowBackground(Color.white.opacity(0.08))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SkyBackground(score: 45))
            .navigationTitle("Places")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search any town, peak or beach")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: query) {
                searchError = nil
                guard query.trimmingCharacters(in: .whitespaces).count >= 2 else {
                    results = []
                    return
                }
                searching = true
                defer { searching = false }
                try? await Task.sleep(for: .milliseconds(350))   // debounce typing
                guard !Task.isCancelled else { return }
                do {
                    results = try await geocoder.search(query)
                } catch {
                    if !Task.isCancelled { searchError = "Search failed. Check your connection." }
                }
            }
        }
        .foregroundStyle(.white)
        .fontDesign(.rounded)
    }

    private func placeRow(_ place: SavedLocation, symbol: String, selected: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.golden)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).font(.body.weight(.medium))
                if !place.detail.isEmpty {
                    Text(place.detail).font(.caption).opacity(0.65)
                }
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark").font(.footnote.weight(.semibold))
            }
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
    }
}
