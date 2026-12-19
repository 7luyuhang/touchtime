//
//  PressureCard.swift
//  touchtime
//
//  Created on 17/10/2026.
//

import SwiftUI
import WeatherKit

/// Sea-level pressure and its trend (left) + pressure complication (right).
/// Tap the complication for the pressure gauge.
struct PressureCard: View {
    let pressure: Measurement<UnitPressure>
    let trend: PressureTrend
    let hourlyWeather: [HourWeather]
    let currentDate: Date
    let timeZoneIdentifier: String
    /// What the city's weather is looked up by.
    let cityIdentifier: String
    @Binding var shownInstrument: WeatherInstrument?

    @AppStorage(PressureUnit.storageKey) private var pressureUnit = PressureUnit.millibars
    @Environment(\.locale) private var locale

    var body: some View {
        let complicationSize: CGFloat = 64
        let pressureText = formattedPressure
        let trendText = trendName
        let upcomingTrends = upcomingTrends

        HStack(spacing: 16) {
            VStack(spacing: 12) {
                HStack {
                    Text("Pressure")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .lineLimit(1)

                    Spacer()

                    Text(pressureText)
                        .monospacedDigit()
                        .lineLimit(1)
                        .contentTransition(.numericText())
                        .animation(.spring(), value: pressureText)
                }

                Divider()
                    .overlay(.white.opacity(0.10))
                    .blendMode(.plusLighter)

                HStack {
                    Text(trendText)
                        .font(.body)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                        .animation(.spring(), value: trendText)

                    Spacer()

                    HStack(spacing: 8) {
                        Image(systemName: trend.symbolName)
                            .contentTransition(.symbolEffect(.replace))

                        ForEach(upcomingTrends.indices, id: \.self) { index in
                            Image(systemName: upcomingTrends[index].symbolName)
                                .foregroundStyle(.tertiary)
                                .blendMode(.plusLighter)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .animation(.spring(), value: trend)
                    .animation(.spring(), value: upcomingTrends)
                }
            }

            Color.clear
                .frame(width: complicationSize, height: complicationSize)
        }
        .detailsSheetCard()
        // Over the card rather than in it: the card's plusLighter blend would
        // add the glass's copy of the sky back onto the sky and wash it out
        .overlay(alignment: .trailing) {
            WeatherInstrumentButton(instrument: .pressure, shownInstrument: $shownInstrument) {
                PressureIndicator(
                    timeZone: TimeZone(identifier: timeZoneIdentifier) ?? .current,
                    size: complicationSize,
                    cityIdentifier: cityIdentifier
                )
            }
            .padding(.trailing, 16)
        }
    }

    // Pressure in the unit picked in Settings → Units, e.g. "1,033 mbar"
    private var formattedPressure: String {
        pressure.converted(to: pressureUnit.unit).formatted(
            .measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(pressureUnit.fractionDigits))
            )
            .locale(locale)
        )
    }

    // Trends 3, 6 and 9 hours after the hour under way, soonest first:
    // three-hour steps, as consecutive hours mostly share one trend
    private var upcomingTrends: [PressureTrend] {
        let currentHourStart = WeatherManager.hourStart(of: currentDate)
        return [3, 6, 9].compactMap { hoursAhead in
            let hourStart = currentHourStart.addingTimeInterval(Double(hoursAhead) * 3600)
            return hourlyWeather.first { $0.date == hourStart }?.pressureTrend
        }
    }

    private var trendName: String {
        switch trend {
        case .rising:
            return String(localized: "Rising")
        case .falling:
            return String(localized: "Falling")
        case .steady:
            return String(localized: "Steady")
        @unknown default:
            return trend.description
        }
    }
}
