import Foundation

enum EventKind: String, Hashable {
    case sunrise, sunset

    var title: String { self == .sunrise ? "Sunrise" : "Sunset" }
    var symbol: String { self == .sunrise ? "sunrise.fill" : "sunset.fill" }
}

enum GlowQuality: CaseIterable {
    case poor, fair, good, great, epic

    init(score: Int) {
        switch score {
        case ..<20: self = .poor
        case ..<40: self = .fair
        case ..<60: self = .good
        case ..<80: self = .great
        default: self = .epic
        }
    }

    var title: String {
        switch self {
        case .poor: return "Poor"
        case .fair: return "Fair"
        case .good: return "Good"
        case .great: return "Great"
        case .epic: return "Epic"
        }
    }

    var range: String {
        switch self {
        case .poor: return "0–19"
        case .fair: return "20–39"
        case .good: return "40–59"
        case .great: return "60–79"
        case .epic: return "80–100"
        }
    }

    var blurb: String {
        switch self {
        case .poor: return "Grey or blocked. Little colour expected."
        case .fair: return "Some soft colour, but nothing dramatic."
        case .good: return "Decent colour. Worth a look if you're nearby."
        case .great: return "Vivid colour likely. Worth heading out."
        case .epic: return "A potential showstopper. Don't miss it."
        }
    }
}

struct GlowFactor: Identifiable {
    let id: String
    let name: String
    let symbol: String
    /// 0 (hurts the show) ... 1 (ideal).
    let value: Double
    let detail: String
    let explanation: String
}

struct HorizonSample: Identifiable {
    var id: Double { distanceKm }
    let distanceKm: Double
    let lowCloud: Double?
    let midCloud: Double?
    let precipitation: Double?
}

struct EventConditions {
    let highCloud: Double?
    let midCloud: Double?
    let lowCloud: Double?
    let totalCloud: Double?
    let humidity: Double?
    let dewPoint: Double?
    let visibilityMeters: Double?
    let precipitation: Double?
    let precipitationProbability: Double?
    let recentPrecipitation: Double?
    let temperature: Double?
    let windSpeed: Double?
    let weatherCode: Int?
    let horizon: [HorizonSample]
}

struct GlowScore: Identifiable {
    var id: String { "\(kind.rawValue)-\(time.timeIntervalSince1970)" }
    let kind: EventKind
    let time: Date
    let azimuth: Double
    let score: Int
    let factors: [GlowFactor]
    let conditions: EventConditions
    let clearingBonus: Bool
    let peakWindow: (Date, Date)?

    var quality: GlowQuality { GlowQuality(score: score) }
}

/// The 0–100 sky-colour model.
///
/// A colourful sky needs three things at once:
///  1. A *canvas* — mid/high cloud overhead for the light to paint.
///  2. A *clear path* for the light — no thick low cloud toward the sun near the horizon,
///     otherwise the sun's rays never reach the canvas.
///  3. A *view* — little low cloud/fog overhead, clean air, and no rain.
/// Because they all have to line up, the components are multiplied rather than added.
enum GlowScorer {

    static func score(kind: EventKind,
                      time: Date,
                      azimuth: Double,
                      peakWindow: (Date, Date)?,
                      observer: HourlySeries,
                      horizon: [(distanceKm: Double, series: HourlySeries)]) -> GlowScore? {

        // Evaluate a little into the colour window: just before sunrise / just after sunset.
        let t = time.addingTimeInterval(kind == .sunrise ? -5 * 60 : 5 * 60)

        func pct(_ key: String) -> Double? { observer.value(key, at: t) }

        let high = pct("cloud_cover_high")
        let mid = pct("cloud_cover_mid")
        let low = pct("cloud_cover_low")
        guard high != nil || mid != nil || low != nil else { return nil }

        let conditions = EventConditions(
            highCloud: high,
            midCloud: mid,
            lowCloud: low,
            totalCloud: pct("cloud_cover"),
            humidity: pct("relative_humidity_2m"),
            dewPoint: pct("dew_point_2m"),
            visibilityMeters: pct("visibility"),
            precipitation: pct("precipitation"),
            precipitationProbability: pct("precipitation_probability"),
            recentPrecipitation: observer.sum("precipitation", from: t.addingTimeInterval(-4 * 3600),
                                              to: t.addingTimeInterval(-3600)),
            temperature: pct("temperature_2m"),
            windSpeed: pct("wind_speed_10m"),
            weatherCode: pct("weather_code").map { Int($0.rounded()) },
            horizon: horizon.map { h in
                HorizonSample(distanceKm: h.distanceKm,
                              lowCloud: h.series.value("cloud_cover_low", at: t),
                              midCloud: h.series.value("cloud_cover_mid", at: t),
                              precipitation: h.series.value("precipitation", at: t))
            }
        )

        let result = evaluate(conditions)
        return GlowScore(kind: kind, time: time, azimuth: azimuth, score: result.score,
                         factors: result.factors, conditions: conditions,
                         clearingBonus: result.clearing, peakWindow: peakWindow)
    }

