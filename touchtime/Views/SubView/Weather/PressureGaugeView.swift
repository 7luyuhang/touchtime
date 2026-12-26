//
//  PressureGaugeView.swift
//  touchtime
//
//  A city's sea-level pressure on a gauge laid out as the UV index's, drawn
//  like the watch's Pressure (touchtimeWatch/Views/CityPressureView.swift):
//  a glass arc from deep lows at the bottom left, clockwise over standard
//  pressure at the top, to strong highs at the bottom right, with a ring on
//  it at the pressure, lit beside it for which way the pressure's going, and
//  around it the forecast's days, the chosen one on a pill. In the middle,
//  the pressure over its unit, and below the arc, over the date, the chosen
//  day's pressure hour by hour under which way it's going.
//  Today's is the pressure now, and a finger along the days moves the pill
//  to each day after it, as far as the forecast goes, for the day's average
//  and which way it goes over the day.
//  For Local, tapping the arc turns on the barometer, as on the watch: in
//  the middle, the pressure where the iPhone is, at its elevation rather
//  than at sea level; the ring at that pressure brought down to sea level,
//  to compare with the forecast's; where the iPhone is over the top of the
//  gauge, once it knows; and the elevation in place of the date. Turned off
//  again, the pill's back on the day it was on. Elsewhere, tapping it says
//  so.
//

import CoreLocation
import SwiftUI
import WeatherKit

struct PressureGaugeView: View {
    /// The least the chart spans, in hectopascals, so a calm spell's little
    /// ups and downs stay little.
    private static let leastChartSpan = 10.0
    /// The arc's tint while the barometer's on, as the wind compass's
    /// glass's while live.
    private static let liveColor = Color.yellow

    /// Now.
    let date: Date
    /// The city's, which its days are midnights in.
    let timeZone: TimeZone
    /// What the city's weather is looked up by.
    let cityIdentifier: String
    /// The unit picked in Settings → Units.
    let pressureUnit: PressureUnit
    /// The app's date style, for `Date.formattedDate(style:)`.
    let dateStyle: String
    /// How many days after today the pill is on.
    @Binding var daysAhead: Int
    /// Whether tapping the arc turns on the barometer. Only Local does, as
    /// the barometer reads the air where the iPhone is rather than the
    /// city's.
    let canGoLive: Bool
    /// Whether the barometer is on, which tapping the arc turns on and off.
    @Binding var isLive: Bool

    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsBarometerAlert = false
    /// Made the first time the barometer turns on, which asks for motion and
    /// location access.
    @State private var barometer: LiveBarometer?
    /// Whether the weather has been asked for, and has come in or failed to.
    @State private var loadAttempted = false
    /// And every hour of its days, which a day after today's pressure is
    /// worked out from.
    @State private var hoursLoadAttempted = false

