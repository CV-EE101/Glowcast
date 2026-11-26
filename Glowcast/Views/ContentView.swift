import SwiftUI

struct ContentView: View {
    @Environment(ForecastStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase

    @State private var showPlaces = false
    @State private var showSettings = false
    @State private var detail: GlowScore?

    private var prefs: DisplaySettings { settings.value }

    private var format: TimeFormatting {
        TimeFormatting(timeZone: store.timeZone, clock: prefs.clockStyle)
    }

    private var visibleDays: [DayForecast] {
        store.days.filter { $0.offset >= -prefs.daysBack && $0.offset <= prefs.daysForward }
    }

    private var selectedDay: DayForecast? {
        visibleDays.first { $0.offset == store.selectedOffset }
    }

    var body: some View {
        ZStack {
            SkyBackground(score: selectedDay?.bestScore ?? 35, animated: prefs.animatedBackground)

            ScrollView {
                VStack(spacing: 18) {
                    header
                        .padding(.horizontal, 18)

                    if prefs.showFavoritesBar && !store.favorites.isEmpty {
                        favoritesBar
                    }

                    if !visibleDays.isEmpty {
                        DayStrip(days: visibleDays,
                                 selected: Binding(get: { store.selectedOffset },
                                                   set: { store.selectDay($0) }),
                                 format: format,
                                 showScores: prefs.showDayStripScores)
                    }

                    if let message = store.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .symbolRenderingMode(.multicolor)
                            .glassCard()
                            .padding(.horizontal, 18)
                    }

                    if let day = selectedDay {
                        dayContent(day)
                            .padding(.horizontal, 18)
                    } else if store.isLoading {
                        VStack(spacing: 14) {
                            ProgressView().tint(.white).controlSize(.large)
                            Text("Reading the sky…").font(.subheadline).opacity(0.7)
                        }
                        .padding(.top, 80)
                    } else if store.activeLocation == nil {
                        choosePlaceCard
                            .padding(.horizontal, 18)
                    }

                    footer
                }
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.refresh(force: true) }
        }
        .foregroundStyle(.white)
        .fontDesign(.rounded)
        .sensoryFeedback(.selection, trigger: store.selectedOffset) { _, _ in prefs.haptics }
        .animation(.easeInOut(duration: 0.3), value: store.selectedOffset)
        .sheet(isPresented: $showPlaces) {
            LocationsView()
                .environment(store)
                .environment(settings)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environment(store)
                .environment(settings)
        }
        .sheet(item: $detail) { score in
            EventDetailView(score: score, format: format, prefs: prefs)
        }
        .task { await store.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !store.days.isEmpty { store.reload(force: false) }
        }
        .onChange(of: prefs.daysBack) { _, _ in keepSelectionVisible() }
        .onChange(of: prefs.daysForward) { _, _ in keepSelectionVisible() }
    }

    /// Only needed if the user shrinks the day range in Settings past the day they're viewing.
    private func keepSelectionVisible() {
        if !visibleDays.contains(where: { $0.offset == store.selectedOffset }) {
            store.selectDay(0)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            Button { showPlaces = true } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: store.usingCurrentLocation ? "location.fill" : "mappin.and.ellipse")
                            .font(.subheadline)
                        Text(store.activeLocation?.name ?? (store.isLoading ? "Locating…" : "Choose a place"))
                            .font(.title2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .opacity(0.7)
                    }
                    if let day = selectedDay {
                        Text("\(TimeFormatting.relativeDay(day.offset)) · \(format.fullDate(day.date))")
                            .font(.subheadline)
                            .opacity(0.75)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if store.selectedOffset != 0 && !visibleDays.isEmpty {
                    Button("Today") { store.selectDay(0) }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.15)))
                }
                if store.activeLocation != nil {
                    circleButton(store.isActiveFavorite ? "star.fill" : "star",
                                 tint: store.isActiveFavorite ? Theme.golden : .white,
                                 label: store.isActiveFavorite ? "Remove from favorites" : "Add to favorites") {
                        withAnimation { store.toggleActiveFavorite() }
                    }
                }
                circleButton("gearshape.fill", tint: .white, label: "Settings") {
                    showSettings = true
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func circleButton(_ symbol: String, tint: Color, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.white.opacity(0.15)))
        }
        .accessibilityLabel(label)
    }

    // MARK: Favorites bar

    private var favoritesBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                favoritePill(title: "Current", symbol: "location.fill",
                             selected: store.usingCurrentLocation) {
                    store.select(nil)
                }
                ForEach(store.favorites) { place in
                    favoritePill(title: place.name, symbol: "star.fill",
                                 selected: store.selectedLocationID == place.id) {
                        store.select(place)
                    }
                }
            }
            .padding(.horizontal, 18)
        }
        .scrollIndicators(.hidden)
    }

    private func favoritePill(title: String, symbol: String, selected: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption2)
                    .foregroundStyle(selected ? Color.black.opacity(0.7) : Theme.golden)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.black : Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(selected ? AnyShapeStyle(Theme.golden) : AnyShapeStyle(Color.white.opacity(0.12)))
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(selected ? 0 : 0.15), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: Content

    @ViewBuilder
    private func dayContent(_ day: DayForecast) -> some View {
        VStack(spacing: 18) {
            if prefs.showSunriseCard {
                EventCard(kind: .sunrise, score: day.sunrise, light: day.light,
                          confidence: day.confidence, format: format, prefs: prefs) { detail = day.sunrise }
            }
            if prefs.showSunsetCard {
                EventCard(kind: .sunset, score: day.sunset, light: day.light,
                          confidence: day.confidence, format: format, prefs: prefs) { detail = day.sunset }
            }
            if prefs.showLightCard {
                LightCard(day: day, format: format, prefs: prefs)
            }
            if prefs.showMoon {
                MoonCard(moon: day.moon)
            }
        }
    }

    private var choosePlaceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Choose a place", systemImage: "globe.americas.fill")
                .font(.headline)
            Text("Search any town, address or zip code worldwide, or drop a pin on the map.")
                .font(.subheadline)
                .opacity(0.8)
            Button {
                showPlaces = true
            } label: {
                Text("Find a place")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Theme.golden))
            }
            .buttonStyle(.plain)
        }
        .glassCard()
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if prefs.showUpdatedFooter, let updated = store.lastUpdated {
                Text("Updated \(updated.formatted(date: .omitted, time: .shortened)) · Pull to refresh")
            }
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
        }
        .font(.caption2)
        .opacity(0.55)
        .padding(.top, 6)
    }
}
