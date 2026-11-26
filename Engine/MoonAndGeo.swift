import Foundation

struct MoonPhase {
    /// 0 = new, 0.25 = first quarter, 0.5 = full, 0.75 = last quarter.
    let cycle: Double
    /// Fraction of the disc that is lit, 0...1.
    let illumination: Double

    var name: String {
        switch cycle {
        case ..<0.033, 0.967...: return "New Moon"
        case ..<0.216: return "Waxing Crescent"
        case ..<0.283: return "First Quarter"
        case ..<0.466: return "Waxing Gibbous"
        case ..<0.533: return "Full Moon"
        case ..<0.716: return "Waning Gibbous"
        case ..<0.783: return "Last Quarter"
        default: return "Waning Crescent"
        }
    }

    var symbol: String {
        switch cycle {
        case ..<0.033, 0.967...: return "moonphase.new.moon"
        case ..<0.216: return "moonphase.waxing.crescent"
        case ..<0.283: return "moonphase.first.quarter"
        case ..<0.466: return "moonphase.waxing.gibbous"
        case ..<0.533: return "moonphase.full.moon"
        case ..<0.716: return "moonphase.waning.gibbous"
        case ..<0.783: return "moonphase.last.quarter"
        default: return "moonphase.waning.crescent"
        }
    }
}

enum MoonCalculator {
    private static let synodicMonth = 29.530588853
    /// Reference new moon: 2000-01-06 18:14 UTC.
    private static let referenceNewMoon = Date(timeIntervalSince1970: 947_182_440)

    static func phase(at date: Date) -> MoonPhase {
        let days = date.timeIntervalSince(referenceNewMoon) / 86400
        var age = days.truncatingRemainder(dividingBy: synodicMonth)
        if age < 0 { age += synodicMonth }
        let cycle = age / synodicMonth
        let illumination = (1 - cos(2 * .pi * cycle)) / 2
        return MoonPhase(cycle: cycle, illumination: illumination)
    }
}

enum Geo {
    /// Point reached travelling `distanceKm` from a start point along `bearing` (degrees from north).
    static func destination(latitude: Double, longitude: Double,
                            bearing: Double, distanceKm: Double) -> (latitude: Double, longitude: Double) {
        let earthRadius = 6371.0
        let delta = distanceKm / earthRadius
        let theta = bearing * .pi / 180
        let phi1 = latitude * .pi / 180
        let lambda1 = longitude * .pi / 180

        let phi2 = asin(sin(phi1) * cos(delta) + cos(phi1) * sin(delta) * cos(theta))
        let lambda2 = lambda1 + atan2(sin(theta) * sin(delta) * cos(phi1),
                                      cos(delta) - sin(phi1) * sin(phi2))
        var lon = lambda2 * 180 / .pi
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        return (phi2 * 180 / .pi, lon)
    }

    static func compassPoint(for bearing: Double) -> String {
        let points = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
                      "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        var b = bearing.truncatingRemainder(dividingBy: 360)
        if b < 0 { b += 360 }
        return points[Int((b / 22.5).rounded()) % 16]
    }
}
