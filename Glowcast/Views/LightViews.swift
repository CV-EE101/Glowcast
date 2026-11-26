import SwiftUI

/// The sun's path across the day, over bands colored by light phase.
struct SunPathChart: View {
    let light: DayLight
    let isToday: Bool

    var body: some View {
        VStack(spacing: 6) {
            Canvas { ctx, size in
                let samples = light.altitudeSamples
                guard samples.count > 1 else { return }
                let minAlt = -24.0
                let maxAlt = max(20.0, (samples.max() ?? 20) + 8)
                let w = size.width
                let h = size.height
                let n = samples.count
                func x(_ i: Double) -> CGFloat { CGFloat(i / Double(n - 1)) * w }
                func y(_ alt: Double) -> CGFloat {
                    let clamped = max(minAlt, min(maxAlt, alt))
                    return h * CGFloat(1 - (clamped - minAlt) / (maxAlt - minAlt))
                }

                // Phase bands
                let bandWidth = w / CGFloat(n - 1) + 1
                for (i, alt) in samples.enumerated() {
                    let rect = CGRect(x: x(Double(i)) - bandWidth / 2, y: 0, width: bandWidth, height: h)
                    ctx.fill(Path(rect), with: .color(Theme.skyColor(altitude: alt).opacity(0.85)))
                }
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                         with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.35)]),
                                               startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))

                // Horizon
                let horizonY = y(0)
                var horizon = Path()
                horizon.move(to: CGPoint(x: 0, y: horizonY))
                horizon.addLine(to: CGPoint(x: w, y: horizonY))
                ctx.stroke(horizon, with: .color(.white.opacity(0.45)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // Sun path
                var curve = Path()
                for (i, alt) in samples.enumerated() {
                    let p = CGPoint(x: x(Double(i)), y: y(alt))
                    if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
                }
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizonY)))
                    layer.stroke(curve, with: .color(.white.opacity(0.95)), lineWidth: 2.5)
                }
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: 0, y: horizonY, width: w, height: h - horizonY)))
                    layer.stroke(curve, with: .color(.white.opacity(0.35)),
                                 style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }

                // Where the sun is right now
                if isToday {
                    let now = Date()
                    let fraction = now.timeIntervalSince(light.dayStart) / 86400
                    if fraction >= 0 && fraction <= 1 {
                        let alt = SolarCalculator.altitude(at: now, latitude: light.latitude, longitude: light.longitude)
                        let p = CGPoint(x: CGFloat(fraction) * w, y: y(alt))
                        let glow = Path(ellipseIn: CGRect(x: p.x - 12, y: p.y - 12, width: 24, height: 24))
                        ctx.fill(glow, with: .color(Theme.golden.opacity(0.35)))
                        let dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
                        ctx.fill(dot, with: .color(alt > 0 ? Theme.golden : .white.opacity(0.8)))
                    }
                }
            }
            .frame(height: 130)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            HStack {
                ForEach(["00", "06", "12", "18", "24"], id: \.self) { label in
                    Text(label)
                    if label != "24" { Spacer() }
                }
            }
            .font(.caption2.monospacedDigit())
            .opacity(0.55)
        }
    }
}

