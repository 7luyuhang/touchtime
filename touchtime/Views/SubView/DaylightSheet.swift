//
//  DaylightSheet.swift
//  touchtime
//
//  Created on 19/07/2026.
//

import SwiftUI
import Combine

struct DaylightSheet: View {
    let timeZoneIdentifier: String
    /// What the sun over the city is looked up by.
    let cityIdentifier: String
    let timeOffset: TimeInterval
    let dateFormat: DetailsDateFormat

    @Environment(\.dismiss) private var dismiss
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @State private var currentDate: Date = Date()
    @State private var currentDetent = Self.todayDetent
    /// Whether the line under the year tells of the shortest day rather than
    /// the longest. A tap on the line switches them.
    @State private var showsShortestDay = false

    /// Just tall enough for today's bar. Pulled up from there, the sheet opens
    /// up to the whole year.
    private static let todayHeight: CGFloat = 200
    private static let todayDetent = PresentationDetent.height(todayHeight)

    // Timer to keep the sun indicator and countdown live
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var adjustedDate: Date {
        currentDate.addingTimeInterval(timeOffset)
    }

    private var timeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? .current
    }

    /// The months of the year in the city: the current one by its today, the
    /// others by their middle day.
    private var months: [DaylightMonth] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.timeZone = timeZone
        let names = calendar.standaloneMonthSymbols
        let shortNames = calendar.shortStandaloneMonthSymbols
        let today = calendar.dateComponents([.year, .month], from: adjustedDate)

        return (1...12).map { month in
            let isCurrent = month == today.month
            let middle = DateComponents(year: today.year, month: month, day: 15, hour: 12)
            let date = isCurrent ? adjustedDate : calendar.date(from: middle) ?? adjustedDate
            return DaylightMonth(
                id: month,
                name: names[month - 1],
                shortName: shortNames[month - 1],
                date: date,
                daylight: daylightText(on: date),
                isCurrent: isCurrent
            )
        }
    }

    /// How long the sun is up, in whole minutes like the card the sheet opens
    /// from.
    private func daylightText(on date: Date) -> String {
        guard let coords = TimeZoneCoordinates.getCoordinate(for: cityIdentifier) else {
            return ""
        }
        let events = SolarCalculator.events(
            latitude: coords.latitude,
            longitude: coords.longitude,
            date: date,
            timeZone: timeZone
        )
        let minutes = (events.sunset.timeIntervalSince(events.sunrise) / 60).rounded(.down)
        return Self.formatCountdown(minutes * 60)
    }

    // Countdown to the next sunrise (day starts) or sunset (day ends)
    // in the city's timezone.
    private var countdownText: String? {
        guard let coords = TimeZoneCoordinates.getCoordinate(for: cityIdentifier) else {
            return nil
        }
        let now = adjustedDate
        let events = SolarCalculator.events(
            latitude: coords.latitude,
            longitude: coords.longitude,
            date: now,
            timeZone: timeZone
        )

        if now < events.sunrise {
            return String(format: String(localized: "Day starts in %@"), Self.formatCountdown(events.sunrise.timeIntervalSince(now)))
        }
        if now < events.sunset {
            return String(format: String(localized: "Day ends in %@"), Self.formatCountdown(events.sunset.timeIntervalSince(now)))
        }

        // After sunset: count down to tomorrow's sunrise.
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else {
            return nil
        }
        let tomorrowEvents = SolarCalculator.events(
            latitude: coords.latitude,
            longitude: coords.longitude,
            date: tomorrow,
            timeZone: timeZone
        )
        return String(format: String(localized: "Day starts in %@"), Self.formatCountdown(tomorrowEvents.sunrise.timeIntervalSince(now)))
    }

    /// The longest day of the city's year, or its shortest, and how long the
    /// sun is up on it.
    private var solsticeDaylightText: String? {
        guard let coords = TimeZoneCoordinates.getCoordinate(for: cityIdentifier) else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        // The first day of summer or, for the shortest day, of winter. Summer
        // starts in June and winter in December, the other way round south of
        // the equator
        let summerMonth = coords.latitude < 0 ? 12 : 6
        let winterMonth = coords.latitude < 0 ? 6 : 12
        let seasonDay = DateComponents(
            year: calendar.component(.year, from: adjustedDate),
            month: showsShortestDay ? winterMonth : summerMonth,
            day: 30
        )
        guard let date = calendar.date(from: seasonDay) else {
            return nil
        }
        let solstice = SeasonPeriod(containing: date, latitude: coords.latitude, timeZone: timeZone).start
        let events = SolarCalculator.events(
            latitude: coords.latitude,
            longitude: coords.longitude,
            date: solstice,
            timeZone: timeZone
        )

        // The events are cut off at midnight, but far enough north the sun sets
        // later than that, if at all. The day is twice its longer half then
        let morning = events.solarNoon.timeIntervalSince(events.sunrise)
        let afternoon = events.sunset.timeIntervalSince(events.solarNoon)
        let isCutOff = abs(morning - afternoon) > 60
        let duration = isCutOff ? min(max(morning, afternoon) * 2, 86400) : morning + afternoon

        return String(
            format: showsShortestDay
                ? String(localized: "Shortest daylight: %@ · %@")
                : String(localized: "Longest daylight: %@ · %@"),
            DaylightCard.formatDuration(duration),
            dateFormat.monthDay(solstice)
        )
    }

    /// e.g. "2 hrs, 5 mins", rounded up to the minute
    static func formatCountdown(_ interval: TimeInterval) -> String {
        let totalMinutes = max(Int((interval / 60).rounded(.up)), 0)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        let hoursText = hours == 1
            ? String(localized: "1 hr")
            : String(format: String(localized: "%d hrs"), hours)
        let minutesText = minutes == 1
            ? String(localized: "1 min")
            : String(format: String(localized: "%d mins"), minutes)

        if hours == 0 { return minutesText }
        if minutes == 0 { return hoursText }
        return String(format: String(localized: "%@, %@"), hoursText, minutesText)
    }

    var body: some View {
        // Here and not in the GeometryReader, which runs for every frame the
        // sheet is pulled
        let months = self.months
        let isYearOpen = currentDetent == .large
        let caption = isYearOpen ? solsticeDaylightText : countdownText

        NavigationStack {
            GeometryReader { geometry in
                VStack(spacing: 24) {
                    DaylightYear(
                        months: months,
                        timeZoneIdentifier: timeZoneIdentifier,
                        cityIdentifier: cityIdentifier,
                        // The detent's height has the navigation bar in it
                        pull: max(geometry.size.height + geometry.safeAreaInsets.top - Self.todayHeight, 0)
                    )

                    if let caption {
                        ZStack {
                            Group {
                                if isYearOpen {
                                    Button {
                                        if hapticEnabled {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        }
                                        showsShortestDay.toggle()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(caption)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.footnote.weight(.semibold))
                                                .accessibilityHidden(true)
                                        }
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Text(caption)
                                }
                            }
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(.secondary)
                            .id(caption)
                            .transition(.blurReplace)
                        }
                        .blendMode(.plusLighter)
                        // As wide as the sheet, or the line that goes would
                        // jump to where the one that comes starts
                        .frame(maxWidth: .infinity)
                        .animation(.spring(), value: caption)
                        .geometryGroup()
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if hapticEnabled {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }

                ToolbarItem(placement: .principal) {
                    Text("Daylight")
                        .font(.headline)
                }
            }
            .onReceive(timer) { now in
                let calendar = Calendar.current
                if !calendar.isDate(now, equalTo: currentDate, toGranularity: .minute) {
                    currentDate = now
                }
            }
            .onChange(of: currentDetent) { _, newDetent in
                if newDetent == .large && hapticEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        }
        .presentationDetents([Self.todayDetent, .large], selection: $currentDetent)
        .presentationDragIndicator(.visible)
    }
}

/// A month of the year the Daylight sheet opens up to, shown by one of its
/// days.
private struct DaylightMonth: Identifiable {
    /// 1 to 12
    let id: Int
    let name: String
    let shortName: String
    let date: Date
    let daylight: String
    let isCurrent: Bool
}

/// The year's months, a bar each, one under the other, with the hours of the
/// day above them. There is only today's bar until the sheet is pulled up:
/// then the other months come in around it as there's room for them.
private struct DaylightYear: View {
    let months: [DaylightMonth]
    let timeZoneIdentifier: String
    let cityIdentifier: String
    /// How much taller the sheet is than today's bar alone needs it.
    let pull: CGFloat

    // What the months' names take beside the bars, and the hours above them
    @ScaledMetric(relativeTo: .subheadline) private var namesWidth: CGFloat = 44
    @ScaledMetric(relativeTo: .caption2) private var hoursHeight: CGFloat = 34

    var body: some View {
        // Today's bar first makes room for its name and the hours. It gets a
        // little thinner too, as all twelve have to fit on the shortest iPhone
        let openness = min(pull / 50, 1)
        let barHeight = 36 - 4 * openness
        // All that was pulled, and half of the margins above and below
        let height = 36 + pull + 24 * openness
        let barsHeight = height - hoursHeight * openness

        // Today's bar moves steadily from the one place there was to its own
        // among the twelve. The others keep close to it until they can spread
        // out over the whole height, and wait at the edge while they don't fit
        let currentMonth = months.first(where: \.isCurrent)?.id ?? 1
        let lastY = barsHeight - barHeight
        let step = lastY / 11
        let spacing = max(step, barHeight + 4)

        ZStack(alignment: .top) {
            DayBarHours()
                .frame(height: hoursHeight - 10)
                .padding(.leading, namesWidth)
                .comesIntoFocus(2 * openness - 1, blur: 10)
                .blendMode(.plusLighter)

            ForEach(months) { month in
                let y = step * CGFloat(currentMonth - 1) + spacing * CGFloat(month.id - currentMonth)
                // How much of its bar is out from behind its neighbor
                let room = (spacing - max(-y, y - lastY)) / barHeight

                DaylightIndicatorBar(
                    date: month.date,
                    timeZoneIdentifier: timeZoneIdentifier,
                    cityIdentifier: cityIdentifier,
                    showsSun: month.isCurrent,
                    starShift: month.isCurrent ? 0 : 0.618 * CGFloat(month.id)
                )
                // The others have the size they end up with all along, or they
                // would all be drawn anew when the sheet is let go
                .frame(height: month.isCurrent ? barHeight : 32)
                .padding(.leading, month.isCurrent ? namesWidth * openness : namesWidth)
                .comesIntoFocus(room, blur: 16)
                .overlay(alignment: .leading) {
                    Text(month.shortName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(month.isCurrent ? .primary : .secondary)
                        .comesIntoFocus(min(2 * room - 1, 2 * openness - 1), blur: 10)
                        .blendMode(.plusLighter)
                }
                .accessibilityElement()
                .accessibilityLabel(month.name)
                .accessibilityValue(month.daylight)
                .accessibilityHidden(room < 1)
                // Let go, the sheet springs to a detent and takes groups and
                // glass along, but can leave a lone text or shape to jump
                // there ahead of them
                .geometryGroup()
                .offset(y: height - barsHeight + min(max(y, 0), lastY))
                // Today's in front, and each behind its neighbor on that side
                .zIndex(-Double(abs(month.id - currentMonth)))
            }
        }
        .frame(height: height, alignment: .top)
    }
}

private extension View {
    /// Fades the view in out of a blur as `focus` goes from 0 to 1, right
    /// under the finger. Let go, the sheet is laid out at its detent at once
    /// and UIKit springs it there, but leaves the blur and the opacity to
    /// animate on their own.
    func comesIntoFocus(_ focus: CGFloat, blur radius: CGFloat) -> some View {
        let focus = min(max(focus, 0), 1)
        let isLetGo = UIView.inheritedAnimationDuration > 0
        return animation(isLetGo ? .smooth(duration: focus > 0 ? 0.25 : 0.15) : nil) {
            $0.blur(radius: radius * (1 - focus))
                .opacity(min(2 * focus, 1))
        }
    }
}

/// The hours along the top of the day bars: a tick each, numbered every six.
private struct DayBarHours: View {
    @AppStorage("use24HourFormat") private var use24HourFormat = false

    private func number(for hour: Int) -> String {
        if use24HourFormat {
            return String(format: "%02d", hour % 24)
        }
        return String(hour % 12 == 0 ? 12 : hour % 12)
    }

    var body: some View {
        GeometryReader { geometry in
            ForEach(0...24, id: \.self) { hour in
                let isNumbered = hour.isMultiple(of: 6)

                VStack(spacing: 4) {
                    if isNumbered {
                        Text(number(for: hour))
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Capsule()
                        .fill(.white.opacity(isNumbered ? 0.5 : 0.2))
                        .frame(width: 1.5, height: 5)
                }
                .fixedSize()
                .frame(width: 0, height: geometry.size.height, alignment: .bottom)
                .offset(x: DayBarSun.centerX(at: Double(hour) / 24, barWidth: geometry.size.width))
            }
        }
        .accessibilityHidden(true)
    }
}

// Horizontal 24-hour sky timeline: each x position shows the SkyColorGradient
// sampled at that local time, with a sun circle marking the current moment.
private struct DaylightIndicatorBar: View {
    let date: Date
    let timeZoneIdentifier: String
    let cityIdentifier: String
    let showsSun: Bool
    /// How far along the bar the stars are moved, in bar widths, so that the
    /// bars of a year don't all have the same ones.
    let starShift: CGFloat

    private static let sampleCount = 288 // one sky sample every 5 minutes
    // Gaussian smoothing window (±30 min) applied to the sampled sky colors
    // in OKLab space, softening the night/twilight/day seams.
    private static let smoothingRadius = 6

    private struct TimelineStar: Identifiable {
        let id: Int
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
    }

    // Fixed positions keep the sparse field balanced across both nightly ends
    // of the 24-hour timeline.
    private static let timelineStars: [TimelineStar] = [
        .init(id: 0, x: 0.025, y: 0.22, size: 0.7),
        .init(id: 1, x: 0.055, y: 0.66, size: 0.55),
        .init(id: 2, x: 0.095, y: 0.38, size: 1.0),
        .init(id: 3, x: 0.135, y: 0.76, size: 0.65),
        .init(id: 4, x: 0.175, y: 0.18, size: 1.3),
        .init(id: 5, x: 0.310, y: 0.55, size: 0.55),
        .init(id: 6, x: 0.420, y: 0.25, size: 0.85),
        .init(id: 7, x: 0.540, y: 0.72, size: 0.6),
        .init(id: 8, x: 0.670, y: 0.42, size: 0.8),
        .init(id: 9, x: 0.810, y: 0.75, size: 0.65),
        .init(id: 10, x: 0.855, y: 0.31, size: 1.0),
        .init(id: 11, x: 0.900, y: 0.58, size: 0.6),
        .init(id: 12, x: 0.945, y: 0.20, size: 1.4),
        .init(id: 13, x: 0.980, y: 0.72, size: 0.8)
    ]

    /// The sky over the city through the day, midnight to midnight.
    private var skies: [SkyColorGradient] {
        let day = DayBarTimeline(date: date, timeZoneIdentifier: timeZoneIdentifier).day
        return (0...Self.sampleCount).map { index in
            let sampleDate = day.start.addingTimeInterval(
                Double(index) / Double(Self.sampleCount) * day.duration
            )
            return SkyColorGradient(date: sampleDate, timeZoneIdentifier: cityIdentifier)
        }
    }

    private static func gradientColors(of skies: [SkyColorGradient]) -> [Color] {
        let samples = skies.map { sky in
            let stops = sky.oklabStops
            // Blend the mid-sky and lower-sky stops so daytime stays blue
            // while sunrise/sunset keep their warm horizon glow.
            return (stops[2] + stops[3]) * 0.5
        }
        return gaussianSmoothed(samples).map { SkyColorGradient.color(fromOKLab: $0) }
    }

    // Gaussian blur along the time axis, performed in OKLab so hues blend
    // perceptually instead of dipping through gray. Edges clamp to the first/
    // last sample, which is safe because both ends sit in stable night sky.
    private static func gaussianSmoothed(_ samples: [SIMD3<Double>]) -> [SIMD3<Double>] {
        let radius = smoothingRadius
        guard radius > 0, samples.count > 1 else { return samples }

        let sigma = Double(radius) / 2.0
        let weights = (-radius...radius).map { offset in
            exp(-Double(offset * offset) / (2.0 * sigma * sigma))
        }
        let totalWeight = weights.reduce(0, +)

        return samples.indices.map { index in
            var sum = SIMD3<Double>()
            for (weightIndex, offset) in (-radius...radius).enumerated() {
                let neighbor = min(max(index + offset, 0), samples.count - 1)
                sum += samples[neighbor] * weights[weightIndex]
            }
            return sum / totalWeight
        }
    }

    /// The day laid along the bar as the sun and the hours are, from half a
    /// disc in at either end.
    private static func dayGradient(_ colors: [Color], barWidth: CGFloat) -> LinearGradient {
        let inset = DayBarSun.centerX(at: 0, barWidth: barWidth) / max(barWidth, 1)
        return LinearGradient(
            colors: colors,
            startPoint: UnitPoint(x: inset, y: 0.5),
            endPoint: UnitPoint(x: 1 - inset, y: 0.5)
        )
    }

    var body: some View {
        // Here and not in the GeometryReader, as the bar's width changes while
        // the sheet is pulled and its sky doesn't
        let skies = self.skies
        let skyColors = Self.gradientColors(of: skies)
        let starMaskColors = skies.map { Color.white.opacity($0.starOpacity) }

        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Self.dayGradient(skyColors, barWidth: geometry.size.width))
                    .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                ZStack {
                    ForEach(Self.timelineStars) { star in
                        StarParticle(size: star.size)
                            .position(
                                x: (star.x + starShift).truncatingRemainder(dividingBy: 1) * geometry.size.width,
                                y: star.y * geometry.size.height
                            )
                    }
                }
                .mask {
                    Self.dayGradient(starMaskColors, barWidth: geometry.size.width)
                }
                .blendMode(.plusLighter)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .allowsHitTesting(false)

                if showsSun {
                    DayBarSun(
                        date: date,
                        timeZoneIdentifier: timeZoneIdentifier,
                        cityIdentifier: cityIdentifier,
                        barWidth: geometry.size.width
                    )
                }
            }
        }
    }
}

