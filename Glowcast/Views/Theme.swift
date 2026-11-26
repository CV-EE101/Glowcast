import SwiftUI

/// Simple RGB color that can be blended.
struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    func mix(_ other: RGB, _ t: Double) -> RGB {
        let t = max(0, min(1, t))
        return RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    var color: Color { Color(red: r, green: g, blue: b) }
}

enum Theme {
    /// Color for a 0–100 glow score: cool slate → lilac → peach → coral → rose.
    static func scoreColor(_ score: Int?) -> Color {
        guard let score else { return .white.opacity(0.25) }
        return scoreRGB(Double(score)).color
    }

    static func scoreRGB(_ s: Double) -> RGB {
        let stops: [(Double, RGB)] = [
            (0, RGB(0x6F7F99)),
            (25, RGB(0x9E92C9)),
            (50, RGB(0xF2B48C)),
            (72, RGB(0xF4876A)),
            (100, RGB(0xF0567A))
        ]
        if s <= stops[0].0 { return stops[0].1 }
        for i in 1..<stops.count where s <= stops[i].0 {
            let (x0, c0) = stops[i - 1]
            let (x1, c1) = stops[i]
            return c0.mix(c1, (s - x0) / (x1 - x0))
        }
        return stops[stops.count - 1].1
    }

    static func ringGradient(for score: Int) -> AngularGradient {
        let end = Double(score)
        let colors = stride(from: 0.0, through: max(end, 1), by: max(end, 1) / 6).map { scoreRGB($0).color }
        return AngularGradient(colors: colors, center: .center,
                               startAngle: .degrees(0), endAngle: .degrees(360 * max(end, 1) / 100))
    }

    /// Color of the sky at a given sun altitude, for the daylight timeline.
    static func skyColor(altitude a: Double) -> Color {
        switch a {
        case ..<SunAngle.astronomical: return Color(red: 0.04, green: 0.06, blue: 0.15)
        case ..<SunAngle.nautical: return Color(red: 0.09, green: 0.12, blue: 0.27)
        case ..<SunAngle.civil: return Color(red: 0.15, green: 0.21, blue: 0.43)
        case ..<SunAngle.blueHourGolden: return Color(red: 0.25, green: 0.37, blue: 0.68)
        case ..<SunAngle.horizon: return Color(red: 0.91, green: 0.55, blue: 0.52)
        case ..<SunAngle.goldenHourTop: return Color(red: 0.97, green: 0.72, blue: 0.43)
        default: return Color(red: 0.56, green: 0.77, blue: 0.91)
        }
    }

    static let golden = Color(red: 0.97, green: 0.72, blue: 0.43)
    static let blue = Color(red: 0.36, green: 0.50, blue: 0.86)
    static let rose = Color(red: 0.93, green: 0.55, blue: 0.55)
    static let twilight = Color(red: 0.30, green: 0.36, blue: 0.62)
    static let deep = Color(red: 0.16, green: 0.20, blue: 0.42)
}

/// Soft frosted card used throughout the app.
struct GlassCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
    }
}

extension View {
    func glassCard() -> some View { modifier(GlassCard()) }
}

/// Slowly drifting, softly glowing sky gradient. Warmer when the forecast is better.
struct SkyBackground: View {
    var score: Int
    var animated: Bool = true

    private var bucket: Int { (score / 10) * 10 }

    var body: some View {
        let s = Double(bucket) / 100
        let palette = SkyPalette(
            top: RGB(0x0E1230).mix(RGB(0x1A1440), s),
            middle: RGB(0x2C3560).mix(RGB(0x6B3A73), s),
            bottom: RGB(0x5D6A8C).mix(RGB(0xE48A6A), s),
            glow: RGB(0x8C9BD0).mix(RGB(0xF7B27A), s),
            accent: RGB(0x6A7BC4).mix(RGB(0xE06A8C), s)
        )

        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                    SkyLayers(palette: palette, t: context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                SkyLayers(palette: palette, t: 0)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1.6), value: bucket)
    }
}

private struct SkyPalette {
    let top: RGB
    let middle: RGB
    let bottom: RGB
    let glow: RGB
    let accent: RGB
}

private struct SkyLayers: View {
    let palette: SkyPalette
    let t: Double

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [palette.top.color, palette.middle.color, palette.bottom.color],
                               startPoint: .top, endPoint: .bottom)
                Circle()
                    .fill(palette.glow.color.opacity(0.55))
                    .frame(width: geo.size.width * 1.2)
                    .blur(radius: 90)
                    .offset(x: CGFloat(sin(t / 9) * 50), y: geo.size.height * 0.42 + CGFloat(cos(t / 11) * 25))
                Circle()
                    .fill(palette.accent.color.opacity(0.35))
                    .frame(width: geo.size.width * 0.9)
                    .blur(radius: 80)
                    .offset(x: CGFloat(cos(t / 13) * 70 - 60), y: -geo.size.height * 0.15 + CGFloat(sin(t / 7) * 20))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// MARK: - Formatting helpers

struct TimeFormatting {
    let timeZone: TimeZone
    var clock: ClockStyle = .auto

    func time(_ date: Date?) -> String {
        guard let date else { return "—" }
        switch clock {
        case .auto:
            return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
        case .twelveHour:
            return formatter("h:mm a", posix: false).string(from: date)
        case .twentyFourHour:
            return formatter("HH:mm", posix: true).string(from: date)
        }
    }

    private func formatter(_ pattern: String, posix: Bool) -> DateFormatter {
        let f = DateFormatter()
        f.locale = posix ? Locale(identifier: "en_US_POSIX") : Locale.current
        f.timeZone = timeZone
        f.dateFormat = pattern
        return f
    }

    func range(_ a: Date?, _ b: Date?) -> String {
        if a == nil && b == nil { return "—" }
        return "\(time(a)) – \(time(b))"
    }

    func weekday(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.abbreviated))
    }

    func dayNumber(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: timeZone).day())
    }

    func fullDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.wide).day().month(.wide))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(abs(seconds).rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        return "\(h)h \(String(format: "%02d", m))m"
    }

    static func shortDelta(_ seconds: TimeInterval) -> String {
        let total = Int(abs(seconds).rounded())
        let sign = seconds >= 0 ? "+" : "−"
        let m = total / 60
        let s = total % 60
        return m > 0 ? "\(sign)\(m)m \(s)s" : "\(sign)\(s)s"
    }

    static func relativeDay(_ offset: Int) -> String {
        switch offset {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case let n where n > 1: return "In \(n) days"
        default: return "\(-offset) days ago"
        }
    }
}
