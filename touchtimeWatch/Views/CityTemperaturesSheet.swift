//
//  CityTemperaturesSheet.swift
//  touchtimeWatch
//

import SwiftUI
import WeatherKit

/// Every one of Conditions' days, its low and high either side of a bar, as
/// in the Weather app's forecast: each bar spans the days' lowest temperature
/// to their highest, so the days compare at a glance, and is colored from the
/// day's low to its high as the ring's arc is, today's dotted at the
/// temperature now. The day the Digital Crown had turned to is lit up.
struct CityTemperaturesSheet: View {
    let date: Date
    let timeZone: TimeZone
    /// The city's identifier when it isn't the one `timeZone` is named
    /// after: what its place is looked up by.
    var cityIdentifier: String? = nil
    /// The iPhone app's temperature unit: Celsius, or Fahrenheit when false.
    let useCelsius: Bool
    /// In days after today.
    let chosenDay: Int

    @Environment(WatchWeatherStore.self) private var weatherStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    private var placeIdentifier: String {
        cityIdentifier ?? timeZone.identifier
    }

    var body: some View {
        let weather = weatherStore.weather[placeIdentifier]
        let days = weather?.ringDays(from: date, in: timeZone) ?? []
        let temperature = weather?.current.temperature
        let span = TemperatureSpan(days: days, temperature: temperature)
        let gradient = TemperatureColors.gradient(from: span.lowest, to: span.highest)
        let lows = days.map { $0.lowTemperature.degrees(useCelsius: useCelsius) }
        let highs = days.map { $0.highTemperature.degrees(useCelsius: useCelsius) }
        let weekday = Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated)

        NavigationStack {
            DetailSheetPage {
                ForEach(days.indices, id: \.self) { index in
                    let day = days[index]
                    let isToday = calendar.isDate(day.date, inSameDayAs: date)
                    let name = isToday ? String(localized: "Today") : day.date.formatted(weekday)

                    if index > 0 {
                        Divider()
                    }
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            Text(name)
                                .foregroundStyle(index == chosenDay ? .primary : .secondary)
                                .blendMode(.plusLighter)
                            Spacer(minLength: 8)
                            if let chance = precipitationChance(day) {
                                Text(chance)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.cyan)
                            }
                            Image(systemName: day.condition.icon)
                                .symbolRenderingMode(.multicolor)
                        }

                        HStack(spacing: 6) {
                            ColumnText(lows[index], column: lows)
                                .foregroundStyle(.secondary)
                                .blendMode(.plusLighter)
                            TemperatureBar(
                                low: span.fraction(day.lowTemperature),
                                high: span.fraction(day.highTemperature),
                                now: isToday ? temperature.map(span.fraction) : nil,
                                gradient: gradient
                            )
                            ColumnText(highs[index], column: highs)
                        }
                    }
                    .font(.body)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(name)
                    .accessibilityValue(
                        [day.condition.displayName, precipitationChance(day), lows[index], highs[index]]
                            .compactMap { $0 }
                            .joined(separator: ", ")
                    )
                    .accessibilityAddTraits(index == chosenDay ? .isSelected : [])
                }
            }
            .navigationTitle("Temperature")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") {
                        dismiss()
                    }
                }
            }
        }
    }

    /// The city's, which the forecast's days are midnights in.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Under rain, how likely it is, in whole percent as Conditions shows it,
    /// and only where there's any.
    private func precipitationChance(_ day: CityWeather.Day) -> String? {
        guard day.condition.isRainy, (day.precipitationChance * 100).rounded() >= 1 else { return nil }
        return day.precipitationChance.formatted(.percent.precision(.fractionLength(0)))
    }
}

/// `text` at the trailing edge of a column as wide as the widest of
/// `column`, so every day's bar starts and ends where the others' do.
private struct ColumnText: View {
    let text: String
    let column: [String]

    init(_ text: String, column: [String]) {
        self.text = text
        self.column = column
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            ForEach(column.indices, id: \.self) { index in
                Text(column[index])
                    .hidden()
            }
            Text(text)
        }
    }
}

