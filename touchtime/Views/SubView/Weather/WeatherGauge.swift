//
//  WeatherGauge.swift
//  touchtime
//
//  What the UV index and pressure gauges share, drawn like the watch's
//  (touchtimeWatch/Views/CityUVIndexView.swift and CityPressureView.swift):
//  where things go around a gauge, its measurements, the room it's laid out
//  in over its caption, the forecast's days around the outside of its arc
//  with the chosen one on a pill, the lines either side of the days, and the
//  ring on the arc. Where the watch turns its Digital Crown through the
//  days, a finger picks one along them.
//

import SwiftUI
import WeatherKit

// MARK: - Scale

/// Where things go around a gauge: from the bottom left, where 8 is on a
/// clock's face, clockwise over the top, to the bottom right, where 4 is.
/// What the gauge measures runs from its lowest at the start to its highest
/// at the end, and the forecast's days from today at the start to its last
/// at the end.
enum WeatherGaugeScale {
    /// The days WeatherKit forecasts. The gauge has room for as many even
    /// once the first has gone by, so the others keep their places.
    static let forecastDays = 10
    /// From the top, clockwise.
    static let startAngle = Angle.degrees(240)
    static let sweep = Angle.degrees(240)
    /// Where the lines around the gauge have faded away below its start, and
    /// as far below its end.
    static let fadeEndAngle = Angle.degrees(225)

    /// `fraction` of the way from the gauge's start to its end.
    static func angle(along fraction: Double) -> Angle {
        .degrees(startAngle.degrees + sweep.degrees * fraction)
    }

    /// The `day`th of `count` days from the start.
    static func angle(day: Int, of count: Int) -> Angle {
        angle(along: count > 1 ? Double(day) / Double(count - 1) : 0)
    }
}

// MARK: - Layout

/// A gauge's measurements, all scaled from its diameter, as the compass
/// dial's are.
struct WeatherGaugeLayout {
    /// The arc's edge and the border around the days.
    static let lineWidth: CGFloat = 1.5
    static let lineOpacity = 0.10
    /// The gauge grows to fill the sheet up to this, which a medium sheet on
    /// a folded iPhone Duo doesn't reach.
    static let maxDiameter: CGFloat = 240

    /// The border's.
    let diameter: CGFloat

    /// The arc's.
    var ringWidth: CGFloat { diameter * 0.20 }
    /// How far past the arc the days and their border reach, as wide as the
    /// band the compass dial's labels sit in.
    var bandWidth: CGFloat { diameter * 0.074 }
    /// The days', and what's printed in their place: a little bigger than
    /// the compass dial's labels, with only the days to fit around the arc.
    var labelFontSize: CGFloat { diameter * 0.044 }
    /// Across the arc's outer edge, inside the days.
    var arcDiameter: CGFloat { diameter - bandWidth * 2 }
    /// Through the middle of the arc.
    var arcRadius: CGFloat { (arcDiameter - ringWidth) / 2 }
    /// Halfway between the arc's edge and the border.
    var labelRadius: CGFloat { (arcDiameter + bandWidth - Self.lineWidth) / 2 }
    /// Inside the arc, where the reading goes.
    var holeDiameter: CGFloat { arcDiameter - ringWidth * 2 }
    /// The chosen day's pill, end to end along the gauge.
    var pillLength: CGFloat { bandWidth * 1.5 }
    /// The ring on the arc at the reading.
    var markerDiameter: CGFloat { ringWidth * 0.60 }
    /// As wide as the sun compass's sun's outline.
    var markerLineWidth: CGFloat { max(diameter * 0.009, 2.5) }
    var chartLineWidth: CGFloat { DayLineChart.lineWidth(ringWidth: ringWidth) }
    var chartHeight: CGFloat { diameter * DayLineChart.heightShare }
    /// How far below the gauge's middle the arc's round ends reach.
    var endsDepth: CGFloat {
        -arcRadius * cos(WeatherGaugeScale.startAngle.radians) + ringWidth / 2
    }
    /// From the arc's ends down to the bottom of what's over the chart, a
    /// line's width over the chart in the bottom of the circle.
    var labelRoom: CGFloat {
        max(diameter * (0.5 - DayLineChart.heightShare) - chartLineWidth - endsDepth, 0)
    }

