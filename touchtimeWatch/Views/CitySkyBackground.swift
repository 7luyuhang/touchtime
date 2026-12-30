//
//  CitySkyBackground.swift
//  touchtimeWatch
//

import SwiftUI

/// The sky over a city at `date`, stars and all, as the iPhone app shows it,
/// in rain's grays while it's raining there now.
struct CitySkyBackground: View {
    let date: Date
    let timeZone: TimeZone
    /// The city's identifier when it isn't the one `timeZone` is named
    /// after: what its place is looked up by.
    var cityIdentifier: String? = nil
    /// How many stars show at night.
    var starCount = 25

    @Environment(WatchWeatherStore.self) private var weatherStore

    private var placeIdentifier: String {
        cityIdentifier ?? timeZone.identifier
    }

    var body: some View {
        let sky = SkyColorGradient(
            date: date,
            timeZoneIdentifier: placeIdentifier,
            weatherCondition: weatherStore.weather[placeIdentifier]?.current.condition
        )

        GeometryReader { geometry in
            ZStack {
                Rectangle()
                    .fill(sky.linearGradientOverBlack(opacity: 0.65))
                    .animation(.easeInOut(duration: 0.5), value: sky.animationValue)

                if sky.starOpacity > 0 {
                    StarsView(starCount: starCount)
                        .opacity(sky.starOpacity)
                        .blendMode(.plusLighter)
                        .animation(.easeInOut(duration: 0.5), value: sky.starOpacity)
                }
            }
            // Only for its colors and stars, never its size: opening the app
            // after a while, the sky can be laid out anew just as the time
            // jumps, and would grow out of the top-left corner.
            .transaction(value: geometry.size) { $0.disablesAnimations = true }
        }
        // Every quarter hour, in case the weather has gone stale.
        .onChange(of: Int(date.timeIntervalSinceReferenceDate / 900), initial: true) {
            weatherStore.update(for: timeZone, cityIdentifier: placeIdentifier)
        }
        .onChange(of: placeIdentifier) {
            weatherStore.update(for: timeZone, cityIdentifier: placeIdentifier)
        }
    }
}
