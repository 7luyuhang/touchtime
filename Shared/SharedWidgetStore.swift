//
//  SharedWidgetStore.swift
//  touchtime
//
//  Shares saved world clocks between the main app and the widget extension
//  through an App Group container.
//

import Foundation
import WeatherKit

enum SharedWidgetStore {
    nonisolated static let appGroupIdentifier = "group.com.time.touchtime"
    static let worldClocksKey = "savedWorldClocks"
    static let use24HourKey = "use24HourFormat"
    static let showWeatherKey = "showWeather"
    static let weatherConditionsKey = "widgetWeatherConditions"
    static let worldCitiesSelectedCityKey = "worldCitiesSelectedCityId"
    // What widgets remembered their city by before they went by the city's
    // identifier, each with the identifier of the city it stood for.
    static let legacyWidgetCityIdsKey = "legacyWidgetCityIds"
    static let analogClockShowScaleKey = "analogClockShowScale"
    static let analogClockShowUTCHandKey = "analogClockShowUTCHand"
    static let solarCurveShowSunKey = "solarCurveShowSun"
    // Calendar weekday numbering (1 = Sunday, 2 = Monday, ...), chosen in the
    // app's Calendar settings; Monday until the user picks another day.
    static let firstWeekdayKey = "firstWeekday"
    static let defaultFirstWeekday = 2
    // Same key the app's CountdownStore uses in standard defaults, mirrored
    // into the App Group for the Countdown widget.
    static let countdownsKey = "savedCountdowns"
    // The Countdown widget's kind, for targeted timeline reloads from the app.
    static let countdownWidgetKind = "CountdownWidget"
    // The languages picked for the app, in its About or in Settings, for the
    // widgets to show too; absent while the app follows the system's.
    nonisolated static let appLanguagesKey = "appLanguages"

    // Conditions older than this are ignored by the widget: the app may not
    // have been opened for a long time, and stale "rain" is worse than none.
    static let weatherConditionMaxAge: TimeInterval = 3 * 60 * 60

    struct StoredWeatherCondition: Codable {
        let conditionRawValue: String
        let fetchedAt: Date
        // What the condition's report measured, for the sky's color. Nil in
        // what a version from before these were kept has stored.
        var skyMeasurements: SkyColorGradient.Measurements? = nil
    }