    /// How far down the gauge a circle of `radius` around its middle is at
    /// `angle`, from the top, clockwise, as a share of the gauge's height.
    func height(at angle: Angle, radius: CGFloat) -> CGFloat {
        guard diameter > 0 else { return 0 }
        return 0.5 - radius * cos(angle.radians) / diameter
    }
}

// MARK: - Forecast

/// One of the forecast's days around a gauge.
struct WeatherGaugeDay {
    /// Its midnight in the city.
    let date: Date
    /// The highest the UV index gets that day.
    let uvIndex: Int
}

/// A city's forecast as the gauges read it: by the city's days from today,
/// and by the start of each hour.
struct WeatherGaugeForecast {
    /// Now.
    let date: Date
    /// The city's, which the forecast's days are midnights in.
    let calendar: Calendar
    /// The forecast's days from today in the city, every one it has.
    let days: [WeatherGaugeDay]

    init(date: Date, timeZone: TimeZone, dailyForecast: [DayWeather]) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: date)

        self.date = date
        self.calendar = calendar
        days = dailyForecast
            .map { day in
                WeatherGaugeDay(
                    // The city's day most of the forecast's falls in, should
                    // their midnights differ.
                    date: calendar.startOfDay(for: day.date.addingTimeInterval(12 * 3600)),
                    uvIndex: day.uvIndex.value
                )
            }
            .filter { $0.date >= today }
    }

    /// Each day by its day of the month.
    var dayNumbers: [Int] {
        days.map { calendar.component(.day, from: $0.date) }
    }

    /// Which of the days is `daysAhead` after today, or the nearest there is.
    func dayIndex(daysAhead: Int) -> Int {
        min(max(daysAhead, 0), max(days.count - 1, 0))
    }

    /// How far through the city's day now is.
    var nowFraction: Double {
        let today = calendar.startOfDay(for: date)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today), tomorrow > today else { return 0 }
        return min(max(date.timeIntervalSince(today) / tomorrow.timeIntervalSince(today), 0), 1)
    }

    /// In the app's date style, weekday and all, as on the details' title.
    func label(for day: Date, dateStyle: String) -> String {
        day.formattedDate(style: dateStyle, timeZone: calendar.timeZone, relativeTo: date)
    }

    /// Each of `hours`' values by the start of its hour.
    static func hourlyValues(_ hours: [HourWeather], _ value: (HourWeather) -> Double) -> [Date: Double] {
        var values: [Date: Double] = [:]
        for hour in hours {
            // To the nearest hour, should one start a moment off it.
            values[WeatherManager.hourStart(of: hour.date.addingTimeInterval(1800))] = value(hour)
        }
        return values
    }
}

// MARK: - Stage

/// The room a gauge is laid out in: its circle as big as fits, in the
/// middle, over a caption.
struct WeatherGaugeStage<Gauge: View>: View {
    /// Between the gauge's room and the caption under it.
    private static var captionSpacing: CGFloat { 12 }

    /// The chosen day, or the iPhone's elevation while the pressure's
    /// barometer is on.
    let caption: String
    /// The gauge, given its measurements, and how far down to move its chart
    /// from the bottom of its circle.
    @ViewBuilder let gauge: (_ layout: WeatherGaugeLayout, _ chartOffset: CGFloat) -> Gauge

