//
//  ComplicationOverlayView.swift
//  touchtime
//
//  Created on 12/03/2026.
//

import SwiftUI

struct ComplicationDisplayOptions: Equatable {
    let showAnalogClock: Bool
    let analogClockShowScale: Bool
    let showSunPosition: Bool
    let showWeatherCondition: Bool
    let showTemperatureIndicator: Bool
    let showTemperatureRange: Bool
    let showUVIndex: Bool
    let showWindDirection: Bool
    let showWindSpeed: Bool
    let showPressure: Bool
    let showSunAzimuth: Bool
    let showMoonAzimuth: Bool
    let showMoonSunAzimuth: Bool
    let showSunriseSunset: Bool
    let showDaylight: Bool
    let showTimeOverlay: Bool
    let showSolarCurve: Bool
    let solarCurveShowSun: Bool

    var hasVisibleComplication: Bool {
        showAnalogClock ||
        showSunPosition ||
        showWeatherCondition ||
        showTemperatureIndicator ||
        showTemperatureRange ||
        showUVIndex ||
        showWindDirection ||
        showWindSpeed ||
        showPressure ||
        showSunAzimuth ||
        showMoonAzimuth ||
        showMoonSunAzimuth ||
        showSunriseSunset ||
        showDaylight ||
        showTimeOverlay ||
        showSolarCurve
    }
}

struct ComplicationOverlayView: View {
    let date: Date
    let timeZone: TimeZone
    /// The city's identifier when it isn't the one `timeZone` is named
    /// after, for the sun, the moon and the weather where the city is.
    var cityIdentifier: String? = nil
    let options: ComplicationDisplayOptions
    var size: CGFloat = 64
    var bottomPadding: CGFloat = 0

    @EnvironmentObject private var weatherManager: WeatherManager

    var body: some View {
        Group {
            if options.showAnalogClock {
                AnalogClockView(
                    date: date,
                    size: size,
                    timeZone: timeZone,
                    showScale: options.analogClockShowScale
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showSunPosition {
                SunPositionIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showWeatherCondition {
                WeatherConditionView(
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .environmentObject(weatherManager)
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showTemperatureIndicator {
                TemperatureIndicator(
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .environmentObject(weatherManager)
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showTemperatureRange {
                TemperatureRangeIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showUVIndex {
                UVIndexIndicator(
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .environmentObject(weatherManager)
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showWindDirection {
                WindDirectionIndicator(
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .environmentObject(weatherManager)
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showWindSpeed {
                WindSpeedIndicator(
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .environmentObject(weatherManager)
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showPressure {
                PressureIndicator(
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .environmentObject(weatherManager)
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showSunAzimuth {
                SunAzimuthIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showMoonAzimuth {
                MoonAzimuthIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showMoonSunAzimuth {
                MoonSunAzimuthIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showSunriseSunset {
                SunriseSunsetIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showDaylight {
                DaylightIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showTimeOverlay {
                TimeOverlayIndicator(
                    date: date,
                    timeZone: timeZone,
                    size: size
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }

            if options.showSolarCurve {
                SolarCurve(
                    date: date,
                    timeZone: timeZone,
                    size: size,
                    showSun: options.solarCurveShowSun,
                    cityIdentifier: cityIdentifier
                )
                .complicationOverlayStyle(bottomPadding: bottomPadding)
            }
        }
    }
}

private extension View {
    func complicationOverlayStyle(bottomPadding: CGFloat) -> some View {
        padding(.bottom, bottomPadding)
            .transition(.blurReplace)
    }
}
