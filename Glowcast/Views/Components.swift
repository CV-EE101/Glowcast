import SwiftUI

struct ScoreRing: View {
    let score: Int?
    var lineWidth: CGFloat = 11
    var showsLabel = true

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: lineWidth)
            if let score {
                Circle()
                    .trim(from: 0, to: max(0.005, CGFloat(score) / 100))
                    .stroke(Theme.ringGradient(for: score),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: Theme.scoreColor(score).opacity(0.6), radius: 8)
            }
            if showsLabel {
                VStack(spacing: 0) {
                    Text(score.map { "\($0)" } ?? "–")
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("of 100")
                        .font(.caption2)
                        .opacity(0.6)
                }
            }
        }
        .animation(.spring(response: 0.7, dampingFraction: 0.85), value: score)
    }
}

struct FactorBar: View {
    let factor: GlowFactor

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: factor.symbol)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 20)
                Text(factor.name)
                Spacer()
                Text(factor.detail)
                    .opacity(0.7)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.footnote)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(Theme.scoreColor(Int(factor.value * 100)))
                        .frame(width: max(6, geo.size.width * CGFloat(factor.value)))
                }
            }
            .frame(height: 6)
        }
    }
}

/// One day in the horizontal date picker.
struct DayChip: View {
    let day: DayForecast
    let isSelected: Bool
    let format: TimeFormatting
    var showScores = true

    var body: some View {
        VStack(spacing: 6) {
            Text(day.offset == 0 ? "Today" : format.weekday(day.date))
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .opacity(0.75)
            Text(format.dayNumber(day.date))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            if showScores {
                HStack(spacing: 4) {
                    Capsule().fill(Theme.scoreColor(day.sunrise?.score)).frame(width: 12, height: 5)
                    Capsule().fill(Theme.scoreColor(day.sunset?.score)).frame(width: 12, height: 5)
                }
            }
        }
        .frame(width: 58)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(isSelected ? 0.22 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(isSelected ? 0.45 : (day.offset == 0 ? 0.3 : 0.08)), lineWidth: 1)
        )
        .opacity(day.offset < 0 && !isSelected ? 0.7 : 1)
        .scaleEffect(isSelected ? 1.0 : 0.96)
    }
}

struct DayStrip: View {
    let days: [DayForecast]
    @Binding var selected: Int
    let format: TimeFormatting
    var showScores = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(days) { day in
                        Button {
                            withAnimation(.easeInOut(duration: 0.35)) { selected = day.offset }
                        } label: {
                            DayChip(day: day, isSelected: day.offset == selected, format: format, showScores: showScores)
                        }
                        .buttonStyle(.plain)
                        .id(day.offset)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, newValue in
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(newValue, anchor: .center) }
            }
            .onChange(of: days.count) { _, _ in
                proxy.scrollTo(selected, anchor: .center)
            }
        }
    }
}

/// Sunrise or sunset quality card.
struct EventCard: View {
    let kind: EventKind
    let score: GlowScore?
    let light: DayLight
    let confidence: String
    let format: TimeFormatting
    let prefs: DisplaySettings
    var onDetails: () -> Void

    private var eventTime: Date? { kind == .sunrise ? light.sunrise : light.sunset }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(kind.title, systemImage: kind.symbol)
                    .font(.headline)
                    .symbolRenderingMode(.multicolor)
                Spacer()
                Text(format.time(eventTime))
                    .font(.headline)
                    .monospacedDigit()
            }

            if let score {
                HStack(alignment: .center, spacing: 18) {
                    ScoreRing(score: score.score)
                        .frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(score.quality.title)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.scoreColor(score.score))
                        if prefs.showQualityBlurb {
                            Text(score.quality.blurb)
                                .font(.subheadline)
                                .opacity(0.8)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if score.clearingBonus {
                            Label("Clearing storm bonus", systemImage: "cloud.sun.rain.fill")
                                .font(.caption)
                                .symbolRenderingMode(.multicolor)
                        }
                    }
                }

                if prefs.showDirection || (prefs.showPeakWindow && score.peakWindow != nil) {
                    HStack(spacing: 14) {
                        if prefs.showDirection {
                            Label {
                                Text("\(Geo.compassPoint(for: score.azimuth)) \(Int(score.azimuth.rounded()))°")
                            } icon: {
                                Image(systemName: "location.north.fill")
                                    .rotationEffect(.degrees(score.azimuth))
                            }
                        }
                        if prefs.showPeakWindow, let window = score.peakWindow {
                            Label(format.range(window.0, window.1), systemImage: "sparkles")
                        }
                    }
                    .font(.footnote)
                    .opacity(0.85)
                }

                let visibleFactors = score.factors.filter { prefs.showsFactor($0.id) }
                if prefs.showFactors && !visibleFactors.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(visibleFactors) { FactorBar(factor: $0) }
                    }
                }

                Button(action: onDetails) {
                    HStack {
                        if prefs.showConfidence {
                            Text(confidence)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        Spacer()
                        Text("Details")
                        Image(systemName: "chevron.right")
                    }
                    .font(.footnote.weight(.medium))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: light.isPolarNight ? "moon.stars.fill" : (light.isPolarDay ? "sun.max.fill" : "cloud.fill"))
                        .font(.title)
                    Text(light.isPolarNight ? "The sun doesn't rise today (polar night)."
                         : light.isPolarDay ? "The sun doesn't set today (midnight sun)."
                         : "No forecast data for this time.")
                        .font(.subheadline)
                        .opacity(0.8)
                }
            }
        }
        .glassCard()
    }
}
