//
//  CityShareAsImageView.swift
//  touchtime
//
//  Created on 22/12/2026.
//

import SwiftUI
import UIKit
import WeatherKit

/// City whose card is being shared as an image. The time is fixed
/// when the menu item is tapped, so the share preview shows that
/// moment instead of ticking (and reseeding its stars) every second.
struct CityShareData: Identifiable {
    let id = UUID()
    let cityName: String
    let timeZoneIdentifier: String
    /// What the city's weather and sky are looked up by.
    let cityIdentifier: String
    /// Wall-clock time and Slide to Adjust offset at the tap.
    let baseDate: Date
    let timeOffset: TimeInterval

    /// The time the card shows.
    var date: Date {
        baseDate.addingTimeInterval(timeOffset)
    }
}

/// Share helper used by both the city rows on Home and the details sheet.
enum CityShare {
    /// Pasteboard text, e.g. "Tokyo 22:30" / "Tokyo 10:30pm".
    static func copyText(cityName: String, timeZoneIdentifier: String, date: Date, use24Hour: Bool) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: timeZoneIdentifier)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = use24Hour ? "HH:mm" : "h:mma"
        return "\(cityName) \(formatter.string(from: date).lowercased())"
    }
}

/// Share-as-image screen for a city: `ShareAsImageView` around the replica
/// of its row on Home, drawn with the same settings as the rows.
struct CityShareAsImageView: View {
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("additionalTimeDisplay") private var additionalTimeDisplay = "None"
    @AppStorage("dateStyle") private var dateStyle = "Relative"
    @AppStorage("showSkyDot") private var showSkyDot = true
    @AppStorage("showWeather") private var showWeather = false
    @AppStorage("useCelsius") private var useCelsius = true
    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    @AppStorage("availableTimeEnabled") private var availableTimeEnabled = false
    @AppStorage("showAnalogClock") private var showAnalogClock = false
    @AppStorage("analogClockShowScale") private var analogClockShowScale = false
    @AppStorage("showSunPosition") private var showSunPosition = false
    @AppStorage("showWeatherCondition") private var showWeatherCondition = false
    @AppStorage("showTemperatureIndicator") private var showTemperatureIndicator = false
    @AppStorage("showTemperatureRange") private var showTemperatureRange = false
    @AppStorage("showUVIndex") private var showUVIndex = false
    @AppStorage("showWindDirection") private var showWindDirection = false
    @AppStorage("showWindSpeed") private var showWindSpeed = false
    @AppStorage("showPressure") private var showPressure = false
    @AppStorage("showSunAzimuth") private var showSunAzimuth = false
    @AppStorage("showMoonAzimuth") private var showMoonAzimuth = false
    @AppStorage("showMoonSunAzimuth") private var showMoonSunAzimuth = false
    @AppStorage("showSunriseSunset") private var showSunriseSunset = false
    @AppStorage("showDaylight") private var showDaylight = false
    @AppStorage("showTimeOverlay") private var showTimeOverlay = false
    @AppStorage("showSolarCurve") private var showSolarCurve = false
    @AppStorage("solarCurveShowSun") private var solarCurveShowSun = false
    @EnvironmentObject private var weatherManager: WeatherManager

    let share: CityShareData

    /// The complication the rows show, none of those not unlocked.
    private var complications: ComplicationDisplayOptions {
        ComplicationDisplayOptions(
            showAnalogClock: showAnalogClock,
            analogClockShowScale: analogClockShowScale,
            showSunPosition: showSunPosition,
            showWeatherCondition: showWeatherCondition,
            showTemperatureIndicator: hasLifetimeAccess && showTemperatureIndicator,
            showTemperatureRange: hasLifetimeAccess && showTemperatureRange,
            showUVIndex: hasLifetimeAccess && showUVIndex,
            showWindDirection: hasLifetimeAccess && showWindDirection,
            showWindSpeed: hasLifetimeAccess && showWindSpeed,
            showPressure: hasLifetimeAccess && showPressure,
            showSunAzimuth: showSunAzimuth,
            showMoonAzimuth: hasLifetimeAccess && showMoonAzimuth,
            showMoonSunAzimuth: hasLifetimeAccess && showMoonSunAzimuth,
            showSunriseSunset: showSunriseSunset,
            showDaylight: hasLifetimeAccess && showDaylight,
            showTimeOverlay: hasLifetimeAccess && showTimeOverlay && availableTimeEnabled,
            showSolarCurve: showSolarCurve,
            solarCurveShowSun: solarCurveShowSun
        )
    }