    var body: some View {
        let weather = weatherManager.weatherData[cityIdentifier]
        let forecastHours = weatherManager.forecastHoursData[cityIdentifier]
        let forecast = WeatherGaugeForecast(
            date: date,
            timeZone: timeZone,
            dailyForecast: weatherManager.weeklyWeatherData[cityIdentifier] ?? []
        )
        let chosenDayIndex = forecast.dayIndex(daysAhead: daysAhead)
        let chosenDay = forecast.days.indices.contains(chosenDayIndex) ? forecast.days[chosenDayIndex] : nil
        // Each hour's pressure at sea level, by the start of the hour.
        let hourlyHectopascals = forecastHours.map { forecastHours in
            WeatherGaugeForecast.hourlyValues(forecastHours.hours) { $0.pressure.converted(to: .hectopascals).value }
        }
        let forecastReading = chosenDayIndex == 0
            ? weather.map { PressureReading(pressure: $0.pressure, trend: $0.pressureTrend) }
            : chosenDay.flatMap { day in
                hourlyHectopascals.flatMap { Self.reading(for: day.date, in: $0, calendar: forecast.calendar) }
            }
        let reading = isLive ? barometer?.pressure.map { PressureReading(pressure: $0) } : forecastReading
        // At sea level, as the forecast's is: the barometer's once the iPhone
        // knows its elevation, and the forecast's for now until then,
        // whatever day the pill's on. Live, without which way it's going, as
        // the barometer has no hours to go by.
        let ringReading = isLive
            ? (barometer?.seaLevelPressure ?? weather?.pressure).map { PressureReading(pressure: $0) }
            : forecastReading
        let isLoading = isLive
            ? reading == nil && barometer?.isUnavailable != true
            : (chosenDayIndex == 0 ? weather == nil && !loadAttempted : forecastHours == nil && !hoursLoadAttempted)
        // The barometer has no hours to chart.
        let chartSamples = isLive ? nil : chosenDay.flatMap { day in
            hourlyHectopascals.flatMap { hourlyHectopascals in
                DayLineChart.Samples(hourly: hourlyHectopascals, day: day.date, calendar: forecast.calendar)
                    .map { Self.fitted($0) }
            }
        }
        // Today's until the days come in.
        let dayLabel = forecast.label(for: chosenDay?.date ?? date, dateStyle: dateStyle)

        // The iPhone's elevation in place of the day while the barometer's
        // on, which reads only now.
        WeatherGaugeStage(caption: isLive ? elevationLabel : dayLabel) { layout, chartOffset in
            ZStack {
                glass(layout: layout)

                PressureGauge(
                    layout: layout,
                    reading: ringReading,
                    dayNumbers: forecast.dayNumbers,
                    chosenDayIndex: chosenDayIndex,
                    isLive: isLive,
                    coordinate: barometer?.coordinate
                )
                // So taps on the ring reach the glass under it.
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                PressureCenter(
                    reading: reading,
                    unit: pressureUnit,
                    isLoading: isLoading,
                    pressureFontSize: layout.holeDiameter * 0.26,
                    unitFontSize: layout.holeDiameter * 0.13
                )
                .frame(width: layout.holeDiameter * 0.80)
                .frame(width: layout.holeDiameter, height: layout.holeDiameter)

                // Which way the pressure is going over the chart, under the
                // arc's ends, as the UV index's label and chart are.
                VStack(spacing: layout.chartLineWidth) {
                    PressureTrendSymbol(trend: reading?.trend)
                        .frame(maxHeight: layout.labelRoom, alignment: .bottom)
                    DayLineChart(
                        samples: chartSamples,
                        scale: 0...1,
                        colors: [.purple],
                        nowFraction: forecast.nowFraction,
                        isToday: chosenDayIndex == 0,
                        lineWidth: layout.chartLineWidth
                    )
                    .frame(height: layout.chartHeight)
                    .offset(y: chartOffset)
                    .accessibilityHidden(true)
                }
                .frame(width: layout.arcDiameter, height: layout.diameter, alignment: .bottom)
                .allowsHitTesting(false)

                // Not while the barometer's on, as it reads only now.
                if !isLive {
                    WeatherGaugeDayPicker(
                        layout: layout,
                        dayCount: forecast.days.count,
                        daysAhead: $daysAhead,
                        dayLabel: dayLabel
                    )
                }
            }
        }
        .animation(.smooth, value: weather?.date)
        .animation(.smooth, value: forecastHours?.fetchDate)
        .animation(.smooth, value: chosenDayIndex)
        .animation(.smooth, value: barometer?.pressure)
        .animation(.smooth, value: barometer?.elevation)
        .onAppear {
            if isLive {
                startBarometer()
            }
        }
        .onDisappear {
            barometer?.stop()
        }
        .onChange(of: isLive) { _, isLive in
            if isLive {
                startBarometer()
            } else {
                barometer?.stop()
            }
        }
        // Only while it's on screen.
        .onChange(of: scenePhase) { _, phase in
            guard isLive else { return }
            if phase == .active {
                startBarometer()
            } else {
                barometer?.stop()
            }
        }
        // Every quarter hour, in case the weather has gone stale.
        .task(id: Int(date.timeIntervalSinceReferenceDate / 900)) {
            await weatherManager.getWeather(for: cityIdentifier)
            loadAttempted = true
            await weatherManager.getForecastHours(for: cityIdentifier, timeZone: timeZone)
            hoursLoadAttempted = true
        }
        // Untitled, as on the watch. Verbatim, so the string catalog doesn't
        // gain an empty key
        .alert(Text(verbatim: ""), isPresented: $showsBarometerAlert, actions: {}) {
            Text("Barometer is only available for Local.")
        }
    }