    static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }

    // Widget side: read the user's saved cities.
    // When the app has no saved cities, fall back to London only.
    static func loadWorldClocks() -> [WorldClock] {
        if let data = sharedDefaults?.data(forKey: worldClocksKey),
           let clocks = try? JSONDecoder().decode([WorldClock].self, from: data),
           !clocks.isEmpty {
            return clocks
        }
        return [WorldClock(cityName: "London", timeZoneIdentifier: "Europe/London")]
    }

    // Widget side: the saved city a widget remembers as `id`, or nil when the
    // city is no longer in the list. That id is the city's identifier: a
    // rename leaves it alone, and a city that was removed and added back has
    // the same one again.
    static func worldClock(forWidgetCityId id: String, in clocks: [WorldClock]) -> WorldClock? {
        if let clock = clocks.first(where: { $0.cityIdentifier == id }) {
            return clock
        }
        // A widget set up before that remembers "<cityName>|<timeZoneIdentifier>"
        // instead, with the name the city had then. `syncFromApp` kept which
        // city each of those stood for; one it has no record of is the city
        // that goes by that name now, or that was added under it and renamed
        // since.
        if let cityIdentifier = sharedDefaults?.dictionary(forKey: legacyWidgetCityIdsKey)?[id] as? String,
           let clock = clocks.first(where: { $0.cityIdentifier == cityIdentifier }) {
            return clock
        }
        return clocks.first { "\($0.cityName)|\($0.timeZoneIdentifier)" == id }
            ?? clocks.first { "\($0.originalCityName)|\($0.timeZoneIdentifier)" == id }
    }

    static func use24HourFormat() -> Bool {
        sharedDefaults?.bool(forKey: use24HourKey) ?? false
    }

    // Widget side: the user's saved countdowns; empty until the app has
    // synced them (or when there are none).
    static func loadCountdowns() -> [CountdownItem] {
        guard let data = sharedDefaults?.data(forKey: countdownsKey),
              let items = try? JSONDecoder().decode([CountdownItem].self, from: data) else {
            return []
        }
        return items
    }

    // App side: mirror the encoded countdown list into the shared container.
    static func saveCountdowns(_ data: Data) {
        sharedDefaults?.set(data, forKey: countdownsKey)
    }

    // Widget side: complication customisations chosen in the app, so widgets
    // always render the same Analog Clock / Solar Curve as the app itself.
    static func analogClockShowScale() -> Bool {
        sharedDefaults?.bool(forKey: analogClockShowScaleKey) ?? false
    }

    static func analogClockShowUTCHand() -> Bool {
        sharedDefaults?.bool(forKey: analogClockShowUTCHandKey) ?? false
    }

    static func solarCurveShowSun() -> Bool {
        sharedDefaults?.bool(forKey: solarCurveShowSunKey) ?? false
    }

    // Widget side: first day of the week, so the Moon Calendar widget lays
    // out its weeks like the app's moon calendar. Falls back to Monday until
    // the app has synced a value.
    static func firstWeekday() -> Int {
        let weekday = sharedDefaults?.integer(forKey: firstWeekdayKey) ?? 0
        return (1...7).contains(weekday) ? weekday : defaultFirstWeekday
    }

    // Widget side: which city drives the medium widget's sky background.
    static func worldCitiesSelectedCityId() -> String? {
        sharedDefaults?.string(forKey: worldCitiesSelectedCityKey)
    }

    static func setWorldCitiesSelectedCityId(_ id: String) {
        sharedDefaults?.set(id, forKey: worldCitiesSelectedCityKey)
    }

    // Widget side: the languages picked for the app, nil while it follows
    // the system's. Read wherever a string is, not just on the main actor.
    nonisolated static func appLanguages() -> [String]? {
        UserDefaults(suiteName: appGroupIdentifier)?.stringArray(forKey: appLanguagesKey)
    }

    // Widget side: whether the user has weather enabled in the app. Widgets
    // only paint weather skies (and fetch conditions) when this is on, so
    // they always match what the app itself would show.
    static func showWeather() -> Bool {
        guard let shared = sharedDefaults else { return false }
        if shared.object(forKey: showWeatherKey) == nil {
            // Key not synced yet (app not opened since it was added): infer
            // from whether the app ever cached conditions, which only
            // happens with weather enabled.
            return shared.data(forKey: weatherConditionsKey) != nil
        }
        return shared.bool(forKey: showWeatherKey)
    }

    // Widget side: latest known weather condition for a city, or nil when
    // weather is disabled in the app or nothing fresh enough is stored.
    static func weatherCondition(for timeZoneIdentifier: String) -> WeatherCondition? {
        weatherCondition(for: timeZoneIdentifier, maxAge: weatherConditionMaxAge)
    }

    static func weatherCondition(for timeZoneIdentifier: String, maxAge: TimeInterval) -> WeatherCondition? {
        guard showWeather(),
              let stored = loadStoredWeatherConditions()[timeZoneIdentifier],
              Date().timeIntervalSince(stored.fetchedAt) < maxAge else {
            return nil
        }
        return WeatherCondition(rawValue: stored.conditionRawValue)
    }

    // Widget side: what the report that gave a city's weather as `condition`
    // measured, for `SkyColorGradient.measurementsLookup`. Nil once the
    // stored weather has moved on to another condition, or gone stale.
    static func skyMeasurements(for timeZoneIdentifier: String, condition: WeatherCondition) -> SkyColorGradient.Measurements? {
        guard showWeather(),
              let stored = loadStoredWeatherConditions()[timeZoneIdentifier],
              stored.conditionRawValue == condition.rawValue,
              Date().timeIntervalSince(stored.fetchedAt) < weatherConditionMaxAge else {
            return nil
        }
        return stored.skyMeasurements
    }

    // App side: merge freshly fetched conditions into the shared container so
    // cities fetched at different times don't overwrite each other.
    static func saveWeatherConditions(_ conditions: [String: StoredWeatherCondition]) {
        guard let shared = sharedDefaults else { return }
        var merged = loadStoredWeatherConditions()
        for (identifier, condition) in conditions {
            merged[identifier] = condition
        }
        merged = merged.filter {
            Date().timeIntervalSince($0.value.fetchedAt) < weatherConditionMaxAge
        }
        if let data = try? JSONEncoder().encode(merged) {
            shared.set(data, forKey: weatherConditionsKey)
        }
    }

    private static func loadStoredWeatherConditions() -> [String: StoredWeatherCondition] {
        guard let data = sharedDefaults?.data(forKey: weatherConditionsKey),
              let conditions = try? JSONDecoder().decode([String: StoredWeatherCondition].self, from: data) else {
            return [:]
        }
        return conditions
    }

    // App side: mirror standard defaults into the shared container
    static func syncFromApp() {
        guard let shared = sharedDefaults else { return }
        let standard = UserDefaults.standard
        // Ahead of the city list, which it reads as the widgets last saw it
        recordLegacyWidgetCityIds(in: shared)
        if let data = standard.data(forKey: worldClocksKey) {
            shared.set(data, forKey: worldClocksKey)
        }
        if let data = standard.data(forKey: countdownsKey) {
            shared.set(data, forKey: countdownsKey)
        }
        shared.set(standard.bool(forKey: use24HourKey), forKey: use24HourKey)
        shared.set(standard.bool(forKey: showWeatherKey), forKey: showWeatherKey)
        shared.set(standard.bool(forKey: analogClockShowScaleKey), forKey: analogClockShowScaleKey)
        shared.set(standard.bool(forKey: analogClockShowUTCHandKey), forKey: analogClockShowUTCHandKey)
        shared.set(standard.bool(forKey: solarCurveShowSunKey), forKey: solarCurveShowSunKey)
        shared.set(standard.object(forKey: firstWeekdayKey) as? Int ?? defaultFirstWeekday, forKey: firstWeekdayKey)
        // The app's own, which About and Settings set, and not the system's
        // that standard defaults fall back on
        let appLanguages = Bundle.main.bundleIdentifier
            .flatMap { standard.persistentDomain(forName: $0)?["AppleLanguages"] }
        shared.set(appLanguages, forKey: appLanguagesKey)
    }

    // App side, once: which city each "<cityName>|<timeZoneIdentifier>" stands
    // for, in the list as the widgets last saw it. A widget set up while
    // those were the ids still remembers its city by one, and used to lose
    // the city as soon as it was renamed; with this it keeps to its city
    // through any rename to come.
    private static func recordLegacyWidgetCityIds(in shared: UserDefaults) {
        guard shared.object(forKey: legacyWidgetCityIdsKey) == nil else { return }
        let clocks = shared.data(forKey: worldClocksKey)
            .flatMap { try? JSONDecoder().decode([WorldClock].self, from: $0) } ?? []
        // Of two cities with the same id, a widget showed the first
        let cityIdentifiers = Dictionary(
            clocks.map { ("\($0.cityName)|\($0.timeZoneIdentifier)", $0.cityIdentifier) },
            uniquingKeysWith: { first, _ in first }
        )
        shared.set(cityIdentifiers, forKey: legacyWidgetCityIdsKey)
    }
}
