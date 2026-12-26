//
//  WeatherInstrumentButton.swift
//  touchtime
//

import SwiftUI

/// The complication at the trailing edge of the wind, UV index and pressure
/// cards, bordered like them. Tap for its instrument's sheet.
struct WeatherInstrumentButton<Complication: View>: View {
    let instrument: WeatherInstrument
    @Binding var shownInstrument: WeatherInstrument?
    @ViewBuilder let complication: () -> Complication

    @AppStorage("hapticEnabled") private var hapticEnabled = true

    var body: some View {
        Button {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            shownInstrument = instrument
        } label: {
            complication()
                .overlay(
                    Circle()
                        .stroke(.white.opacity(0.1), lineWidth: 1)
                        .blendMode(.plusLighter)
                )
        }
        .buttonStyle(WeatherInstrumentButtonStyle())
        .accessibilityLabel(instrument.title)
    }
}

extension EnvironmentValues {
    /// Whether a complication puts glass under its dial. Without it, it
    /// still draws the dark fill there, which glass around it needs to
    /// answer a press: glass doesn't react to one on what draws nothing.
    @Entry var complicationDrawsGlass = true
}

/// Glass around the whole complication in place of its own, so under a
/// finger the dial and the border swell and light up with the glass, as on
/// other glass buttons, rather than the glass swelling out from under them.
private struct WeatherInstrumentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.complicationDrawsGlass, false)
            .glassEffect(.clear.interactive(), in: .circle)
            .contentShape(.circle)
    }
}
