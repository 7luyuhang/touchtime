//
//  UVIndexGaugeView.swift
//  touchtime
//
//  A city's UV index on a gauge, drawn like the watch's UV Index
//  (touchtimeWatch/Views/CityUVIndexView.swift): an arc in the UV index's
//  colors, from 0 at the bottom left, clockwise over the top, to 11 at the
//  bottom right, with a sun on it at the index, and around it the forecast's
//  days, the chosen one on a pill. In the middle, the index, and below the
//  arc, over the date, the chosen day's index hour by hour under how high
//  the index is.
//  Today's index is the one now, and a finger along the days moves the pill
//  to each day after it, as far as the forecast goes, for the highest it
//  gets that day.
//

import SwiftUI
import WeatherKit

struct UVIndexGaugeView: View {
    /// Now.
    let date: Date
    /// The city's, which its days are midnights in.
    let timeZone: TimeZone
    /// What the city's weather is looked up by.
    let cityIdentifier: String
    /// The app's date style, for `Date.formattedDate(style:)`.
    let dateStyle: String
    /// How many days after today the pill is on.
    @Binding var daysAhead: Int

    @EnvironmentObject private var weatherManager: WeatherManager
    /// Whether the weather has been asked for, and has come in or failed to.
    @State private var loadAttempted = false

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
        let uvIndex = chosenDayIndex == 0 ? weather?.uvIndex.value : chosenDay?.uvIndex
        let chartSamples = chosenDay.flatMap { day in
            forecastHours.flatMap { forecastHours in
                DayLineChart.Samples(
                    hourly: WeatherGaugeForecast.hourlyValues(forecastHours.hours) { Double($0.uvIndex.value) },
                    day: day.date,
                    calendar: forecast.calendar
                )
            }
        }
        // Today's until the days come in.
        let dayLabel = forecast.label(for: chosenDay?.date ?? date, dateStyle: dateStyle)

        WeatherGaugeStage(caption: dayLabel) { layout, chartOffset in
            ZStack {
                UVIndexGauge(
                    layout: layout,
                    uvIndex: uvIndex,
                    dayNumbers: forecast.dayNumbers,
                    chosenDayIndex: chosenDayIndex
                )
                .accessibilityHidden(true)

                UVIndexCenter(
                    uvIndex: uvIndex,
                    isLoading: weather == nil && !loadAttempted,
                    fontSize: layout.holeDiameter * 0.36
                )
                .frame(width: layout.holeDiameter * 0.80)
                .frame(width: layout.holeDiameter, height: layout.holeDiameter)

                // How high the index is over the chart, under the arc's
                // ends: in the bottom of the gauge's circle rather than in
                // a row of their own, which would shrink the gauge and its
                // arc.
                VStack(spacing: layout.chartLineWidth) {
                    UVIndexCategoryLabel(uvIndex: uvIndex)
                        // Smaller at the largest text sizes rather than
                        // running into the arc's ends.
                        .frame(maxHeight: layout.labelRoom, alignment: .bottom)
                    DayLineChart(
                        samples: chartSamples,
                        // The gauge's, in its colors.
                        scale: 0...Double(UVIndexScale.highestIndex),
                        colors: UVIndexScale.colors,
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

                WeatherGaugeDayPicker(
                    layout: layout,
                    dayCount: forecast.days.count,
                    daysAhead: $daysAhead,
                    dayLabel: dayLabel
                )
            }
        }
        .animation(.smooth, value: weather?.date)
        .animation(.smooth, value: forecastHours?.fetchDate)
        .animation(.smooth, value: chosenDayIndex)
        // Every quarter hour, in case the weather has gone stale.
        .task(id: Int(date.timeIntervalSinceReferenceDate / 900)) {
            await weatherManager.getWeather(for: cityIdentifier)
            loadAttempted = true
            await weatherManager.getForecastHours(for: cityIdentifier, timeZone: timeZone)
        }
    }
}

/// Where the indexes go around the gauge: from 0 at its start to 11 at its
/// end.
private enum UVIndexScale {
    /// The gauge's last index, where any higher sits too.
    static let highestIndex = 11
    /// The UV index complication's colors, from the gauge's start to its end.
    static let colors: [Color] = [.green, .yellow, .orange, .red, .purple]