    // MARK: - Model

    static func evaluate(_ c: EventConditions) -> (score: Int, factors: [GlowFactor], clearing: Bool) {
        let high = (c.highCloud ?? 0) / 100
        let mid = (c.midCloud ?? 0) / 100
        let low = (c.lowCloud ?? 0) / 100

        // 1. Canvas: combined coverage of the mid + high layers (mid counts slightly less,
        //    being thicker and darker). Best between ~35% and ~65%.
        let canvasCover = 1 - (1 - high) * (1 - 0.85 * mid)
        let canvas = interpolate(canvasCover, [(0, 0.2), (0.2, 0.6), (0.35, 1), (0.65, 1), (0.85, 0.7), (1, 0.45)])

        // 2. Horizon clearance: low cloud (and some mid cloud / rain) on the sun's side
        //    50–200 km away blocks light from reaching the canvas.
        var blockage = 0.0
        var weightUsed = 0.0
        for (i, sample) in c.horizon.enumerated() {
            guard let hl = sample.lowCloud else { continue }
            let w = i < Config.horizonSampleWeights.count ? Config.horizonSampleWeights[i] : 0.1
            var block = min(1, hl / 100 + 0.3 * (sample.midCloud ?? 0) / 100)
            if let p = sample.precipitation, p > 0.2 { block = max(block, 0.8) }
            blockage += w * block
            weightUsed += w
        }
        if weightUsed > 0 { blockage /= weightUsed } else { blockage = low }   // fall back to local low cloud
        let horizonClear = max(0.05, 1 - pow(blockage, 1.3))

        // 3. Local low cloud / fog: hides the canvas from you. Scattered low cloud is fine (it lights up too).
        let lowFactor = low <= 0.3 ? 1 : max(0.05, 1 - pow((low - 0.3) / 0.7, 1.5) * 0.95)

        // 4. Air clarity: long visibility and moderate humidity give saturated colour.
        let visScore: Double? = c.visibilityMeters.map {
            interpolate($0 / 1000, [(0, 0.1), (1, 0.25), (5, 0.55), (10, 0.75), (20, 0.9), (30, 1)])
        }
        let humScore: Double? = c.humidity.map {
            interpolate($0, [(0, 1), (60, 1), (80, 0.85), (90, 0.7), (100, 0.5)])
        }
        let clarity: Double
        switch (visScore, humScore) {
        case let (v?, h?): clarity = 0.6 * v + 0.4 * h
        case let (v?, nil): clarity = v
        case let (nil, h?): clarity = h
        default: clarity = 0.8
        }

        // 5. Rain at the moment of the event.
        let amountScore = interpolate(c.precipitation ?? 0, [(0, 1), (0.1, 0.85), (0.5, 0.55), (2, 0.25), (5, 0.1)])
        let probScore = 1 - 0.5 * ((c.precipitationProbability ?? 0) / 100)
        let rain = min(amountScore, probScore)

        var raw = (0.15 + 0.85 * canvas) * horizonClear * lowFactor * (0.55 + 0.45 * clarity) * rain

        // Bonus: a storm clearing just before the event often gives the most dramatic skies.
        let clearing = (c.recentPrecipitation ?? 0) >= 0.3 && (c.precipitation ?? 0) < 0.1 && horizonClear >= 0.6
        if clearing { raw += 0.08 }

        let score = Int((min(1, max(0, raw)) * 100).rounded())

        let horizonLowAvg = average(c.horizon.compactMap { $0.lowCloud })
        let factors = [
            GlowFactor(id: "canvas", name: "Cloud canvas", symbol: "cloud.sun.fill", value: canvas,
                       detail: "High \(fmtPct(c.highCloud)) · Mid \(fmtPct(c.midCloud))",
                       explanation: "Mid and high clouds catch the low sun and glow. Around 35–65% coverage is ideal; a clear sky is pretty but plain."),
            GlowFactor(id: "horizon", name: "Sun-side horizon", symbol: "sun.horizon.fill", value: horizonClear,
                       detail: horizonLowAvg.map { "Low cloud toward sun \(Int($0.rounded()))%" } ?? "No data",
                       explanation: "Low cloud 50–200 km toward the sun blocks its light before it can reach the clouds above you."),
            GlowFactor(id: "low", name: "Low cloud & fog", symbol: "cloud.fog.fill", value: lowFactor,
                       detail: "Overhead \(fmtPct(c.lowCloud))",
                       explanation: "Thick low cloud or fog overhead hides the show. A few scattered low clouds are fine."),
            GlowFactor(id: "clarity", name: "Air clarity", symbol: "eye.fill", value: clarity,
                       detail: clarityDetail(c),
                       explanation: "Clean, dry air with long visibility gives saturated colour; haze and mist mute it."),
            GlowFactor(id: "rain", name: "Rain", symbol: "cloud.rain.fill", value: rain,
                       detail: rainDetail(c),
                       explanation: "Rain at the moment of sunrise or sunset washes out colour. A shower that clears just before can be spectacular.")
        ]
        return (score, factors, clearing)
    }

