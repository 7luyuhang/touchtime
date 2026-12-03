//
//  WatchCity.swift
//  touchtime
//
//  The saved cities the iPhone app sends to the Apple Watch app over
//  WatchConnectivity, and the keys they and the rest travel under.
//

import Foundation

/// A saved city as the watch shows it. The name is resolved on the iPhone,
/// custom names and localization included, so the watch doesn't need the
/// app's string catalog to show it.
struct WatchCity: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let timeZoneIdentifier: String
    /// The city's `WorldCities` identifier, when it isn't the one its time
    /// zone is named after: where its coordinates are looked up. Nil for the
    /// zone's own city, and missing from what an iPhone app from before
    /// those cities sends.
    let cityIdentifier: String?
}

extension WatchCity {
    init(_ clock: WorldClock) {
        self.init(
            id: clock.id,
            name: clock.localizedCityName,
            timeZoneIdentifier: clock.timeZoneIdentifier,
            cityIdentifier: clock.cityIdentifier == clock.timeZoneIdentifier ? nil : clock.cityIdentifier
        )
    }
}

nonisolated enum WatchSyncKeys {
    /// JSON-encoded `[WatchCity]`, in the iPhone's order.
    static let cities = "cities"
    /// JSON-encoded `[WatchCollection]`, in the iPhone's order.
    static let collections = "collections"
    /// The iPhone's date style: "Relative", "With Weekday" or "Date Only".
    static let dateStyle = "dateStyle"
    /// The iPhone's first day of the week, chosen in its Calendar settings:
    /// 1 = Sunday, 2 = Monday, ...
    static let firstWeekday = "firstWeekday"
    /// The iPhone app's temperature unit: true for Celsius, false for
    /// Fahrenheit.
    static let useCelsius = "useCelsius"
    /// The iPhone app's wind speed unit: a `WindSpeedUnit`'s raw value.
    static let windSpeedUnit = "windSpeedUnit"
    /// The iPhone app's pressure unit: a `PressureUnit`'s raw value.
    static let pressureUnit = "pressureUnit"
    /// JSON-encoded `[WatchCountdown]`, in the order the iPhone's countdown
    /// sheet lists them.
    static let countdowns = "countdowns"
    /// The largest unit switched on in the iPhone's countdown sheet's Time
    /// Display, which the countdowns count in: a `CountdownUnit`'s raw
    /// value.
    static let countdownUnit = "countdownUnit"
    /// JSON-encoded `[WatchRecentTimer]`, in the order the iPhone's timer
    /// sheet lists them under Recents.
    static let recentTimers = "recentTimers"
    /// The other way, in user info from the watch: a JSON-encoded
    /// `WatchRecentTimer` started there from its pickers, for the iPhone's
    /// Recents.
    static let startedTimer = "startedTimer"
    /// Or one removed from Recents there, for the iPhone's too.
    static let removedTimer = "removedTimer"
    /// Or a JSON-encoded `[WatchRecentTimer]`: all of Recents there, removed
    /// at once with Remove All, for the iPhone's too.
    static let removedAllTimers = "removedAllTimers"
    /// Or a JSON-encoded `WatchStopwatchRecord`: the time on the stopwatch
    /// and its laps when it was reset there, for the iPhone's Stopwatch
    /// records.
    static let finishedStopwatch = "finishedStopwatch"
}
