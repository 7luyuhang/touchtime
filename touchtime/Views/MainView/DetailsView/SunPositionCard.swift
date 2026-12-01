//
//  SunPositionCard.swift
//  touchtime
//
//  Created on 01/12/2026.
//

import SwiftUI

/// Where the sun is in the city's sky: its direction, as on the watch's Sun
/// Position ("114°SE"), and its altitude, below zero once it has set.
struct SunPositionCard: View {
    let position: SolarCalculator.Position

    /// Whole degrees above the horizon.
    private var altitude: Int {
        Int(position.altitude.rounded())
    }

    var body: some View {
        let bearing = MoonCompassDial.bearing(position.azimuth)

        HStack(spacing: 12) {
            Image(systemName: "location.circle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)
                .frame(width: 24)

            Text("Sun Position")
                .font(.headline)
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)

            Spacer()

            HStack(spacing: 8) {
                Text(bearing)
                    .contentTransition(.numericText(value: position.azimuth.rounded()))
                    .animation(.spring(), value: bearing)
                HStack(spacing: 2) {
                    Image(systemName: "angle")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: "\(altitude)°")
                        .contentTransition(.numericText(value: Double(altitude)))
                    .animation(.spring(), value: altitude)}
            }
            .monospacedDigit()
            .lineLimit(1)
            .layoutPriority(1)
        }
        .detailsSheetCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Sun Position"))
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        let degrees = Measurement<UnitAngle>.FormatStyle(
            width: .narrow,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
        return String(
            format: String(localized: "Azimuth %@, altitude %@"),
            Measurement(value: position.azimuth, unit: UnitAngle.degrees).formatted(degrees),
            Measurement(value: position.altitude, unit: UnitAngle.degrees).formatted(degrees)
        )
    }
}
