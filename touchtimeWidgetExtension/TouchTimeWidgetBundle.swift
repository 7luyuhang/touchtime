//
//  TouchTimeWidgetBundle.swift
//  touchtimeWidgetExtension
//

import WidgetKit
import SwiftUI

@main
struct TouchTimeWidgetBundle: WidgetBundle {
    init() {
        // A widget's sky goes by what the weather stored for its city
        // measured, as the app's own skies do
        SkyColorGradient.measurementsLookup = { timeZoneIdentifier, condition in
            SharedWidgetStore.skyMeasurements(for: timeZoneIdentifier, condition: condition)
        }
    }

    var body: some Widget {
        CityComplicationWidget()
        DaylightWidget()
        MoonPhaseWidget()
        MoonCalendarWidget()
        WorldCitiesWidget()
        TerminatorWidget()
        CountdownWidget()
        TimerLiveActivity()
        StopwatchLiveActivity()
        CameraControl()
    }
}