/// The city's local day, midnight to midnight, as the Daylight sheet lays it
/// along its bar, leading edge to trailing.
struct DayBarTimeline {
    let day: DateInterval

    init(date: Date, timeZoneIdentifier: String) {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        day = calendar.dateInterval(of: .day, for: date)
            ?? DateInterval(start: date, duration: 86400)
    }

    /// Where `date` falls along the bar: 0 at its leading edge, 1 at its
    /// trailing edge.
    func fraction(of date: Date) -> Double {
        guard day.duration > 0 else { return 0 }
        return min(max(date.timeIntervalSince(day.start) / day.duration, 0), 1)
    }
}

/// The sun at `date` along a day bar `barWidth` wide: a filled disc between
/// civil dawn and civil dusk, an outline otherwise — same rule as the
/// Daylight widget's ring (DaylightRing.isSunFilled).
struct DayBarSun: View {
    let date: Date
    let timeZoneIdentifier: String
    let cityIdentifier: String
    let barWidth: CGFloat

    private static let size: CGFloat = 22

    /// Where the disc's center sits at `fraction` of the day. It keeps inside
    /// the bar, so the day runs from half a disc in at either end.
    static func centerX(at fraction: Double, barWidth: CGFloat) -> CGFloat {
        size / 2 + (barWidth - size) * CGFloat(fraction)
    }