    // MARK: - Helpers

    /// Piecewise-linear interpolation through (x, y) points sorted by x.
    static func interpolate(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for i in 1..<points.count {
            let (x1, y1) = points[i]
            let (x0, y0) = points[i - 1]
            if x <= x1 {
                let f = (x - x0) / (x1 - x0)
                return y0 + (y1 - y0) * f
            }
        }
        return last.1
    }

    private static func average(_ xs: [Double]) -> Double? {
        xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count)
    }

    private static func fmtPct(_ v: Double?) -> String {
        v.map { "\(Int($0.rounded()))%" } ?? "—"
    }

    private static func clarityDetail(_ c: EventConditions) -> String {
        var parts: [String] = []
        if let v = c.visibilityMeters {
            parts.append(v >= 10_000 ? "Vis \(Int((v / 1000).rounded())) km" : String(format: "Vis %.1f km", v / 1000))
        }
        if let h = c.humidity { parts.append("Humidity \(Int(h.rounded()))%") }
        return parts.isEmpty ? "No data" : parts.joined(separator: " · ")
    }

    private static func rainDetail(_ c: EventConditions) -> String {
        var parts: [String] = []
        if let p = c.precipitation { parts.append(p < 0.05 ? "Dry" : String(format: "%.1f mm/h", p)) }
        if let pp = c.precipitationProbability { parts.append("\(Int(pp.rounded()))% chance") }
        return parts.isEmpty ? "No data" : parts.joined(separator: " · ")
    }
}

/// WMO weather-code descriptions used by Open-Meteo.
enum WeatherCode {
    static func describe(_ code: Int?) -> (text: String, symbol: String) {
        guard let code else { return ("Unknown", "questionmark.circle") }
        switch code {
        case 0: return ("Clear", "sun.max.fill")
        case 1: return ("Mainly clear", "sun.min.fill")
        case 2: return ("Partly cloudy", "cloud.sun.fill")
        case 3: return ("Overcast", "cloud.fill")
        case 45, 48: return ("Fog", "cloud.fog.fill")
        case 51, 53, 55: return ("Drizzle", "cloud.drizzle.fill")
        case 56, 57: return ("Freezing drizzle", "cloud.sleet.fill")
        case 61, 63, 65: return ("Rain", "cloud.rain.fill")
        case 66, 67: return ("Freezing rain", "cloud.sleet.fill")
        case 71, 73, 75, 77: return ("Snow", "cloud.snow.fill")
        case 80, 81, 82: return ("Showers", "cloud.heavyrain.fill")
        case 85, 86: return ("Snow showers", "cloud.snow.fill")
        case 95: return ("Thunderstorm", "cloud.bolt.rain.fill")
        case 96, 99: return ("Thunderstorm, hail", "cloud.bolt.rain.fill")
        default: return ("Code \(code)", "cloud.fill")
        }
    }
}