    /// The arc, glass, which turns the barometer on and off, tinted while
    /// it's on.
    private func glass(layout: WeatherGaugeLayout) -> some View {
        let band = PressureGauge.band(ringWidth: layout.ringWidth)
        let tint: Color? = isLive ? Self.liveColor : nil
        let traits: AccessibilityTraits = isLive ? [.isButton, .isSelected] : .isButton

        return Color.clear
            .frame(width: layout.arcDiameter, height: layout.arcDiameter)
            .glassEffect(.clear.tint(tint).interactive(), in: band)
            .contentShape(band)
            .onTapGesture(perform: tapGlass)
            .accessibilityElement()
            .accessibilityLabel("Barometer")
            .accessibilityAddTraits(traits)
            .accessibilityAction {
                tapGlass()
            }
    }

    private func tapGlass() {
        guard canGoLive else {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            showsBarometerAlert = true
            return
        }
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        withAnimation(.smooth) {
            isLive.toggle()
        }
    }

    private func startBarometer() {
        if barometer == nil {
            barometer = LiveBarometer()
        }
        barometer?.start()
    }

    /// The barometer's elevation, in whole feet where the iPhone's region
    /// measures in US units and in whole meters elsewhere, or dashes until
    /// it's known.
    private var elevationLabel: String {
        let style = Measurement<UnitLength>.FormatStyle(
            width: .abbreviated,
            locale: locale,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
        let elevation = barometer?.elevation.map { elevation in
            let converted = elevation.converted(to: locale.measurementSystem == .us ? .feet : .meters)
            let rounded = converted.value.rounded()
            // Just under sea level reads 0 rather than -0.
            return Measurement(value: rounded == 0 ? 0 : rounded, unit: converted.unit).formatted(style)
        }
        return String(localized: "Elevation \(elevation ?? "--")")
    }

    /// A day's pressures as shares of the chart's height, from the day's
    /// lowest to its highest widened to the least span about their middle,
    /// as the chart's too short for a day's rise and fall to show on the
    /// whole forecast's range. On all but the stormiest days, the same
    /// hectopascals take the same height, so from one day to the next the
    /// line reshapes rather than jumping.
    private static func fitted(_ samples: DayLineChart.Samples) -> DayLineChart.Samples {
        let lowest = samples.values.min() ?? 0
        let highest = samples.values.max() ?? 0
        let span = max(highest - lowest, leastChartSpan)
        let bottom = (lowest + highest - span) / 2
        return DayLineChart.Samples(values: samples.values.map { ($0 - bottom) / span })
    }

    /// The pressure of the day from `day`, a midnight in `calendar`, averaged
    /// over its hours, and which way it goes from the day's first hour to the
    /// next day's, or to its own last on the forecast's last day, or nil
    /// unless the hours cover the day.
    private static func reading(
        for day: Date,
        in hourlyHectopascals: [Date: Double],
        calendar: Calendar
    ) -> PressureReading? {
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        let dayHours = dayEnd.timeIntervalSince(day) / 3600
        // The next day's first hour too: a day apart, the rise and fall the
        // pressure goes through twice a day of its own accord, most of all
        // in the tropics, cancels out.
        let points = hourlyHectopascals
            .map { (x: $0.key.timeIntervalSince(day) / 3600, hectopascals: $0.value) }
            .filter { $0.x >= 0 && $0.x < dayHours + 1 }
            .sorted { $0.x < $1.x }
        let dayPoints = points.filter { $0.x < dayHours }
        // Within an hour, as hours start off a half-hour city's midnight.
        guard let first = dayPoints.first, let last = dayPoints.last, let end = points.last,
              first.x < 1, last.x >= dayHours - 1 else {
            return nil
        }
        let average = dayPoints.reduce(0) { $0 + $1.hectopascals } / Double(dayPoints.count)
        return PressureReading(
            pressure: Measurement(value: average, unit: .hectopascals),
            trend: PressureTrend(dayChange: end.hectopascals - first.hectopascals)
        )
    }
}

/// A pressure, and which way it's going.
private struct PressureReading {
    let pressure: Measurement<UnitPressure>
    /// Nil for the barometer's, which has no hours to go by.
    var trend: PressureTrend?
}

/// Where pressures go around the gauge: from deep lows at its start, through
/// standard pressure at the top, to strong highs at its end, as on the
/// pressure complication.
private enum PressureScale {
    /// At the top, in hectopascals.
    static let standardPressure = 1013.25
    /// From standard pressure to either end, in hectopascals, where any
    /// further sits too.
    static let range = 40.0

