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

extension URL {
    /// What a tap on a widget opens the app with. Without a URL the tap
    /// continues a user activity, and for that iOS shows the launch screen
    /// before the app; with one it zooms into the app's last screen, as from
    /// the app's icon. The app ignores the URL.
    static let widgetTap = URL(string: "touchtime://widget")!
}
