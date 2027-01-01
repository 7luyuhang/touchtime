//
//  PrecipitationCard.swift
//  touchtime
//
//  Created on 15/10/2026.
//

import SwiftUI
import WeatherKit

/// The current hour's precipitation chance (right) + each hour's precipitation amount bar (mm),
/// with a dot under the current hour's bar
struct PrecipitationCard: View {
    let hours: [HourWeather]
    let dailyChancePercent: Int
    let currentDate: Date

    var body: some View {
        let amounts = hours.map { max($0.precipitationAmount.converted(to: .millimeters).value, 0) }
        let referenceAmount = max(amounts.max() ?? 0, 1) // Full bar at max amount, at least 1 mm
        // The forecast starts at the hour it was fetched in, which an hour's
        // cache can leave behind
        let currentHourStart = WeatherManager.hourStart(of: currentDate)
        let currentHourIndex = hours.firstIndex { $0.date == currentHourStart }
        let chancePercent = currentHourIndex.map { Int((hours[$0].precipitationChance * 100).rounded()) }
            ?? dailyChancePercent

        HStack {
            HStack(spacing: 12) {
                Image(systemName: "drop.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
                    .frame(width: 24)

                Text("Precipitation")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 12) {
                // One bar per hour, height maps to precipitation amount (mm)
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(Array(amounts.enumerated()), id: \.offset) { index, amount in
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(.white.opacity(0.10))
                                .blendMode(.plusLighter)

                            if amount > 0 {
                                Capsule()
                                    .fill(.cyan)
                                    .frame(height: max(4, CGFloat(amount / referenceAmount) * 16))
                            }
                        }
                        .frame(width: 4, height: 16)
                        // In an overlay so the dot can't lift the bars off the
                        // title's center
                        .overlay(alignment: .bottom) {
                            if index == currentHourIndex {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 4, height: 4)
                                    .offset(y: 8) // Below the bar, with a 4pt gap
                            }
                        }
                    }
                }

                Text(chancePercent, format: .percent)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.spring(), value: chancePercent)
            }
            .lineLimit(1)
            .layoutPriority(1)
        }
        .detailsSheetCard()
    }
}