    var body: some View {
        VStack(spacing: Self.captionSpacing) {
            GeometryReader { geometry in
                let layout = WeatherGaugeLayout(
                    diameter: max(0, min(geometry.size.width, geometry.size.height, WeatherGaugeLayout.maxDiameter))
                )
                // Under the circle, which is centered in the room, to the
                // caption.
                let chartOffset = DayLineChart.offset(
                    lineWidth: layout.chartLineWidth,
                    spaceBelow: (geometry.size.height - layout.diameter) / 2 + Self.captionSpacing
                )

                gauge(layout, chartOffset)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }

            Text(caption)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)
                .contentTransition(.numericText())
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Days

/// The forecast's days around the outside of a gauge's arc, the chosen one
/// cut out of a pill, so what's behind the gauge shows through it as the
/// pill moves from day to day.
struct WeatherGaugeDays: View {
    let layout: WeatherGaugeLayout
    /// Each of the forecast's days from today, by its day of the month.
    let dayNumbers: [Int]
    let chosenDayIndex: Int

    var body: some View {
        let dayCount = max(dayNumbers.count, WeatherGaugeScale.forecastDays)
        let pillAngle = WeatherGaugeScale.angle(day: chosenDayIndex, of: dayCount)

        ZStack {
            // Clear of the pill, so as not to fill its cutouts back in.
            ZStack {
                days(count: dayCount, weight: .semibold)
                pill(angle: pillAngle)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()

            if !dayNumbers.isEmpty {
                ZStack {
                    pill(angle: pillAngle)
                    // Bolder than the days around it: cut out of the pill,
                    // the same weight reads thinner.
                    days(count: dayCount, weight: .bold)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            }
        }
        .foregroundStyle(.white)
    }

    /// Each day at its place around the gauge, spaced for `count`, in
    /// `weight`.
    private func days(count: Int, weight: Font.Weight) -> some View {
        ZStack {
            ForEach(dayNumbers.indices, id: \.self) { index in
                Text(dayNumbers[index], format: .number)
                    .placed(at: WeatherGaugeScale.angle(day: index, of: count), radius: layout.labelRadius)
            }
        }
        .font(.system(size: layout.labelFontSize, weight: weight, design: .rounded))
        // The whole gauge's, for the pill to mask.
        .frame(width: layout.diameter, height: layout.diameter)
    }

    /// The pill, bent along the days at `angle`. It turns around the gauge's
    /// middle, so from day to day it follows the circle rather than cutting
    /// across it.
    private func pill(angle: Angle) -> some View {
        HourPill(
            radius: layout.labelRadius,
            length: layout.pillLength,
            // From the arc's edge to the border, overlapping each a little so
            // no seam shows between them.
            thickness: layout.bandWidth - WeatherGaugeLayout.lineWidth + 1,
            isTurnedOver: false
        )
        // Up from the gauge's middle by the radius, so the circle it bends
        // around is centered on the gauge's.
        .offset(y: -layout.labelRadius)
        .rotationEffect(angle)
    }
}

/// Where a finger picks the day, as the Digital Crown does on the watch:
/// along the days around the gauge, from the arc's edge out past the border,
/// a touch or a drag choosing the day nearest it.
struct WeatherGaugeDayPicker: View {
    /// How far past the border a touch still lands, for a fingertip.
    private static let reach: CGFloat = 14

    let layout: WeatherGaugeLayout
    /// How many days the forecast has from today.
    let dayCount: Int
    /// How many days after today the gauge shows.
    @Binding var daysAhead: Int
    /// The chosen day's name, read with the picker.
    let dayLabel: String

    @AppStorage("hapticEnabled") private var hapticEnabled = true

    var body: some View {
        let side = layout.diameter + Self.reach * 2
        // Between one day and the next, as a share of the gauge.
        let step = 1 / Double(max(dayCount, WeatherGaugeScale.forecastDays) - 1)
        let band = DayBand(
            innerRadius: layout.arcDiameter / 2,
            outerRadius: side / 2,
            // Half a day past the first and the last.
            startAngle: WeatherGaugeScale.angle(along: -step / 2),
            sweep: .degrees(WeatherGaugeScale.sweep.degrees * step * Double(max(dayCount, 1)))
        )

        Color.clear
            .frame(width: side, height: side)
            .contentShape(band)
            .gesture(
                // From the touch down, before the sheet takes the drag to
                // close itself.
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        choose(day(at: value.location, side: side))
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Date")
            .accessibilityValue(dayLabel)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: choose(chosenDayIndex + 1)
                case .decrement: choose(chosenDayIndex - 1)
                @unknown default: break
                }
            }
    }

    private var chosenDayIndex: Int {
        min(max(daysAhead, 0), max(dayCount - 1, 0))
    }

    private func choose(_ day: Int) {
        let day = min(max(day, 0), max(dayCount - 1, 0))
        guard day != chosenDayIndex else { return }
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        }
        daysAhead = day
    }

    /// The day nearest `location` around the gauge, in a square `side` wide
    /// about its middle.
    private func day(at location: CGPoint, side: CGFloat) -> Int {
        // From the top, clockwise.
        let degrees = atan2(location.x - side / 2, side / 2 - location.y) * 180 / .pi
        // From the gauge's start.
        var along = (degrees - WeatherGaugeScale.startAngle.degrees).truncatingRemainder(dividingBy: 360)
        if along < 0 {
            along += 360
        }
        let sweep = WeatherGaugeScale.sweep.degrees
        if along > sweep {
            // Under the gauge, between its ends: the nearer end's.
            along = along - sweep < (360 - sweep) / 2 ? sweep : 0
        }
        let slots = max(dayCount, WeatherGaugeScale.forecastDays)
        return Int((along / sweep * Double(slots - 1)).rounded())
    }
}

/// The band the days sit in around the gauge, as far round as they go.
private struct DayBand: Shape {
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    /// From the top, clockwise.
    let startAngle: Angle
    let sweep: Angle

    func path(in rect: CGRect) -> Path {
        var arc = Path()
        arc.addRelativeArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: (innerRadius + outerRadius) / 2,
            // A path's angles start at its right, a quarter turn past the
            // top.
            startAngle: startAngle - .degrees(90),
            delta: sweep
        )
        return arc.strokedPath(StrokeStyle(lineWidth: outerRadius - innerRadius))
    }
}

// MARK: - Lines and marker

/// The arc's edge and the border around the days. Below the arc's ends they
/// fade away, leaving the bottom to the chart, unless they're closed.
struct WeatherGaugeLines: View {
    let layout: WeatherGaugeLayout
    /// All the way around, as while the barometer's on, which has no chart.
    var isClosed = false

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(.white, lineWidth: WeatherGaugeLayout.lineWidth)
            Circle()
                .inset(by: layout.bandWidth)
                .strokeBorder(.white, lineWidth: WeatherGaugeLayout.lineWidth)
        }
        .opacity(WeatherGaugeLayout.lineOpacity)
        // From the height of the arc's edge at its ends down.
        .mask {
            ZStack {
                LinearGradient(
                    stops: [
                        .init(
                            color: .white,
                            location: layout.height(at: WeatherGaugeScale.startAngle, radius: layout.arcDiameter / 2)
                        ),
                        .init(
                            color: .clear,
                            location: layout.height(at: WeatherGaugeScale.fadeEndAngle, radius: layout.arcDiameter / 2)
                        )
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Color.white
                    .opacity(isClosed ? 1 : 0)
            }
        }
        .blendMode(.plusLighter)
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// The ring on a gauge's arc at its reading, like the daylight ring's sun by
/// night.
struct WeatherGaugeMarker: View {
    let layout: WeatherGaugeLayout
    /// Around the gauge, from the top, clockwise.
    let angle: Angle
    /// Whether there's a reading to mark.
    let isShown: Bool
    var color = Color.white

    var body: some View {
        // Transitioning inside the placement scales the ring about itself
        // rather than the gauge's center.
        ZStack {
            if isShown {
                Circle()
                    .strokeBorder(color, lineWidth: layout.markerLineWidth)
                    .transition(.blurReplace)
            }
        }
        .frame(width: layout.markerDiameter, height: layout.markerDiameter)
        // Coming in where it is…
        .animation(.smooth, value: isShown)
        // Turned around the gauge's middle, from reading to reading along the
        // arc rather than across the gauge.
        .offset(y: -layout.arcRadius)
        .rotationEffect(angle)
        // …rather than travelling there from where it last was.
        .animation(nil, value: isShown)
    }
}

extension View {
    /// At `angle` around a circle of `radius`, its bottom toward the circle's
    /// middle. None turns over across the bottom half, so the days read in
    /// order along the gauge, clockwise.
    func placed(at angle: Angle, radius: CGFloat) -> some View {
        rotationEffect(angle)
            .offset(x: radius * sin(angle.radians), y: -radius * cos(angle.radians))
    }
}