    static func angle(index: Int) -> Angle {
        WeatherGaugeScale.angle(along: Double(min(max(index, 0), highestIndex)) / Double(highestIndex))
    }
}

/// The forecast's days around the outside of the arc, the chosen one cut out
/// of a pill, inside a border; the arc in the UV index's colors from the
/// gauge's start to its end; and on it, at the index, a sun outlined like
/// the daylight ring's by night. Below the arc's ends its edge and the
/// border fade away.
private struct UVIndexGauge: View {
    let layout: WeatherGaugeLayout
    /// Nil until the weather comes in.
    let uvIndex: Int?
    /// Each of the forecast's days from today, by its day of the month.
    let dayNumbers: [Int]
    let chosenDayIndex: Int

    var body: some View {
        ZStack {
            WeatherGaugeDays(layout: layout, dayNumbers: dayNumbers, chosenDayIndex: chosenDayIndex)

            Circle()
                .inset(by: layout.ringWidth / 2)
                // A circle's path starts at its right, a quarter turn past
                // the top.
                .rotation(WeatherGaugeScale.startAngle - .degrees(90))
                .trim(from: 0, to: WeatherGaugeScale.sweep.degrees / 360)
                .stroke(
                    AngularGradient(
                        colors: UVIndexScale.colors,
                        center: .center,
                        startAngle: WeatherGaugeScale.startAngle - .degrees(90),
                        endAngle: WeatherGaugeScale.startAngle + WeatherGaugeScale.sweep - .degrees(90)
                    ),
                    style: StrokeStyle(lineWidth: layout.ringWidth, lineCap: .round)
                )
                .frame(width: layout.arcDiameter, height: layout.arcDiameter)

            WeatherGaugeLines(layout: layout)

            WeatherGaugeMarker(
                layout: layout,
                angle: UVIndexScale.angle(index: uvIndex ?? 0),
                isShown: uvIndex != nil
            )
        }
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// The index, in the middle of the gauge.
private struct UVIndexCenter: View {
    let uvIndex: Int?
    let isLoading: Bool
    /// The index's, scaled with the gauge.
    let fontSize: CGFloat

    var body: some View {
        let indexFont = Font.system(size: fontSize, weight: .medium, design: .rounded).monospacedDigit()

        ZStack {
            if let uvIndex {
                Text(uvIndex, format: .number)
                    .font(indexFont)
                    .contentTransition(.numericText(value: Double(uvIndex)))
                    .transition(.blurReplace)
            } else if isLoading {
                ProgressView()
                    .transition(.blurReplace)
            } else {
                Text(verbatim: "--")
                    .font(indexFont)
                    .transition(.blurReplace)
            }
        }
        .foregroundStyle(.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("UV Index")
        .accessibilityValue(accessibilityValue(for: uvIndex))
    }

    /// With how high it is: the label above the chart is hidden from
    /// VoiceOver.
    private func accessibilityValue(for uvIndex: Int?) -> String {
        guard let uvIndex else { return "" }
        return "\(uvIndex), \(UVIndex.ExposureCategory(index: uvIndex).displayName)"
    }
}

/// How high the index is, just above the chart.
private struct UVIndexCategoryLabel: View {
    /// Nil until the weather comes in.
    let uvIndex: Int?

    var body: some View {
        ZStack {
            if let uvIndex {
                Text(UVIndex.ExposureCategory(index: uvIndex).displayName)
                    .contentTransition(.numericText(value: Double(uvIndex)))
                    .transition(.blurReplace)
            }
        }
        // A little bigger than the date's under the chart.
        .font(.body.weight(.medium))
        .foregroundStyle(.primary)
        .blendMode(.plusLighter)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .accessibilityHidden(true)
    }
}

private extension UVIndex.ExposureCategory {
    /// The category WeatherKit puts `index` in.
    init(index: Int) {
        self = Self.allCases.first { $0.rangeValue.contains(index) } ?? .low
    }

    /// As the UV index card names them.
    var displayName: String {
        switch self {
        case .low: String(localized: "Low")
        case .moderate: String(localized: "Moderate")
        case .high: String(localized: "High")
        case .veryHigh: String(localized: "Very High")
        case .extreme: String(localized: "Extreme")
        }
    }
}
