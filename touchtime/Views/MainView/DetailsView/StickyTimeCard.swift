//
//  StickyTimeCard.swift
//  touchtime
//
//  Created on 15/10/2026.
//

import SwiftUI
import WeatherKit

extension EnvironmentValues {
    /// Whether the sticky time card is pressed. Its glass swells up then, and
    /// what lies on that has to do as well.
    @Entry var isTimeCardPressed = false
}

/// The city's time, pinned above the details.
struct StickyTimeCard: View {
    let cityName: String
    let timeZoneIdentifier: String
    /// What the sky over the city is looked up by.
    let cityIdentifier: String
    let currentDate: Date
    let timeOffset: TimeInterval
    let weather: CurrentWeather?
    let skyWeatherCondition: WeatherCondition?
    let dateFormat: DetailsDateFormat
    /// Over the camera the card is clear glass alone, whether or not the sky
    /// is on in Settings, and without its hint: a tap doesn't open Focus Time
    /// there, and captures have the card in them.
    var isOverCamera = false

    @AppStorage("showWeather") private var showWeather = false
    @AppStorage("useCelsius") private var useCelsius = true
    @AppStorage("showSkyDot") private var showSkyDot = true
    @AppStorage("dateStyle") private var dateStyle = "Relative"
    @Environment(\.isTimeCardPressed) private var isPressed

    private static let cornerRadius: CGFloat = 26

    /// Whether the card has the sky behind it, and the weather with that.
    private var showsSky: Bool {
        showSkyDot && !isOverCamera
    }

    /// The snow on the card while it snows.
    @ViewBuilder
    private var snowCap: some View {
        if showsSky {
            SnowCoverView(
                sky: SkyColorGradient(
                    date: currentDate.addingTimeInterval(timeOffset),
                    timeZoneIdentifier: cityIdentifier,
                    weatherCondition: skyWeatherCondition
                ),
                ground: .card(cornerRadius: Self.cornerRadius)
            )
            // As far and as springily as the glass swells up, so that it keeps
            // to the card's corners
            .scaleEffect(isPressed ? 1.03 : 1)
            .animation(.spring(duration: 0.29, bounce: 0.35), value: isPressed)
        }
    }

    var body: some View {
        VStack(alignment: .center, spacing: 10) {
            ZStack {
                VStack(alignment: .leading, spacing: 4) {
                    // Top row: Weather and Date
                    HStack {
                        StickyTimeCorner(
                            isLocal: cityName == String(localized: "Local"),
                            allowsHint: !isOverCamera
                        )

                        Spacer()

                        // Weather display
                        if showWeather, let weather {
                            WeatherView(
                                weather: weather,
                                useCelsius: useCelsius
                            )
                            .transition(.blurReplace())
                        }

                        Text(currentDate.formattedDate(
                            style: dateStyle,
                            timeZoneIdentifier: timeZoneIdentifier,
                            timeOffset: timeOffset
                        ))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .contentTransition(.numericText())
                    }
                    .animation(.spring(), value: showWeather)
                    .animation(.spring(), value: weather)

                    // Bottom row: City name and Time (baseline aligned)
                    HStack(alignment: .lastTextBaseline) {
                        Text(cityName)
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentTransition(.numericText())

                        Spacer()

                        Text(dateFormat.timeWithoutPeriod(currentDate.addingTimeInterval(timeOffset)))
                            .font(.system(size: 36))
                            .fontWeight(.light)
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                .padding()
                .padding(.bottom, -4)
            }
            .background(
                showsSky ?
                StickyTimeSky(
                    date: currentDate.addingTimeInterval(timeOffset),
                    timeZoneIdentifier: cityIdentifier,
                    weatherCondition: skyWeatherCondition
                ) : nil
            )
            .clipShape(
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            )
            .glassEffect(.clear.interactive(), in:
                            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            )
            // Over the glass, which would draw its bright rim across the snow,
            // and cut off what's above the card under a press
            .overlay { snowCap }
            .animation(.spring(), value: showSkyDot)
        }
    }
}

/// The card's top left corner. Until the first tap on a card, it says that a
/// tap opens Focus Time. From then on it has just the Local card's location
/// icon.
private struct StickyTimeCorner: View {
    let isLocal: Bool
    let allowsHint: Bool

    /// Set at a tap on the card
    @AppStorage("hasDiscoveredTimeCardTap") private var hasDiscoveredTimeCardTap = false

    private var showsHint: Bool {
        allowsHint && !hasDiscoveredTimeCardTap
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if showsHint {
                HStack(spacing: 4) {
                    Image(systemName: "hand.point.up.left.fill")

                    Text("Tap to Focus Time")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                // The card has an accessibility hint of its own
                .accessibilityHidden(true)
                .transition(.blurReplace)
            } else if isLocal {
                Image(systemName: "location.fill")
                    .transition(.blurReplace)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .blendMode(.plusLighter)
        .animation(.spring(), value: showsHint)
    }
}

/// The sky behind the sticky time card. Its rain and stars land out of step
/// with the card as the card changes size, as when the iPhone Duo's panes
/// resize: the stars jump straight to where the final size puts them while the
/// card's outline is still on its way. So a plain sky stands in until the size
/// settles.
private struct StickyTimeSky: View {
    let date: Date
    let timeZoneIdentifier: String
    let weatherCondition: WeatherCondition?

    @State private var isResizing = false
    @State private var resizeCount = 0

    var body: some View {
        let skyColorGradient = SkyColorGradient(
            date: date,
            timeZoneIdentifier: timeZoneIdentifier,
            weatherCondition: weatherCondition
        )
        // A plain sky keeps pace with the card on its own
        let needsStandIn = (weatherCondition?.rainIntensity ?? 0) > 0 || skyColorGradient.starOpacity > 0

        ZStack {
            if needsStandIn {
                CoreAnimationGradient(colors: skyColorGradient.colorsOverBlack(opacity: 0.65))
            }

            SkyBackgroundView(
                date: date,
                timeZoneIdentifier: timeZoneIdentifier,
                weatherCondition: weatherCondition,
                showWeatherEffects: true,
                drawsOverBlack: true
            )
            .opacity(needsStandIn && isResizing ? 0 : 1)
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { oldSize, newSize in
            guard oldSize != newSize else { return }
            isResizing = true
            resizeCount += 1
        }
        // Back to the rain or stars once the size has held still for a moment
        .task(id: resizeCount) {
            guard isResizing else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.5)) {
                isResizing = false
            }
        }
    }
}

/// A top-to-bottom gradient drawn by Core Animation. It keeps pace with a
/// system-animated resize, where SwiftUI's own drawing can take the final
/// size up front.
private struct CoreAnimationGradient: UIViewRepresentable {
    let colors: [Color]

    func makeUIView(context: Context) -> GradientView {
        let view = GradientView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: GradientView, context: Context) {
        view.gradientLayer.colors = colors.map { UIColor($0).cgColor }
    }

    final class GradientView: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }

        var gradientLayer: CAGradientLayer { layer as! CAGradientLayer }
    }
}
