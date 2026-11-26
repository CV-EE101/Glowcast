import Foundation

/// Position of the sun in the sky (geometric, no refraction).
struct SunPosition {
    /// Degrees above the horizon (negative = below).
    let altitude: Double
    /// Degrees clockwise from true north.
    let azimuth: Double
    /// Degrees; 0 at solar noon, negative in the morning.
    let hourAngle: Double
}

/// Sun-altitude thresholds that define every light phase of the day.
enum SunAngle {
    static let astronomical = -18.0
    static let nautical = -12.0
    static let civil = -6.0          // first light / last light
    static let blueHourGolden = -4.0 // blue hour ends, golden hour begins
    static let horizon = -0.833      // sunrise / sunset (includes refraction + sun's radius)
    static let goldenHourTop = 6.0   // golden hour ends
}

/// NOAA solar-position algorithm (accurate to ~1 minute for sunrise/sunset times).
enum SolarCalculator {
    @inline(__always) private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    @inline(__always) private static func deg(_ r: Double) -> Double { r * 180 / .pi }

    static func position(at date: Date, latitude: Double, longitude: Double) -> SunPosition {
        let unix = date.timeIntervalSince1970
        let jd = unix / 86400.0 + 2440587.5
        let t = (jd - 2451545.0) / 36525.0

        var l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        if l0 < 0 { l0 += 360 }
        let m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let c = sin(rad(m)) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(rad(2 * m)) * (0.019993 - 0.000101 * t)
            + sin(rad(3 * m)) * 0.000289
        let trueLong = l0 + c
        let omega = 125.04 - 1934.136 * t
        let appLong = trueLong - 0.00569 - 0.00478 * sin(rad(omega))
        let meanObliq = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let obliq = meanObliq + 0.00256 * cos(rad(omega))
        let decl = asin(sin(rad(obliq)) * sin(rad(appLong)))

        let y = pow(tan(rad(obliq / 2)), 2)
        let eqTimeMinutes = 4 * deg(
            y * sin(2 * rad(l0))
            - 2 * e * sin(rad(m))
            + 4 * e * y * sin(rad(m)) * cos(2 * rad(l0))
            - 0.5 * y * y * sin(4 * rad(l0))
            - 1.25 * e * e * sin(2 * rad(m))
        )

        var secondsIntoDay = unix.truncatingRemainder(dividingBy: 86400)
        if secondsIntoDay < 0 { secondsIntoDay += 86400 }
        var trueSolarMinutes = (secondsIntoDay / 60 + eqTimeMinutes + 4 * longitude)
            .truncatingRemainder(dividingBy: 1440)
        if trueSolarMinutes < 0 { trueSolarMinutes += 1440 }
        let hourAngle = trueSolarMinutes / 4 - 180

        let lat = rad(latitude)
        let ha = rad(hourAngle)
        let cosZenith = max(-1, min(1, sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(ha)))
        let altitude = 90 - deg(acos(cosZenith))

        var azimuth = deg(atan2(sin(ha), cos(ha) * sin(lat) - tan(decl) * cos(lat))) + 180
        azimuth = azimuth.truncatingRemainder(dividingBy: 360)
        if azimuth < 0 { azimuth += 360 }

        return SunPosition(altitude: altitude, azimuth: azimuth, hourAngle: hourAngle)
    }

    static func altitude(at date: Date, latitude: Double, longitude: Double) -> Double {
        position(at: date, latitude: latitude, longitude: longitude).altitude
    }

    /// The moment the sun is highest, nearest to `approx`.
    static func solarNoon(near approx: Date, latitude: Double, longitude: Double) -> Date {
        var t = approx
        for _ in 0..<4 {
            let ha = position(at: t, latitude: latitude, longitude: longitude).hourAngle
            t = t.addingTimeInterval(-ha / 15.0 * 3600.0)
        }
        return t
    }

    /// First time in [start, end] the sun crosses `threshold` going up (rising) or down (setting).
    static func crossing(of threshold: Double, rising: Bool, from start: Date, to end: Date,
                         latitude: Double, longitude: Double) -> Date? {
        let step: TimeInterval = 600
        func f(_ d: Date) -> Double { altitude(at: d, latitude: latitude, longitude: longitude) - threshold }

        var t0 = start
        var f0 = f(t0)
        while t0 < end {
            let t1 = min(t0.addingTimeInterval(step), end)
            let f1 = f(t1)
            let crossed = rising ? (f0 < 0 && f1 >= 0) : (f0 > 0 && f1 <= 0)
            if crossed {
                var a = t0, b = t1, fa = f0
                for _ in 0..<18 {
                    let mid = a.addingTimeInterval(b.timeIntervalSince(a) / 2)
                    let fm = f(mid)
                    if (fa < 0) == (fm < 0) { a = mid; fa = fm } else { b = mid }
                }
                return a.addingTimeInterval(b.timeIntervalSince(a) / 2)
            }
            t0 = t1
            f0 = f1
        }
        return nil
    }
}

