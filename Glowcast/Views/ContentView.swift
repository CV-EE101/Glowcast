import SwiftUI

struct ContentView: View {
    @Environment(ForecastStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var showPlaces = false
    @State private var showAbout = false
    @State private var detail: GlowScore?

    private var format: TimeFormatting { TimeFormatting(timeZone: store.timeZone) }

    var body: some View {
        @Bindable var store = store

        ZStack {
            SkyBackground(score: store.selectedDay?.bestScore ?? 35)

            ScrollView {
                VStack(spacing: 18) {
                    header
                        .padding(.horizontal, 18)

                    if !store.days.isEmpty {
                        DayStrip(days: store.days, selected: $store.selectedOffset, format: format)
                    }

                    if let message = store.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .symbolRenderingMode(.multicolor)
                            .glassCard()
                            .padding(.horizontal, 18)
                    }

                    if let day = store.selectedDay {
                        dayContent(day)
                            .padding(.horizontal, 18)
                            .id(day.offset)
                            .transition(.opacity)
                    } else if store.isLoading {
                        VStack(spacing: 14) {
                            ProgressView().tint(.white).controlSize(.large)
                            Text("Reading the sky…").font(.subheadline).opacity(0.7)
                        }
                        .padding(.top, 80)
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
        .sensoryFeedback(.selection, trigger: store.selectedOffset)
        .animation(.easeInOut(duration: 0.35), value: store.selectedOffset)
        .sheet(isPresented: $showPlaces) { LocationsView() }
        .sheet(isPresented: $showAbout) { AboutScoreView() }
        .sheet(item: $detail) { score in EventDetailView(score: score, format: format) }
        .task { await store.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !store.days.isEmpty { store.reload(force: false) }
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .top) {
            Button { showPlaces = true } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: store.usingCurrentLocation ? "location.fill" : "mappin.and.ellipse")
                            .font(.subheadline)
                        Text(store.activeLocation?.name ?? "Locating…")
                            .font(.title2.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .opacity(0.7)
                    }
                    if let day = store.selectedDay {
                        Text("\(TimeFormatting.relativeDay(day.offset)) · \(format.fullDate(day.date))")
                            .font(.subheadline)
                            .opacity(0.75)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 10) {
                if store.selectedOffset != 0 {
                    Button("Today") { store.selectedOffset = 0 }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.15)))
                }
                Button { showAbout = true } label: {
                    Image(systemName: "info")
                        .font(.footnote.weight(.bold))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.15)))
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func dayContent(_ day: DayForecast) -> some View {
        VStack(spacing: 18) {
            EventCard(kind: .sunrise, score: day.sunrise, light: day.light,
                      confidence: day.confidence, format: format) { detail = day.sunrise }
            EventCard(kind: .sunset, score: day.sunset, light: day.light,
                      confidence: day.confidence, format: format) { detail = day.sunset }
            LightCard(day: day, format: format)
            MoonCard(moon: day.moon)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 40)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                    let next = store.selectedOffset + (value.translation.width < 0 ? 1 : -1)
                    if store.days.contains(where: { $0.offset == next }) {
                        store.selectedOffset = next
                    }
                }
        )
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if let updated = store.lastUpdated {
                Text("Updated \(updated.formatted(date: .omitted, time: .shortened)) · Pull to refresh")
            }
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
        }
        .font(.caption2)
        .opacity(0.55)
        .padding(.top, 6)
    }
}