    static func angle(pressure: Measurement<UnitPressure>) -> Angle {
        let offset = (pressure.converted(to: .hectopascals).value - standardPressure) / range
        return WeatherGaugeScale.angle(along: (min(max(offset, -1), 1) + 1) / 2)
    }
}

/// The UV index's gauge with its arc left to the glass under it: the
/// forecast's days around the outside of the arc, the chosen one cut out of
/// a pill, inside a border; and on the arc, at the pressure, a ring like the
/// UV index's sun, with light along the arc beside it. Below the arc's ends
/// its edge and the border fade away. While the barometer's on, they go all
/// the way around, with where the iPhone is over the top in place of the
/// days (the app's name until it knows), the barometer's name under the
/// bottom, and a dot out from each end of the arc.
private struct PressureGauge: View {
    /// Over the top while the barometer's on, until the iPhone knows where
    /// it is, as a barometer's maker is printed on its dial.
    private static let makerName = "TOUCH TIME"
    /// Under the bottom while the barometer's on. Both are in English
    /// whatever the iPhone's language, as is where the iPhone is.
    private static let instrumentName = "BAROMETER"

    let layout: WeatherGaugeLayout
    /// At sea level, the barometer's too. Nil until the weather comes in, and
    /// on a day the forecast's hours don't cover.
    let reading: PressureReading?
    /// Each of the forecast's days from today, by its day of the month.
    let dayNumbers: [Int]
    let chosenDayIndex: Int
    /// Whether the barometer's on, which tints the glass under the arc,
    /// closes the border, and prints where the iPhone is, the barometer's
    /// name and the arc's ends around it in place of the days.
    let isLive: Bool
    /// Where the iPhone is. Nil until it knows.
    let coordinate: CLLocationCoordinate2D?

    /// Where the ring was last, so that when the pressure goes, the ring and
    /// the light beside it fade away there rather than at the top.
    @State private var lastMarkerAngle = Angle.zero

    var body: some View {
        let pressure = reading?.pressure
        let markerAngle = pressure.map { PressureScale.angle(pressure: $0) } ?? lastMarkerAngle
        let coordinateText = Self.coordinateText(coordinate)

        ZStack {
            if isLive {
                ZStack {
                    printed(coordinateText, isAtBottom: false)
                        .id(coordinateText)
                        .transition(.blurReplace)
                    printed(Self.instrumentName, isAtBottom: true)
                }
                // From the app's name to where the iPhone is, and on as it
                // moves.
                .animation(.smooth, value: coordinateText)
                .transition(.blurReplace)
            } else {
                WeatherGaugeDays(layout: layout, dayNumbers: dayNumbers, chosenDayIndex: chosenDayIndex)
                    .transition(.blurReplace)
            }

            // Blended outside the transition, so the dots blend with what's
            // behind as they blur in and out too, rather than only once
            // they're in.
            ZStack {
                if isLive {
                    ForEach(
                        [WeatherGaugeScale.startAngle, WeatherGaugeScale.startAngle + WeatherGaugeScale.sweep],
                        id: \.degrees
                    ) { angle in
                        Circle()
                            .fill(.white)
                            .opacity(0.25)
                            .frame(width: layout.endDotDiameter, height: layout.endDotDiameter)
                            .placed(at: angle, radius: layout.labelRadius)
                            .transition(.blurReplace)
                    }
                }
            }
            .blendMode(.plusLighter)

            // Turned to the pressure as the ring is, and kept to the arc, so
            // near either end the light stops where the arc does.
            ZStack {
                if let trend = reading?.trend {
                    PressureArcGlow(trend: trend, layout: layout)
                        .transition(.opacity)
                }
            }
            .frame(width: layout.arcDiameter, height: layout.arcDiameter)
            .animation(.smooth, value: pressure != nil)
            .rotationEffect(markerAngle)
            .animation(nil, value: pressure != nil)
            .mask {
                Self.band(ringWidth: layout.ringWidth)
                    .frame(width: layout.arcDiameter, height: layout.arcDiameter)
            }
            .blendMode(.plusLighter)

            // All the way around while the barometer's on, which has no
            // chart to leave the bottom to.
            WeatherGaugeLines(layout: layout, isClosed: isLive)

            WeatherGaugeMarker(
                layout: layout,
                angle: markerAngle,
                isShown: pressure != nil,
                // White would wash out on the glass's tint.
                color: isLive ? .black : .white
            )
        }
        .frame(width: layout.diameter, height: layout.diameter)
        .onChange(of: markerAngle, initial: true) { _, angle in
            lastMarkerAngle = angle
        }
    }

