import SwiftUI
import MapKit

struct LocationsView: View {
    @Environment(ForecastStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @StateObject private var search = PlaceSearchModel()
    @State private var query = ""
    @State private var resolvingID: String?
    @State private var resolveError: String?

    var body: some View {
        NavigationStack {
            List {
                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    searchResults
                } else {
                    Section {
                        Button {
                            store.select(nil)
                            dismiss()
                        } label: {
                            placeRow(name: "Current Location",
                                     detail: store.currentLocation?.name ?? "Uses your GPS",
                                     symbol: "location.fill",
                                     selected: store.usingCurrentLocation)
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            MapPickerView { place in
                                store.add(place)
                                dismiss()
                            }
                        } label: {
                            placeRow(name: "Pick on Map", detail: "Drop a pin anywhere in the world",
                                     symbol: "map.fill", selected: false)
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    Section {
                        if store.favorites.isEmpty {
                            Text("Tap the star next to any place to add it here. Favorites also appear as quick buttons on the main screen.")
                                .font(.footnote)
                                .opacity(0.65)
                        }
                        ForEach(store.favorites) { place in
                            savedRow(place)
                        }
                    } header: {
                        Text("Favorites")
                    }
                    .listRowBackground(Color.white.opacity(0.08))

                    if !store.recents.isEmpty {
                        Section("Recent") {
                            ForEach(store.recents) { place in
                                savedRow(place)
                            }
                        }
                        .listRowBackground(Color.white.opacity(0.08))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SkyBackground(score: 45, animated: settings.value.animatedBackground))
            .navigationTitle("Places")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "City, address, zip code, park…")
            .autocorrectionDisabled()
            .onChange(of: query) { _, newValue in
                resolveError = nil
                search.search(newValue)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .foregroundStyle(.white)
        .fontDesign(.rounded)
    }

    // MARK: Sections

    @ViewBuilder
    private var searchResults: some View {
        Section {
            if let resolveError {
                Text(resolveError).opacity(0.7)
            } else if search.failed {
                Text("Search isn't available right now. Check your connection.").opacity(0.7)
            } else if search.completions.isEmpty {
                if search.isSearching {
                    HStack { Spacer(); ProgressView().tint(.white); Spacer() }
                } else {
                    Text("No places found. Try a town, address or zip code.").opacity(0.7)
                }
            }
            ForEach(search.completions, id: \.self) { completion in
                let rowID = completion.title + "|" + completion.subtitle
                HStack(spacing: 12) {
                    Button {
                        choose(completion, favorite: false)
                    } label: {
                        placeRow(name: completion.title,
                                 detail: completion.subtitle,
                                 symbol: "mappin.circle.fill",
                                 selected: false,
                                 busy: resolvingID == rowID)
                    }
                    .buttonStyle(.plain)

                    Button {
                        choose(completion, favorite: true)
                    } label: {
                        Image(systemName: "star")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.golden)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add to favorites")
                }
            }
        } header: {
            Text("Results")
        } footer: {
            Text("Tap a place to view it, or tap the star to save it as a favorite.")
        }
        .listRowBackground(Color.white.opacity(0.08))
    }

    private func savedRow(_ place: SavedLocation) -> some View {
        let favorite = store.isFavorite(place)
        return HStack(spacing: 12) {
            Button {
                store.select(place)
                dismiss()
            } label: {
                placeRow(name: place.name, detail: place.detail,
                         symbol: favorite ? "star.circle.fill" : "clock.arrow.circlepath",
                         selected: store.selectedLocationID == place.id)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation { store.toggleFavorite(place) }
            } label: {
                Image(systemName: favorite ? "star.fill" : "star")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.golden)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(favorite ? "Remove from favorites" : "Add to favorites")
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                withAnimation { store.delete(place) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func placeRow(name: String, detail: String, symbol: String, selected: Bool, busy: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.golden)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.medium))
                if !detail.isEmpty {
                    Text(detail).font(.caption).opacity(0.65)
                }
            }
            Spacer()
            if busy {
                ProgressView().tint(.white)
            } else if selected {
                Image(systemName: "checkmark").font(.footnote.weight(.semibold))
            }
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
    }

    private func choose(_ completion: MKLocalSearchCompletion, favorite: Bool) {
        let rowID = completion.title + "|" + completion.subtitle
        guard resolvingID == nil else { return }
        resolvingID = rowID
        Task { @MainActor in
            defer { resolvingID = nil }
            do {
                let place = try await search.resolve(completion)
                store.add(place, favorite: favorite)
                dismiss()
            } catch {
                resolveError = "Couldn't find that place. Try another result."
            }
        }
    }
}
