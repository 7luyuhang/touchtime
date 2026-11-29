//
//  TouchTimeWatchWidgetBundle.swift
//  touchtimeWatchWidgetExtension
//

import SwiftUI
import WidgetKit

@main
struct TouchTimeWatchWidgetBundle: WidgetBundle {
    init() {
        // A widget's sky goes by what the weather the app stored for its
        // city measured, as the app's own skies do
        SkyColorGradient.measurementsLookup = { timeZoneIdentifier, condition in
            WatchWidgetStore.skyMeasurements(for: timeZoneIdentifier, condition: condition)
        }
    }

    var body: some Widget {
        CityCardWidget()
        CountdownCardWidget()
        TimerSmartStackWidget()
    }
}