    /// The arc `ringWidth` wide, from its start to its end, its ends round,
    /// in a frame as wide as it is.
    static func band(ringWidth: CGFloat) -> some Shape {
        Circle()
            .inset(by: ringWidth / 2)
            // A circle's path starts at its right, a quarter turn past the
            // top.
            .rotation(WeatherGaugeScale.startAngle - .degrees(90))
            .trim(from: 0, to: WeatherGaugeScale.sweep.degrees / 360)
            .stroke(style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
    }

    /// `text` bent along the days' circle, over the top, or under the bottom
    /// turned to read left to right.
    private func printed(_ text: String, isAtBottom: Bool) -> some View {
        CurvedText(
            text: text,
            font: .system(size: layout.labelFontSize, weight: .semibold, design: .rounded),
            radius: layout.labelRadius,
            maxAngle: WeatherGaugeScale.sweep,
            isAtBottom: isAtBottom
        )
    }

    /// Like 51°30′N · 0°08′W, to the nearest minute of arc, or the app's name
    /// until the iPhone knows where it is.
    private static func coordinateText(_ coordinate: CLLocationCoordinate2D?) -> String {
        guard let coordinate else { return makerName }
        let latitude = degreesAndMinutes(coordinate.latitude, positive: "N", negative: "S")
        let longitude = degreesAndMinutes(coordinate.longitude, positive: "E", negative: "W")
        return "\(latitude) · \(longitude)"
    }

    /// `degrees` to the nearest minute of arc, then which side of the equator
    /// or prime meridian it's on.
    private static func degreesAndMinutes(_ degrees: Double, positive: String, negative: String) -> String {
        let minutes = Int((abs(degrees) * 60).rounded())
        // Just south or west of either reads as on it rather than 0°00′S.
        let side = degrees < 0 && minutes > 0 ? negative : positive
        return "\(minutes / 60)°" + String(format: "%02d′", minutes % 60) + side
    }
}

private extension WeatherGaugeLayout {
    /// The dots out from the arc's ends while the barometer's on, marking
    /// the lowest and highest pressures it shows.
    var endDotDiameter: CGFloat { bandWidth * 0.3 }
}

/// Light along the arc either side of the pressure's ring, at the top of a
/// frame as wide as the arc for the gauge to turn to the pressure. It shows
/// which way the pressure's going too: while it rises or falls, the light
/// trails behind the ring, back the way the pressure came, as a comet's tail
/// does, and ends at the ring's middle ahead, rounded around the ring as the
/// arc's ends are; while it holds steady, it fades away as far both ways.
private struct PressureArcGlow: View {
    /// At the ring's middle, where it's brightest, on top of the arc's own.
    private static let opacity = 0.10

    let trend: PressureTrend
    let layout: WeatherGaugeLayout

