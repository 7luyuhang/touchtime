//
//  SolarTimeSection.swift
//  touchtime
//
//  Created on 15/10/2026.
//

import SwiftUI

/// Sunrise and sunset, the length of the day, the evening golden hour, and
/// the seasons.
struct SolarTimeSection: View {
    let sunrise: Date?
    let sunset: Date?
    let goldenHourStart: Date?
    let goldenHourEnd: Date?
    /// All four, the current one first.
    let seasonPeriods: [SeasonPeriod]
    let isWeatherClear: Bool
    let headerTopPadding: CGFloat
    let currentDate: Date
    let timeOffset: TimeInterval
    let dateFormat: DetailsDateFormat
    @Binding var showsDaylightSheet: Bool
    @Binding var showsGoldenHourSheet: Bool
    @Binding var isSeasonsExpanded: Bool

    var body: some View {
        VStack(alignment: .leading){

            Text("Solar Time")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)
                .padding(.horizontal, 32)
                .padding(.bottom, 4)
                .padding(.top, headerTopPadding)

            HStack(spacing: 8) {
                RiseSetTimeCard(symbolName: "sunrise.fill", time: sunrise, dateFormat: dateFormat)
                RiseSetTimeCard(symbolName: "sunset.fill", time: sunset, dateFormat: dateFormat)
            }
            .padding(.horizontal, 16)

            DaylightCard(sunrise: sunrise, sunset: sunset, showsDaylightSheet: $showsDaylightSheet)
                .padding(.horizontal, 16)

            if let goldenHourStart, let goldenHourEnd {
                GoldenHourCard(
                    start: goldenHourStart,
                    end: goldenHourEnd,
                    isWeatherClear: isWeatherClear,
                    currentDate: currentDate,
                    timeOffset: timeOffset,
                    dateFormat: dateFormat,
                    showsGoldenHourSheet: $showsGoldenHourSheet
                )
                .padding(.horizontal, 16)
                .transition(.blurReplace().combined(with: .opacity))
            }

            if let currentSeason = seasonPeriods.first {
                SeasonCard(period: currentSeason, dateFormat: dateFormat, isExpanded: $isSeasonsExpanded)
                    .padding(.horizontal, 16)
            }

            if isSeasonsExpanded && !seasonPeriods.isEmpty {
                SeasonsRow(periods: seasonPeriods, dateFormat: dateFormat)
                    .padding(.horizontal, 16)
                    .transition(.blurReplace())
            }
        }
    }
}