/// Every light phase for one local calendar day.
struct DayLight {
    let dayStart: Date
    let latitude: Double
    let longitude: Double

    let astronomicalDawn: Date?
    let nauticalDawn: Date?
    let firstLight: Date?          // civil dawn — "break of dawn"
    let morningBlueEnd: Date?      // sun reaches -4°, golden hour starts
    let sunrise: Date?
    let morningGoldenEnd: Date?    // sun reaches +6°

    let solarNoon: Date
    let noonAltitude: Double

    let eveningGoldenStart: Date?  // sun drops to +6°
    let sunset: Date?
    let eveningBlueStart: Date?    // sun drops to -4°, golden hour ends
    let lastLight: Date?           // civil dusk
    let nauticalDusk: Date?
    let astronomicalDusk: Date?

    let sunriseAzimuth: Double?
    let sunsetAzimuth: Double?

    /// Sun altitude every 10 minutes from local midnight to midnight (145 samples).
    let altitudeSamples: [Double]

    var dayLength: TimeInterval? {
        if let r = sunrise, let s = sunset { return s.timeIntervalSince(r) }
        return noonAltitude > SunAngle.horizon ? 86400 : 0
    }

    var isPolarDay: Bool { sunrise == nil && sunset == nil && noonAltitude > SunAngle.horizon }
    var isPolarNight: Bool { sunrise == nil && sunset == nil && noonAltitude <= SunAngle.horizon }

    /// Best window for colour in the sky around sunrise (pre-glow through the first minutes of sun).
    var sunrisePeakWindow: (Date, Date)? {
        guard let rise = sunrise else { return nil }
        let start = morningBlueEnd ?? rise.addingTimeInterval(-20 * 60)
        return (start, rise.addingTimeInterval(10 * 60))
    }

    /// Best window for colour around sunset (last minutes of sun through the afterglow).
    var sunsetPeakWindow: (Date, Date)? {
        guard let sunsetTime = sunset else { return nil }
        let end = eveningBlueStart ?? sunsetTime.addingTimeInterval(20 * 60)
        return (sunsetTime.addingTimeInterval(-10 * 60), end)
    }

    static func compute(dayStart: Date, latitude: Double, longitude: Double) -> DayLight {
        let noon = SolarCalculator.solarNoon(near: dayStart.addingTimeInterval(12 * 3600),
                                             latitude: latitude, longitude: longitude)
        return compute(solarNoon: noon, dayStart: dayStart, latitude: latitude, longitude: longitude)
    }

    /// Builds the phases around a given solar noon (used before the location's time zone is known).
    static func compute(solarNoon noon: Date, dayStart: Date, latitude: Double, longitude: Double) -> DayLight {
        let window: TimeInterval = 14 * 3600
        let morningStart = noon.addingTimeInterval(-window)
        let eveningEnd = noon.addingTimeInterval(window)

        func upAt(_ a: Double) -> Date? {
            SolarCalculator.crossing(of: a, rising: true, from: morningStart, to: noon,
                                     latitude: latitude, longitude: longitude)
        }
        func downAt(_ a: Double) -> Date? {
            SolarCalculator.crossing(of: a, rising: false, from: noon, to: eveningEnd,
                                     latitude: latitude, longitude: longitude)
        }

        let sunrise = upAt(SunAngle.horizon)
        let sunset = downAt(SunAngle.horizon)

        let samples = (0...144).map { i in
            SolarCalculator.altitude(at: dayStart.addingTimeInterval(Double(i) * 600),
                                     latitude: latitude, longitude: longitude)
        }

        return DayLight(
            dayStart: dayStart,
            latitude: latitude,
            longitude: longitude,
            astronomicalDawn: upAt(SunAngle.astronomical),
            nauticalDawn: upAt(SunAngle.nautical),
            firstLight: upAt(SunAngle.civil),
            morningBlueEnd: upAt(SunAngle.blueHourGolden),
            sunrise: sunrise,
            morningGoldenEnd: upAt(SunAngle.goldenHourTop),
            solarNoon: noon,
            noonAltitude: SolarCalculator.altitude(at: noon, latitude: latitude, longitude: longitude),
            eveningGoldenStart: downAt(SunAngle.goldenHourTop),
            sunset: sunset,
            eveningBlueStart: downAt(SunAngle.blueHourGolden),
            lastLight: downAt(SunAngle.civil),
            nauticalDusk: downAt(SunAngle.nautical),
            astronomicalDusk: downAt(SunAngle.astronomical),
            sunriseAzimuth: sunrise.map { SolarCalculator.position(at: $0, latitude: latitude, longitude: longitude).azimuth },
            sunsetAzimuth: sunset.map { SolarCalculator.position(at: $0, latitude: latitude, longitude: longitude).azimuth },
            altitudeSamples: samples
        )
    }
}
