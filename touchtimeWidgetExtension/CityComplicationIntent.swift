//
//  CityComplicationIntent.swift
//  touchtimeWidgetExtension
//
//  Widget configuration: pick a city and a complication to display.
//

import AppIntents
import WidgetKit

// Complications available in the widget (only ones that don't need live weather data)
enum WidgetComplicationKind: String, AppEnum {
    case analogClock
    case sunPosition
    case sunriseSunset
    case sunAzimuth
    case solarCurve

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Complication")

    static let caseDisplayRepresentations: [WidgetComplicationKind: DisplayRepresentation] = [
        .analogClock: "Analog Clock",
        .sunPosition: "Sun Elevation",
        .sunriseSunset: "Sunrise & Sunset",
        .sunAzimuth: "Sun Azimuth",
        .solarCurve: "Solar Curve"
    ]
}

struct CityEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "City")
    static let defaultQuery = CityQuery()

    // Stable id: the city's identifier, which a rename doesn't change. In a
    // widget set up before cities went by it: "<cityName>|<timeZoneIdentifier>"
    var id: String
    var cityName: String
    var timeZoneIdentifier: String
    /// What the city's weather, sky and sun are looked up by:
    /// `timeZoneIdentifier`, unless the city is another one in that zone.
    var cityIdentifier: String

    init(id: String, cityName: String, timeZoneIdentifier: String, cityIdentifier: String? = nil) {
        self.id = id
        self.cityName = cityName
        self.timeZoneIdentifier = timeZoneIdentifier
        self.cityIdentifier = cityIdentifier ?? timeZoneIdentifier
    }

    init(clock: WorldClock) {
        self.init(
            id: clock.cityIdentifier,
            cityName: clock.localizedCityName,
            timeZoneIdentifier: clock.timeZoneIdentifier,
            cityIdentifier: clock.cityIdentifier
        )
    }

    // Reconstruct from a stored id when the city no longer exists in saved clocks
    init?(id: String) {
        let parts = id.split(separator: "|", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            // "<cityName>|<timeZoneIdentifier>"
            self.init(id: id, cityName: parts[0], timeZoneIdentifier: parts[1])
        } else {
            // A city identifier, which ends in the city's name
            let unnamed = WorldClock(cityName: "", cityIdentifier: id)
            guard TimeZone(identifier: unnamed.timeZoneIdentifier) != nil else { return nil }
            self.init(clock: WorldClock(cityName: unnamed.originalCityName, cityIdentifier: id))
        }
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(cityName)")
    }
}

struct CityQuery: EntityQuery {
    private func allCities() -> [CityEntity] {
        SharedWidgetStore.loadWorldClocks().map { CityEntity(clock: $0) }
    }

    private func cities(withIds identifiers: [String]) -> [CityEntity] {
        let clocks = SharedWidgetStore.loadWorldClocks()
        return identifiers.compactMap { id -> CityEntity? in
            guard let clock = SharedWidgetStore.worldClock(forWidgetCityId: id, in: clocks) else {
                return CityEntity(id: id)
            }
            // Under the id it was asked for, which a widget set up before
            // cities went by their identifiers has in the older form
            var city = CityEntity(clock: clock)
            city.id = id
            return city
        }
    }

    func entities(for identifiers: [String]) async throws -> [CityEntity] {
        cities(withIds: identifiers)
    }

    func suggestedEntities() async throws -> [CityEntity] {
        allCities()
    }

    func defaultResult() async -> CityEntity? {
        allCities().first
    }
}

struct CityComplicationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "City Time"
    static let description = IntentDescription("Choose a city and a complication to display.")

    @Parameter(title: "City")
    var city: CityEntity?

    @Parameter(title: "Complication", default: .sunriseSunset)
    var complication: WidgetComplicationKind
}
