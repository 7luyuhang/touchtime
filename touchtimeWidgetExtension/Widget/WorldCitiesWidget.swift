//
//  WorldCitiesWidget.swift
//  touchtimeWidgetExtension
//
//  Medium widget: the first four saved cities side by side, each column
//  showing a configurable complication with name / time below. Tapping a
//  city repaints the whole background with that city's sky colours
//  (defaults to the first city).
//

import WidgetKit
import SwiftUI
import AppIntents
import WeatherKit

// MARK: - Configuration

struct WorldCitiesIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "World Cities"
    static let description = IntentDescription("Choose a complication to display.")

    @Parameter(title: "Complication", default: .analogClock)
    var complication: WidgetComplicationKind
}

// MARK: - Timeline

struct WorldCityItem: Identifiable {
    let id: String
    let cityName: String
    let timeZoneIdentifier: String
    /// What the city's weather, sky and sun are looked up by.
    let cityIdentifier: String

    init(id: String, cityName: String, timeZoneIdentifier: String, cityIdentifier: String) {
        self.id = id
        self.cityName = cityName
        self.timeZoneIdentifier = timeZoneIdentifier
        self.cityIdentifier = cityIdentifier
    }

    // Same stable id as CityEntity: the city's identifier
    init(clock: WorldClock) {
        self.init(
            id: clock.cityIdentifier,
            cityName: clock.localizedCityName,
            timeZoneIdentifier: clock.timeZoneIdentifier,
            cityIdentifier: clock.cityIdentifier
        )
    }
}

struct WorldCitiesEntry: TimelineEntry {
    let date: Date
    let cities: [WorldCityItem]
    let selectedCityId: String?
    let complication: WidgetComplicationKind
    let use24Hour: Bool
    var weatherCondition: WeatherCondition? = nil
    // Complication customisations mirrored from the app via the App Group
    var analogClockShowScale: Bool = false
    var analogClockShowUTCHand: Bool = false
    var solarCurveShowSun: Bool = false

    var selectedCity: WorldCityItem? {
        cities.first { $0.id == selectedCityId } ?? cities.first
    }
}

struct WorldCitiesProvider: AppIntentTimelineProvider {
    private struct ResolvedCities {
        let cities: [WorldCityItem]
        let selected: WorldCityItem?
    }

    // First four saved cities, plus the last tapped one if it still exists
    // in the list; otherwise (never tapped, or deleted in the app) the
    // selection defaults to the first city.
    private func resolveCities() -> ResolvedCities {
        let clocks = Array(SharedWidgetStore.loadWorldClocks().prefix(4))
        let selected = SharedWidgetStore.worldCitiesSelectedCityId().flatMap {
            SharedWidgetStore.worldClock(forWidgetCityId: $0, in: clocks)
        } ?? clocks.first
        return ResolvedCities(
            cities: clocks.map { WorldCityItem(clock: $0) },
            selected: selected.map { WorldCityItem(clock: $0) }
        )
    }

    private func makeEntry(
        for configuration: WorldCitiesIntent,
        resolved: ResolvedCities,
        date: Date,
        weatherCondition: WeatherCondition?
    ) -> WorldCitiesEntry {
        WorldCitiesEntry(
            date: date,
            cities: resolved.cities,
            selectedCityId: resolved.selected?.id,
            complication: configuration.complication,
            use24Hour: SharedWidgetStore.use24HourFormat(),
            weatherCondition: weatherCondition,
            analogClockShowScale: SharedWidgetStore.analogClockShowScale(),
            analogClockShowUTCHand: SharedWidgetStore.analogClockShowUTCHand(),
            solarCurveShowSun: SharedWidgetStore.solarCurveShowSun()
        )
    }

    func placeholder(in context: Context) -> WorldCitiesEntry {
        WorldCitiesEntry(
            date: Date(),
            cities: WorldClockData.defaultClocks.prefix(4).map { WorldCityItem(clock: $0) },
            selectedCityId: nil,
            complication: .analogClock,
            use24Hour: false
        )
    }

    func snapshot(for configuration: WorldCitiesIntent, in context: Context) async -> WorldCitiesEntry {
        // Snapshots must render fast: use the stored condition, no fetching.
        let resolved = resolveCities()
        let condition = resolved.selected.flatMap { SharedWidgetStore.weatherCondition(for: $0.cityIdentifier) }
        return makeEntry(for: configuration, resolved: resolved, date: Date(), weatherCondition: condition)
    }