    private var dayProgress: Double {
        DayBarTimeline(date: date, timeZoneIdentifier: timeZoneIdentifier).fraction(of: date)
    }

    private var isFilled: Bool {
        guard let coords = TimeZoneCoordinates.getCoordinate(for: cityIdentifier) else {
            return dayProgress >= 0.23 && dayProgress <= 0.77
        }
        let events = SolarCalculator.events(
            latitude: coords.latitude,
            longitude: coords.longitude,
            date: date,
            timeZone: TimeZone(identifier: timeZoneIdentifier) ?? .current
        )
        // Polar night: events collapse to solar noon.
        guard events.civilDusk > events.civilDawn else { return false }
        return date >= events.civilDawn && date < events.civilDusk
    }

    var body: some View {
        let filled = isFilled
        ZStack {
            Circle()
                .fill(.white)
                .background {
                    // Shadow lives on its own layer: plusDarker on the
                    // white disc itself would make it vanish.
                    Circle()
                        .fill(.black.opacity(0.05))
                        .blur(radius: 5)
                        .offset(y: 2.5)
                        .blendMode(.plusDarker)
                }
                .opacity(filled ? 1 : 0)

            Circle()
                .stroke(.primary, lineWidth: 2.0)
                .opacity(filled ? 0 : 1)
                .blendMode(.plusLighter)
        }
        .frame(width: Self.size, height: Self.size)
        .geometryGroup()
        .offset(x: Self.centerX(at: dayProgress, barWidth: barWidth) - Self.size / 2)
        .animation(.spring(), value: dayProgress)
    }
}
