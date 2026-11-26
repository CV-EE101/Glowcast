import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var showAbout = false
    @State private var confirmReset = false

    var body: some View {
        @Bindable var settings = settings

        NavigationStack {
            Form {
                Section {
                    toggle("Favorites bar", "star.fill", $settings.value.showFavoritesBar)
                    toggle("Scores on day picker", "calendar", $settings.value.showDayStripScores)
                    toggle("Sunrise card", "sunrise.fill", $settings.value.showSunriseCard)
                    toggle("Sunset card", "sunset.fill", $settings.value.showSunsetCard)
                    toggle("Light phases card", "sun.horizon.fill", $settings.value.showLightCard)
                    toggle("Moon phase", "moonphase.waxing.gibbous", $settings.value.showMoon)
                    toggle("Last updated note", "clock", $settings.value.showUpdatedFooter)
                } header: {
                    Text("Home screen")
                }

                Section {
                    toggle("Rating description", "text.quote", $settings.value.showQualityBlurb)
                    toggle("Sun direction", "location.north.fill", $settings.value.showDirection)
                    toggle("Peak color window", "sparkles", $settings.value.showPeakWindow)
                    toggle("Forecast confidence", "checkmark.seal", $settings.value.showConfidence)
                    toggle("Score breakdown", "chart.bar.fill", $settings.value.showFactors)
                } header: {
                    Text("Sunrise & sunset cards")
                }

                if settings.value.showFactors {
                    Section {
                        toggle("Cloud canvas", "cloud.sun.fill", $settings.value.factorCanvas)
                        toggle("Sun-side horizon", "sun.horizon.fill", $settings.value.factorHorizon)
                        toggle("Low cloud & fog", "cloud.fog.fill", $settings.value.factorLowCloud)
                        toggle("Air clarity", "eye.fill", $settings.value.factorClarity)
                        toggle("Rain", "cloud.rain.fill", $settings.value.factorRain)
                    } header: {
                        Text("Score breakdown bars")
                    } footer: {
                        Text("Hiding a bar only hides it from view. The score always uses every factor.")
                    }
                }

                if settings.value.showLightCard {
                    Section {
                        toggle("Sun path chart", "chart.xyaxis.line", $settings.value.showSunPath)
                        toggle("Astronomical twilight", "moon.stars.fill", $settings.value.showAstronomical)
                        toggle("Nautical twilight", "water.waves", $settings.value.showNautical)
                        toggle("First & last light", "light.min", $settings.value.showFirstLastLight)
                        toggle("Blue hour", "circle.lefthalf.filled", $settings.value.showBlueHour)
                        toggle("Golden hour", "sun.haze.fill", $settings.value.showGoldenHour)
                        toggle("Sunrise & sunset times", "sunrise", $settings.value.showSunriseSunsetRows)
                        toggle("Solar noon", "sun.max.fill", $settings.value.showSolarNoon)
                        toggle("Daylight length", "hourglass", $settings.value.showDaylight)
                    } header: {
                        Text("Light phases")
                    }
                }

                Section {
                    Stepper(value: $settings.value.daysBack, in: 0...10) {
                        Label("Past days: \(settings.value.daysBack)", systemImage: "arrow.uturn.backward")
                    }
                    Stepper(value: $settings.value.daysForward, in: 1...10) {
                        Label("Future days: \(settings.value.daysForward)", systemImage: "arrow.forward")
                    }
                } header: {
                    Text("Day picker")
                } footer: {
                    Text("Forecasts more than about 5 days ahead are a rough guide.")
                }

                Section {
                    Picker(selection: $settings.value.temperatureUnit) {
                        ForEach(TemperatureUnit.allCases) { Text($0.label).tag($0) }
                    } label: {
                        Label("Temperature", systemImage: "thermometer.medium")
                    }
                    Picker(selection: $settings.value.distanceUnit) {
                        ForEach(DistanceUnit.allCases) { Text($0.label).tag($0) }
                    } label: {
                        Label("Distance & wind", systemImage: "ruler")
                    }
                    Picker(selection: $settings.value.clockStyle) {
                        ForEach(ClockStyle.allCases) { Text($0.label).tag($0) }
                    } label: {
                        Label("Time format", systemImage: "clock")
                    }
                } header: {
                    Text("Units")
                } footer: {
                    Text("Automatic follows your iPhone's region settings.")
                }

                Section {
                    toggle("Animated background", "wand.and.stars", $settings.value.animatedBackground)
                    toggle("Haptics", "hand.tap.fill", $settings.value.haptics)
                } header: {
                    Text("Feel")
                }

                Section {
                    Button {
                        showAbout = true
                    } label: {
                        Label("How the score works", systemImage: "info.circle")
                    }
                    Link(destination: URL(string: "https://open-meteo.com/")!) {
                        Label("Weather data by Open-Meteo.com", systemImage: "link")
                    }
                    Button(role: .destructive) {
                        confirmReset = true
                    } label: {
                        Label("Reset all settings", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SkyBackground(score: 50, animated: settings.value.animatedBackground))
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Reset all settings to their defaults?", isPresented: $confirmReset,
                                titleVisibility: .visible) {
                Button("Reset", role: .destructive) { settings.reset() }
            }
            .sheet(isPresented: $showAbout) { AboutScoreView() }
        }
        .tint(Theme.golden)
        .fontDesign(.rounded)
    }

    private func toggle(_ title: String, _ symbol: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: symbol)
        }
    }
}