struct PhaseRow: View {
    let color: Color
    let title: String
    let subtitle: String
    let value: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
                .shadow(color: color.opacity(0.8), radius: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(subtitle).font(.caption).opacity(0.6)
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

struct LightCard: View {
    let day: DayForecast
    let format: TimeFormatting
    let prefs: DisplaySettings

    private var light: DayLight { day.light }

    private struct Row: Identifiable {
        let id: String
        let color: Color
        let title: String
        let subtitle: String
        let value: String
    }

    var body: some View {
        let allSections: [(title: String, rows: [Row])] = [
            (title: "Morning", rows: morningRows),
            (title: "Midday", rows: middayRows),
            (title: "Evening", rows: eveningRows)
        ]
        let sections = allSections.filter { !$0.rows.isEmpty }

        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Light", systemImage: "sun.horizon.fill")
                    .font(.headline)
                    .symbolRenderingMode(.multicolor)
                Spacer()
                if let length = light.dayLength {
                    Text("\(TimeFormatting.duration(length)) of daylight")
                        .font(.footnote)
                        .opacity(0.75)
                }
            }

            if prefs.showSunPath {
                SunPathChart(light: light, isToday: day.offset == 0)
            }

            ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                if index > 0 {
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(section.title.uppercased())
                        .font(.caption.weight(.semibold))
                        .tracking(1.2)
                        .opacity(0.55)
                    ForEach(section.rows) { row in
                        PhaseRow(color: row.color, title: row.title, subtitle: row.subtitle, value: row.value)
                    }
                }
            }
        }
        .glassCard()
    }

    // MARK: Rows

    private var morningRows: [Row] {
        var rows: [Row] = []
        if prefs.showAstronomical {
            rows.append(Row(id: "m-astro", color: Theme.skyColor(altitude: -15), title: "Astronomical twilight",
                            subtitle: "Night fades, faintest stars disappear",
                            value: format.range(light.astronomicalDawn, light.nauticalDawn)))
        }
        if prefs.showNautical {
            rows.append(Row(id: "m-naut", color: Theme.skyColor(altitude: -9), title: "Nautical twilight",
                            subtitle: "Horizon becomes visible",
                            value: format.range(light.nauticalDawn, light.firstLight)))
        }
        if prefs.showFirstLastLight {
            rows.append(Row(id: "m-first", color: Theme.blue, title: "First light · break of dawn",
                            subtitle: "Civil dawn: enough light to see outdoors",
                            value: format.time(light.firstLight)))
        }
        if prefs.showBlueHour {
            rows.append(Row(id: "m-blue", color: Theme.blue, title: "Blue hour",
                            subtitle: "Deep blue, soft and even light",
                            value: format.range(light.firstLight, light.morningBlueEnd)))
        }
        if prefs.showSunriseSunsetRows {
            rows.append(Row(id: "m-rise", color: Theme.rose, title: "Sunrise",
                            subtitle: light.sunriseAzimuth.map { "Rises in the \(Geo.compassPoint(for: $0)) · \(Int($0.rounded()))°" } ?? "No sunrise today",
                            value: format.time(light.sunrise)))
        }
        if prefs.showGoldenHour {
            rows.append(Row(id: "m-gold", color: Theme.golden, title: "Golden hour",
                            subtitle: "Warm, low, directional light",
                            value: goldenMorning))
        }
        return rows
    }

    private var middayRows: [Row] {
        var rows: [Row] = []
        if prefs.showSolarNoon {
            rows.append(Row(id: "noon", color: Theme.skyColor(altitude: 30), title: "Solar noon",
                            subtitle: String(format: "Sun at its highest · %.1f°", light.noonAltitude),
                            value: format.time(light.solarNoon)))
        }
        if prefs.showDaylight {
            rows.append(Row(id: "daylight", color: Theme.skyColor(altitude: 30), title: "Daylight",
                            subtitle: day.dayLengthChange.map { "\(TimeFormatting.shortDelta($0)) vs the day before" } ?? "Sunrise to sunset",
                            value: light.dayLength.map { TimeFormatting.duration($0) } ?? "—"))
        }
        return rows
    }

    private var eveningRows: [Row] {
        var rows: [Row] = []
        if prefs.showGoldenHour {
            rows.append(Row(id: "e-gold", color: Theme.golden, title: "Golden hour",
                            subtitle: "Warm, low, directional light",
                            value: goldenEvening))
        }
        if prefs.showSunriseSunsetRows {
            rows.append(Row(id: "e-set", color: Theme.rose, title: "Sunset",
                            subtitle: light.sunsetAzimuth.map { "Sets in the \(Geo.compassPoint(for: $0)) · \(Int($0.rounded()))°" } ?? "No sunset today",
                            value: format.time(light.sunset)))
        }
        if prefs.showBlueHour {
            rows.append(Row(id: "e-blue", color: Theme.blue, title: "Blue hour",
                            subtitle: "Afterglow fades to deep blue",
                            value: format.range(light.eveningBlueStart, light.lastLight)))
        }
        if prefs.showFirstLastLight {
            rows.append(Row(id: "e-last", color: Theme.blue, title: "Last light",
                            subtitle: "Civil dusk: end of usable light",
                            value: format.time(light.lastLight)))
        }
        if prefs.showNautical {
            rows.append(Row(id: "e-naut", color: Theme.skyColor(altitude: -9), title: "Nautical twilight",
                            subtitle: "Horizon disappears",
                            value: format.range(light.lastLight, light.nauticalDusk)))
        }
        if prefs.showAstronomical {
            rows.append(Row(id: "e-astro", color: Theme.skyColor(altitude: -15), title: "Astronomical twilight",
                            subtitle: "Then full darkness",
                            value: format.range(light.nauticalDusk, light.astronomicalDusk)))
        }
        return rows
    }

    /// Golden hour runs from -4° to +6°. If the sun never climbs above 6°, it lasts all day.
    private var goldenMorning: String {
        if light.morningBlueEnd == nil && light.morningGoldenEnd == nil { return "—" }
        if light.morningGoldenEnd == nil { return "\(format.time(light.morningBlueEnd)) – all day" }
        return format.range(light.morningBlueEnd, light.morningGoldenEnd)
    }

    private var goldenEvening: String {
        if light.eveningGoldenStart == nil && light.eveningBlueStart == nil { return "—" }
        if light.eveningGoldenStart == nil { return "all day – \(format.time(light.eveningBlueStart))" }
        return format.range(light.eveningGoldenStart, light.eveningBlueStart)
    }
}

struct MoonCard: View {
    let moon: MoonPhase

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: moon.symbol)
                .font(.system(size: 38))
                .symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 3) {
                Text(moon.name).font(.headline)
                Text("\(Int((moon.illumination * 100).rounded()))% illuminated")
                    .font(.subheadline)
                    .opacity(0.7)
            }
            Spacer()
        }
        .glassCard()
    }
}