/// A day's low to its high along a track from the days' lowest temperature
/// to their highest, as the chosen day's is along the ring's arc: round at
/// each end, colored for each temperature along it, and on today's, a dot at
/// the temperature now in a ring cut out of the bar, so the sky rings it
/// evenly.
private struct TemperatureBar: View {
    private static let thickness: CGFloat = 5

    /// How far the day's low, its high and the temperature now are from the
    /// lowest temperature to the highest, from 0 to 1.
    let low: Double
    let high: Double
    let now: Double?
    /// From the lowest temperature's color to the highest's.
    let gradient: Gradient

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            // Temperatures go between the middles of the bar's round ends, as
            // they go between the arc's round caps.
            let length = max(width - Self.thickness, 0)
            let inset = width > 0 ? Self.thickness / 2 / width : 0

            ZStack(alignment: .leading) {
                // Lighter where the sky is, as the arc's track is, but on its
                // own, since the color on it would wash out.
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.10))
                    dot(length: length, isHole: true)
                }
                .compositingGroup()
                .blendMode(.plusLighter)

                ZStack(alignment: .leading) {
                    LinearGradient(
                        gradient: gradient,
                        startPoint: UnitPoint(x: inset, y: 0.5),
                        endPoint: UnitPoint(x: 1 - inset, y: 0.5)
                    )
                    .mask(alignment: .leading) {
                        Capsule()
                            .frame(width: max(high - low, 0) * length + Self.thickness)
                            .offset(x: low * length)
                    }
                    dot(length: length, isHole: false)
                }
                .compositingGroup()
            }
        }
        .frame(height: Self.thickness)
    }

    /// Today's dot, as on the arc, or for the track's layer, only its hole.
    @ViewBuilder
    private func dot(length: CGFloat, isHole: Bool) -> some View {
        if let now {
            Circle()
                .fill(.white)
                .blendMode(isHole ? .destinationOut : .normal)
                .background {
                    Circle()
                        .stroke(lineWidth: Self.thickness * 0.75)
                        .blendMode(.destinationOut)
                }
                .frame(width: Self.thickness * 1.5, height: Self.thickness * 1.5)
                .offset(x: now * length + Self.thickness / 2 - Self.thickness * 0.75)
        }
    }
}

#Preview {
    let date = Date.now
    let today = Calendar.current.startOfDay(for: date)
    let forecast: [(high: Double, low: Double, condition: WeatherCondition, chance: Double)] = [
        (24, 15, .partlyCloudy, 0.1), (27, 17, .clear, 0), (29, 19, .mostlyClear, 0),
        (22, 14, .rain, 0.7), (19, 11, .drizzle, 0.4), (17, 9, .cloudy, 0.2),
        (21, 12, .partlyCloudy, 0), (25, 16, .clear, 0), (31, 20, .hot, 0)
    ]
    let days = forecast.enumerated().map { index, day in
        CityWeather.Day(
            date: Calendar.current.date(byAdding: .day, value: index, to: today)!,
            highTemperature: Measurement(value: day.high, unit: .celsius),
            lowTemperature: Measurement(value: day.low, unit: .celsius),
            condition: day.condition,
            precipitationChance: day.chance,
            precipitationAmount: Measurement(value: 0, unit: .millimeters),
            uvIndex: 5
        )
    }

    let weather = CityWeather(
        current: CityWeather.Conditions(
            temperature: Measurement(value: 18, unit: .celsius),
            condition: .partlyCloudy,
            isDaylight: true,
            precipitationChance: 0.1
        ),
        wind: CityWeather.Wind(
            direction: 200,
            speed: Measurement(value: 12, unit: .kilometersPerHour),
            gust: nil
        ),
        uvIndex: 5,
        pressure: Measurement(value: 1016, unit: .hectopascals),
        pressureTrend: .steady,
        humidity: CityWeather.Humidity(relative: 0.6, dewPoint: Measurement(value: 10, unit: .celsius)),
        hours: [:],
        hourlyUVIndexes: [:],
        hourlyPressures: [:],
        hourlyHumidities: [:],
        days: days,
        fetchDate: date
    )

    CityTemperaturesSheet(date: date, timeZone: .current, useCelsius: true, chosenDay: 0)
        .environment(WatchWeatherStore(weather: [TimeZone.current.identifier: weather]))
}