    var body: some View {
        let glow = trend.glow

        ZStack {
            RingGlow(
                bandWidth: layout.ringWidth,
                opacity: Self.opacity,
                reach: glow.reach,
                counterclockwiseLength: glow.lower,
                clockwiseLength: glow.higher
            )

            // The arc's own color inside the ring, so the ring stands out
            // from the light around it. White rather than the foreground
            // style, which on the sheet's glass is drawn without the blend
            // mode, and would show rather than cut.
            Circle()
                .fill(.white)
                .frame(width: layout.markerDiameter, height: layout.markerDiameter)
                .offset(y: -layout.arcRadius)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
    }
}

/// The pressure over its unit, in the middle of the gauge.
private struct PressureCenter: View {
    /// Nil until the weather comes in, and on a day the forecast's hours
    /// don't cover.
    let reading: PressureReading?
    let unit: PressureUnit
    let isLoading: Bool
    /// Scaled with the gauge.
    let pressureFontSize: CGFloat
    let unitFontSize: CGFloat

    @Environment(\.locale) private var locale

    var body: some View {
        let pressureFont = Font.system(size: pressureFontSize, weight: .medium, design: .rounded).monospacedDigit()

        ZStack {
            if let pressure = reading?.pressure {
                VStack(spacing: 0) {
                    Text(unit.number(pressure))
                        .font(pressureFont)
                        .contentTransition(.numericText(value: pressure.converted(to: .hectopascals).value))
                    Text(unit.localizedSymbol)
                        .font(.system(size: unitFontSize, weight: .medium))
                }
                .transition(.blurReplace)
            } else if isLoading {
                ProgressView()
                    .transition(.blurReplace)
            } else {
                Text(verbatim: "--")
                    .font(pressureFont)
                    .transition(.blurReplace)
            }
        }
        .foregroundStyle(.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pressure")
        .accessibilityValue(accessibilityValue)
    }

    /// With which way it's going: the symbol under the arc is hidden from
    /// VoiceOver.
    private var accessibilityValue: String {
        guard let reading else { return "" }
        let pressure = reading.pressure.converted(to: unit.unit).formatted(
            Measurement<UnitPressure>.FormatStyle(
                width: .wide,
                locale: locale,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(unit.fractionDigits))
            )
        )
        guard let trend = reading.trend else { return pressure }
        return "\(pressure), \(trend.displayName)"
    }
}

/// Which way the pressure is going, just above the chart.
private struct PressureTrendSymbol: View {
    /// Nil until the weather comes in, and on a day the forecast's hours
    /// don't cover.
    let trend: PressureTrend?

    var body: some View {
        ZStack {
            // As tall as the arrows whichever shows, so the flatter equals
            // sign sits as far down as they do.
            Image(systemName: "arrow.up")
                .hidden()
            if let trend {
                Image(systemName: trend.symbolName)
                    .contentTransition(.symbolEffect(.replace))
                    .transition(.blurReplace)
            }
        }
        .font(.headline)
        .foregroundStyle(.primary)
        .blendMode(.plusLighter)
        .accessibilityHidden(true)
    }
}

private extension PressureTrend {
    /// How far a day's pressure goes either way, in hectopascals, and still
    /// holds steady.
    static let steadyDayChange = 1.0

    /// Which way a day's pressure goes, changing by `change` hectopascals
    /// over the day.
    init(dayChange change: Double) {
        if change > Self.steadyDayChange {
            self = .rising
        } else if change < -Self.steadyDayChange {
            self = .falling
        } else {
            self = .steady
        }
    }

    /// The light either side of the pressure's ring, in degrees around the
    /// gauge: how far from the ring's middle it would reach either way
    /// before it's faded away, and how far it goes toward lower pressures and
    /// toward higher ones before it ends. While the pressure rises or falls,
    /// a long way back the way it came, and ahead, only to the ring's middle;
    /// while it holds, as far both ways as it reaches.
    var glow: (reach: Double, lower: Double, higher: Double) {
        switch self {
        case .rising: (100, 100, 0)
        case .falling: (100, 0, 100)
        case .steady: (48, 48, 48)
        @unknown default: (48, 48, 48)
        }
    }

    /// As the pressure card names it.
    var displayName: String {
        switch self {
        case .rising: String(localized: "Rising")
        case .falling: String(localized: "Falling")
        case .steady: String(localized: "Steady")
        @unknown default: description
        }
    }
}

private extension PressureUnit {
    /// A pressure in this unit to its usual decimal places, without the unit.
    func number(_ pressure: Measurement<UnitPressure>) -> String {
        pressure.converted(to: unit).value.formatted(.number.precision(.fractionLength(fractionDigits)))
    }
}
