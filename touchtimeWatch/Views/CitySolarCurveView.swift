//
//  CitySolarCurveView.swift
//  touchtimeWatch
//

import SwiftUI

/// The day's solar path, with the selected instant marked on the curve and
/// `footer` along the bottom of the screen. Tapping anywhere calls `onTap`.
struct CitySolarCurveView<Footer: View>: View {
    let date: Date
    let timeZone: TimeZone
    /// The city's identifier when it isn't the one `timeZone` is named
    /// after: what its place is looked up by.
    var cityIdentifier: String? = nil
    let onTap: () -> Void
    @ViewBuilder let footer: Footer

    /// The room under the curve, with `footer` at its bottom. The curve's
    /// height is what's left, so this also sets how tall the curve draws.
    @ScaledMetric(relativeTo: .body) private var footerRoom: CGFloat = 76

    var body: some View {
        GeometryReader { geometry in
            let chartHeight = max(40, geometry.size.height - footerRoom)
            let topInset = geometry.safeAreaInsets.top
            let screenHeight = geometry.size.height + topInset
            let horizon = screenHeight / 2

            VStack(spacing: 0) {
                SolarCurve(
                    date: date,
                    timeZone: timeZone,
                    size: geometry.size.width,
                    height: chartHeight,
                    showBackground: false,
                    showSun: true,
                    sunDiameter: 12,
                    cityIdentifier: cityIdentifier
                )
                // Convert the screen's midpoint to this content area's
                // coordinates, below the navigation bar.
                .offset(y: horizon - topInset - chartHeight / 2)
                .accessibilityElement()
                .accessibilityLabel("Solar Curve")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    onTap()
                }

                footer
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: footerRoom, alignment: .bottom)
            }
            .background(alignment: .top) {
                // Extend the upper sky behind the toolbar while keeping its
                // horizon exactly level with the shared curve's horizon.
                SolarCurveSkyBackground(
                    date: date,
                    timeZone: timeZone,
                    cityIdentifier: cityIdentifier,
                    horizon: horizon
                )
                .frame(height: screenHeight)
                .offset(y: -topInset)
            }
        }
        // Fill the display width instead of leaving the navigation
        // content area's narrow black gutters beside the sky and curve.
        .ignoresSafeArea(edges: .horizontal)
        .contentShape(.rect)
        .onTapGesture(perform: onTap)
    }
}

/// Sky above the horizon, reflected and darkened beneath it.
private struct SolarCurveSkyBackground: View {
    let date: Date
    let timeZone: TimeZone
    /// The city's identifier when it isn't the one `timeZone` is named
    /// after: what its place is looked up by.
    var cityIdentifier: String? = nil
    let horizon: CGFloat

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
        let colors = sky.colorsOverBlack(opacity: 0.75)
        let reflection = LinearGradient(colors: colors.reversed(), startPoint: .top, endPoint: .bottom)

        GeometryReader { geometry in
            let upperHeight = min(max(horizon, 0), geometry.size.height)

            VStack(spacing: 0) {
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
                    .frame(height: upperHeight)
                    .overlay {
                        if sky.starOpacity > 0 {
                            StarsView(starCount: 25)
                                .opacity(sky.starOpacity)
                                .blendMode(.plusLighter)
                                .animation(.easeInOut(duration: 0.5), value: sky.starOpacity)
                        }
                    }
                    .clipped()

                ZStack {
                    reflection

                    LinearGradient(
                        colors: [.black.opacity(0.25), .black.opacity(1.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(height: max(0, geometry.size.height - upperHeight))
                .clipped()
            }
            .animation(.easeInOut(duration: 0.5), value: sky.animationValue)
            // Only for its colors and stars, never its size, as the other
            // views' sky: laid out anew just as the time jumps, it would grow
            // out of the top-left corner.
            .transaction(value: geometry.size) { $0.disablesAnimations = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // Every quarter hour, in case the weather has gone stale.
        .onChange(of: Int(date.timeIntervalSinceReferenceDate / 900), initial: true) {
            weatherStore.update(for: timeZone, cityIdentifier: placeIdentifier)
        }
    }
}

#Preview {
    let date = Date.now
    NavigationStack {
        CitySolarCurveView(date: date, timeZone: .current) {} footer: {
            Text(date.formattedDate(style: "Relative", timeZone: .current, relativeTo: date))
                .foregroundStyle(.secondary)
                .padding(.bottom, 14)
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle("Local")
    }
    .environment(WatchWeatherStore())
}