    func timeline(for configuration: WorldCitiesIntent, in context: Context) async -> Timeline<WorldCitiesEntry> {
        let resolved = resolveCities()

        // Refresh all four cities per reload (not just the selected one) so a
        // tap on any city finds a fresh cached condition and repaints its
        // weather sky instantly, without waiting on WeatherKit.
        let conditions = await WidgetWeatherFetcher.conditions(for: resolved.cities.map(\.cityIdentifier))
        let condition = resolved.selected.flatMap { conditions[$0.cityIdentifier] }

        var calendar = Calendar.current
        calendar.timeZone = TimeZone.current

        // One entry per minute for the next hour, aligned to minute boundaries
        let now = Date()
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let start = calendar.date(from: components) ?? now

        var entries: [WorldCitiesEntry] = []
        for minuteOffset in 0..<60 {
            if let date = calendar.date(byAdding: .minute, value: minuteOffset, to: start) {
                entries.append(makeEntry(for: configuration, resolved: resolved, date: date, weatherCondition: condition))
            }
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: - View

struct WorldCitiesWidgetView: View {
    var entry: WorldCitiesEntry

    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        HStack(spacing: 8) {
            ForEach(entry.cities) { city in
                Button(intent: SelectWorldCityIntent(cityId: city.id)) {
                    WorldCityColumn(
                        city: city,
                        date: entry.date,
                        complication: entry.complication,
                        use24Hour: entry.use24Hour,
                        isSelected: city.id == entry.selectedCity?.id,
                        isPlaceholder: redactionReasons.contains(.placeholder),
                        analogClockShowScale: entry.analogClockShowScale,
                        analogClockShowUTCHand: entry.analogClockShowUTCHand,
                        solarCurveShowSun: entry.solarCurveShowSun
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .containerBackground(for: .widget) {
            // Sky of the selected city.
            WidgetSkyBackground(
                date: entry.date,
                timeZoneIdentifier: entry.selectedCity?.cityIdentifier ?? "Europe/London",
                weatherCondition: entry.weatherCondition
            )
        }
    }
}

private struct WorldCityColumn: View {
    let city: WorldCityItem
    let date: Date
    let complication: WidgetComplicationKind
    let use24Hour: Bool
    let isSelected: Bool
    let isPlaceholder: Bool
    let analogClockShowScale: Bool
    let analogClockShowUTCHand: Bool
    let solarCurveShowSun: Bool

    private static let clockSize: CGFloat = 68

    private var timeZone: TimeZone {
        TimeZone(identifier: city.timeZoneIdentifier) ?? .current
    }

    private var timeString: String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = use24Hour ? "HH:mm" : "h:mm"
        return formatter.string(from: date)
    }

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if isPlaceholder {
                    Circle()
                        .fill(.white.opacity(0.10))
                } else {
                    complicationView
                        .overlay {
                            Circle()
                                .strokeBorder(.white.opacity(0.10), lineWidth: 1.50)
                                .blendMode(.plusLighter)
                        }
                }
            }
            .frame(width: Self.clockSize, height: Self.clockSize)
            
            VStack(spacing: 0) {
                Text(city.cityName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    // A quarter of the widget is narrower than some names,
                    // Los Angeles among the default cities
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
                
                Text(timeString)
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()

                Circle()
                    .frame(width: 5, height: 5)
                    .padding(.top, 5)
                    .opacity(isSelected ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var complicationView: some View {
        let size = Self.clockSize
        switch complication {
        case .analogClock:
            AnalogClockView(
                date: date,
                size: size,
                timeZone: timeZone,
                showScale: analogClockShowScale,
                showUTCHand: analogClockShowUTCHand
            )
        case .sunPosition:
            SunPositionIndicator(date: date, timeZone: timeZone, size: size, cityIdentifier: city.cityIdentifier)
        case .sunriseSunset:
            SunriseSunsetIndicator(date: date, timeZone: timeZone, size: size, cityIdentifier: city.cityIdentifier)
        case .sunAzimuth:
            SunAzimuthIndicator(date: date, timeZone: timeZone, size: size, cityIdentifier: city.cityIdentifier)
        case .solarCurve:
            SolarCurve(date: date, timeZone: timeZone, size: size, showSun: solarCurveShowSun, cityIdentifier: city.cityIdentifier)
        }
    }
}

// MARK: - Widget

struct WorldCitiesWidget: Widget {
    static let kind = "WorldCitiesWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: WorldCitiesIntent.self,
            provider: WorldCitiesProvider()
        ) { entry in
            WorldCitiesWidgetView(entry: entry)
                .widgetURL(.widgetTap)
                .widgetLanguage()
        }
        .configurationDisplayName("World Cities")
        .description("Shows four cities at a glance. Tap one to switch the sky background.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}
