import SwiftUI

/// Full breakdown of one sunrise/sunset forecast.
struct EventDetailView: View {
    let score: GlowScore
    let format: TimeFormatting
    @Environment(\.dismiss) private var dismiss

    private var c: EventConditions { score.conditions }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 10) {
                        ScoreRing(score: score.score, lineWidth: 13)
                            .frame(width: 150, height: 150)
                        Text(score.quality.title)
                            .font(.title.weight(.semibold))
                            .foregroundStyle(Theme.scoreColor(score.score))
                        Text("\(score.kind.title) at \(format.time(score.time))")
                            .font(.subheadline)
                            .opacity(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 16) {
                        Text("What's driving the score").font(.headline)
                        ForEach(score.factors) { factor in
                            VStack(alignment: .leading, spacing: 6) {
                                FactorBar(factor: factor)
                                Text(factor.explanation)
                                    .font(.caption)
                                    .opacity(0.6)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .glassCard()

                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Toward the sun").font(.headline)
                            Spacer()
                            Text("\(Geo.compassPoint(for: score.azimuth)) \(Int(score.azimuth.rounded()))°")
                                .font(.subheadline)
                                .opacity(0.7)
                        }
                        Text("Low cloud along the line toward the \(score.kind == .sunrise ? "rising" : "setting") sun. Clear is best: it lets the light reach the clouds above you.")
                            .font(.caption)
                            .opacity(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(alignment: .bottom, spacing: 14) {
                            ForEach(c.horizon) { sample in
                                VStack(spacing: 6) {
                                    let low = sample.lowCloud ?? 0
                                    ZStack(alignment: .bottom) {
                                        RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08))
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Theme.scoreColor(Int((100 - low).rounded())))
                                            .frame(height: CGFloat(max(4, 70 * low / 100)))
                                    }
                                    .frame(height: 70)
                                    Text(sample.lowCloud.map { "\(Int($0.rounded()))%" } ?? "—")
                                        .font(.subheadline.monospacedDigit())
                                    Text("\(Int(sample.distanceKm)) km")
                                        .font(.caption2)
                                        .opacity(0.6)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .glassCard()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Conditions at your location").font(.headline)
                        let weather = WeatherCode.describe(c.weatherCode)
                        row(weather.symbol, "Sky", weather.text)
                        row("cloud.fill", "High cloud (8 km+)", pct(c.highCloud))
                        row("cloud.fill", "Mid cloud (3–8 km)", pct(c.midCloud))
                        row("cloud.fog.fill", "Low cloud & fog (< 3 km)", pct(c.lowCloud))
                        row("cloud", "Total cloud", pct(c.totalCloud))
                        row("humidity.fill", "Humidity", pct(c.humidity))
                        row("eye.fill", "Visibility", c.visibilityMeters.map { visibility($0) } ?? "—")
                        row("cloud.rain.fill", "Rain", c.precipitation.map { String(format: "%.1f mm", $0) } ?? "—")
                        row("umbrella.fill", "Chance of rain", pct(c.precipitationProbability))
                        row("thermometer.medium", "Temperature", c.temperature.map { temperature($0) } ?? "—")
                        row("wind", "Wind", c.windSpeed.map { wind($0) } ?? "—")
                    }
                    .glassCard()
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(SkyBackground(score: score.score))
            .navigationTitle(score.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .foregroundStyle(.white)
        .fontDesign(.rounded)
    }

    private func row(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24)
            Text(title)
            Spacer()
            Text(value).monospacedDigit().opacity(0.85)
        }
        .font(.subheadline)
    }

    private func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "—" }

    private func visibility(_ meters: Double) -> String {
        Measurement(value: meters / 1000, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    private func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    private func wind(_ kmh: Double) -> String {
        Measurement(value: kmh, unit: UnitSpeed.kilometersPerHour)
            .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}

/// Explains how the 0–100 score works.
struct AboutScoreView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("How the Glow Score works").font(.title2.weight(.semibold))
                        Text("Every sunrise and sunset gets a score from 0 to 100 for how much colour the sky is likely to show. A great sky needs three things at once, so the parts are multiplied together. One bad ingredient, like a wall of low cloud toward the sun, sinks the whole score.")
                            .font(.subheadline).opacity(0.8)
                    }
                    .glassCard()

                    VStack(alignment: .leading, spacing: 14) {
                        item("cloud.sun.fill", "A canvas", "Mid and high clouds overhead (3 km and up) catch the light and glow pink and orange. Around 35–65% cover is ideal. A clear sky scores about 30: pleasant, but plain.")
                        item("sun.horizon.fill", "A clear path for the light", "The app checks low cloud at 50, 120 and 200 km along the sun's bearing. If that horizon is blocked, the light never reaches the clouds above you.")
                        item("eye.fill", "A clear view", "Fog or thick low cloud overhead hides everything. Haze, mist and very humid air mute the colour; long visibility saturates it.")
                        item("cloud.rain.fill", "No rain, ideally a clearing", "Rain at the moment of the event washes the sky out. A shower that clears in the hours before adds a bonus, because those skies are often the most dramatic.")
                    }
                    .glassCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Score bands").font(.headline)
                        ForEach(GlowQuality.allCases, id: \.self) { q in
                            HStack {
                                Circle().fill(Theme.scoreColor(bandMid(q))).frame(width: 10, height: 10)
                                Text(q.title).frame(width: 60, alignment: .leading)
                                Text(q.range).monospacedDigit().opacity(0.6).frame(width: 60, alignment: .leading)
                                Text(q.blurb).font(.caption).opacity(0.75)
                            }
                            .font(.subheadline)
                        }
                    }
                    .glassCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Light phases").font(.headline)
                        Text("Times come from the sun's angle below or above the horizon: astronomical twilight −18°, nautical −12°, first/last light (civil) −6°, blue hour −6° to −4°, golden hour −4° to +6°, sunrise and sunset −0.833°.")
                            .font(.subheadline).opacity(0.8)
                        Text("Past days use the archived forecast for that day. Accuracy drops after about 3 days ahead, and anything beyond 7 days is a rough guide.")
                            .font(.subheadline).opacity(0.8)
                    }
                    .glassCard()

                    Link(destination: URL(string: "https://open-meteo.com/")!) {
                        Label("Weather data by Open-Meteo.com (CC BY 4.0)", systemImage: "link")
                            .font(.footnote)
                    }
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(SkyBackground(score: 60))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .foregroundStyle(.white)
        .fontDesign(.rounded)
    }

    private func bandMid(_ q: GlowQuality) -> Int {
        switch q {
        case .poor: return 10
        case .fair: return 30
        case .good: return 50
        case .great: return 70
        case .epic: return 90
        }
    }

    private func item(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .symbolRenderingMode(.multicolor)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).opacity(0.75)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