    /// The city the phone's own time zone is named after.
    private var localCityName: String {
        let identifier = TimeZone.current.identifier
        let components = identifier.split(separator: "/")
        let cityName = components.count >= 2
            ? components.last!.replacingOccurrences(of: "_", with: " ")
            : identifier
        return String(localized: String.LocalizationValue(cityName))
    }

    var body: some View {
        ShareAsImageView(title: share.cityName) { aspectRatio, frameCornerRadius, photo in
            card(aspectRatio: aspectRatio, frameCornerRadius: frameCornerRadius, photo: photo)
        } render: { aspectRatio, photo in
            renderImage(aspectRatio: aspectRatio, photo: photo)
        }
    }

    /// The share card at the export size of the given frame: the row's card
    /// replica on its sky backdrop, or on the photo added on the share
    /// screen, with the local time as the footer. The share screen previews
    /// it live and renders it for the file.
    private func card(
        aspectRatio: ShareAspectRatio,
        frameCornerRadius: CGFloat = 0,
        photo: SharePhoto?
    ) -> some View {
        let timeZone = TimeZone(identifier: share.timeZoneIdentifier) ?? TimeZone.current
        let weather = showWeather ? weatherManager.weatherData[share.cityIdentifier] : nil

        return CityCardSnapshotView(
            cityName: share.cityName,
            timeString: RowTimeFormat.time(
                date: share.baseDate,
                offset: share.timeOffset,
                timeZone: timeZone,
                use24Hour: use24HourFormat
            ),
            localCityName: localCityName,
            localTimeString: RowTimeFormat.time(
                date: share.baseDate,
                offset: share.timeOffset,
                timeZone: TimeZone.current,
                use24Hour: use24HourFormat
            ),
            dateString: RowTimeFormat.cityDate(
                timeZoneIdentifier: share.timeZoneIdentifier,
                displayDate: share.date,
                referenceDate: share.baseDate,
                dateStyle: dateStyle
            ),
            date: share.date,
            timeZone: timeZone,
            timeZoneIdentifier: share.cityIdentifier,
            weather: weather,
            weatherCondition: weather?.condition,
            useCelsius: useCelsius,
            complications: complications,
            additionalTimeDisplay: additionalTimeDisplay,
            showSkyDot: showSkyDot,
            additionalTimeText: RowTimeFormat.additionalText(
                for: WorldClock(cityName: share.cityName, timeZoneIdentifier: share.timeZoneIdentifier),
                display: additionalTimeDisplay,
                baseDate: share.baseDate,
                offset: share.timeOffset
            ),
            aspectRatio: aspectRatio,
            frameCornerRadius: frameCornerRadius,
            photo: photo
        )
        .environmentObject(weatherManager)
        .environment(\.colorScheme, .dark)
    }

    /// Renders the share card into the image that gets saved or shared,
    /// falling back to a placeholder if rendering fails.
    private func renderImage(aspectRatio: ShareAspectRatio, photo: SharePhoto?) -> UIImage {
        // Rendered apart from the app's views, so with none of their environment
        let renderer = ImageRenderer(
            content: card(aspectRatio: aspectRatio, photo: photo).followsAppLanguage()
        )
        renderer.scale = 3
        return renderer.uiImage ?? UIImage(systemName: "photo") ?? UIImage()
    }
}
