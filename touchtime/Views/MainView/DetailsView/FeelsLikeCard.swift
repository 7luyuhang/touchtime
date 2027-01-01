//
//  FeelsLikeCard.swift
//  touchtime
//
//  Created on 01/01/2027.
//

import SwiftUI

/// The current feels-like temperature, which factors in wind and humidity,
/// and how many degrees colder or warmer than the actual temperature it feels.
struct FeelsLikeCard: View {
    let temperature: Measurement<UnitTemperature>
    let apparentTemperature: Measurement<UnitTemperature>

    @AppStorage("useCelsius") private var useCelsius = true

    var body: some View {
        let unit: UnitTemperature = useCelsius ? .celsius : .fahrenheit
        let feelsLikeValue = Int(apparentTemperature.converted(to: unit).value)
        // Between the whole degrees shown, so it adds up with the current
        // temperature in the card above
        let difference = feelsLikeValue - Int(temperature.converted(to: unit).value)

        HStack {
            HStack(spacing: 12) {
                Image(systemName: "figure.arms.open")
                    .symbolRenderingMode(.monochrome)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
                    .frame(width: 24, height: 24)

                Text("Feels Like")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
            }

            Spacer()

            HStack(spacing: 10) {
                if difference != 0 {
                    differencePill(difference)
                        .transition(.blurReplace())
                }

                Text("\(feelsLikeValue)°")
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .animation(.spring(), value: feelsLikeValue)
            .animation(.spring(), value: difference)
        }
        .detailsSheetCard()
    }

    private func differencePill(_ difference: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: difference < 0 ? "arrow.down" : "arrow.up")
                .font(.system(size: 10, weight: .bold))
                .contentTransition(.symbolEffect(.replace))

            Text("\(abs(difference))°")
                .font(.subheadline)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 8)
        .background {
            // Reaches past the row rather than padding it, so the card keeps
            // the height of the cards around it
            Capsule()
                .fill(.white.opacity(0.10))
                .blendMode(.plusLighter)
                .padding(.vertical, -4)
        }
    }
}
