//
//  WindCompassView.swift
//  touchtime
//
//  The wind over a city now on the compass dial, north up, drawn like the
//  watch's Wind (touchtimeWatch/Views/CityWindView.swift): its speed on a
//  glass disc in the middle, the way it comes from curved over the glass and
//  its gusts under it, and on the track a ring on the side it comes from and
//  an arrow on the side it blows to.
//  For Local, tapping the glass goes live, as on the watch: the wind where
//  the iPhone is, on a dial that turns with the iPhone like a compass.
//  Elsewhere, tapping it says so.
//

import CoreLocation
import SwiftUI
import WeatherKit

struct WindCompassView: View {
    /// The glass's tint and the ring's and arrow's color while live, as in
    /// the sun compass.
    private static let liveColor = Color.yellow
    /// The dial grows to fill the sheet up to this, which a medium sheet on a
    /// folded iPhone Duo doesn't reach.
    private static let maxDialDiameter: CGFloat = 270

    /// Now.
    let date: Date
    /// What the city's weather is looked up by.
    let cityIdentifier: String
    /// The unit picked in Settings → Units.
    let windSpeedUnit: WindSpeedUnit
    /// Whether tapping the glass goes live. Only Local does, as the live
    /// wind is where the iPhone is rather than the city's.
    let canGoLive: Bool
    /// Whether the view is live, which tapping the glass turns on and off.
    @Binding var isLive: Bool

    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsWindCompassAlert = false
    /// Where the wind comes from, in degrees past north, counting whole turns
    /// so the ring and arrow always turn the shorter way around.
    @State private var displayedDirection: Double?
    /// Which way the iPhone faces and where it is. Made the first time the
    /// view goes live, which asks for location access.
    @State private var liveHeading: LiveHeading?
    /// How far the dial is turned against the iPhone's heading, counting
    /// whole turns like `displayedDirection`. A whole number of turns with
    /// north up.
    @State private var displayedHeading: Double = 0
    @State private var flippedLabels = CompassDial.flippedLabels(atHeading: 0)
    /// Whether the weather has been asked for, and has come in or failed to.
    @State private var loadAttempted = false

    /// Degrees clockwise from north that the top of the iPhone faces, while
    /// live.
    private var heading: Double? {
        isLive ? liveHeading?.heading : nil
    }

    /// Where the iPhone is, while live, once it knows.
    private var liveLocation: CLLocation? {
        isLive ? liveHeading?.location : nil
    }

    /// Live, the wind where the iPhone is once it's in, and otherwise the
    /// city's.
    private var wind: Wind? {
        let liveWind = liveLocation == nil ? nil : weatherManager.liveWind?.wind
        return liveWind ?? weatherManager.weatherData[cityIdentifier]?.wind
    }

    var body: some View {
        let wind = wind
        let windDirection = wind?.direction.converted(to: .degrees).value
        let direction = displayedDirection ?? windDirection

        GeometryReader { geometry in
            let layout = CompassDialLayout(
                diameter: max(0, min(geometry.size.width, geometry.size.height, Self.maxDialDiameter))
            )

            ZStack {
                ZStack {
                    CompassDial(layout: layout, heading: displayedHeading, flippedLabels: flippedLabels)

                    if let direction {
                        // Around the screen, with the dial turned.
                        let marksDirection = direction - displayedHeading

                        Group {
                            // Over the white rather than in its place: turned
                            // from it to the system yellow or back, the ring
                            // and the arrow blink out before coming back in
                            // the new color.
                            ZStack {
                                WindMarks(direction: marksDirection, color: .white, layout: layout)
                                    .opacity(isLive ? 0 : 1)
                                WindMarks(direction: marksDirection, color: Self.liveColor, layout: layout)
                                    .opacity(isLive ? 1 : 0)
                            }
                            WindDirectionLabel(direction: direction, layout: layout)
                        }
                        .transition(.blurReplace)
                    }

                    if let gust = wind?.gust {
                        let gusts = String(localized: "Gusts: \(windSpeedUnit.number(gust))")
                        WindCurvedLabel(text: gusts, isAtBottom: true, layout: layout)
                            .id(gusts)
                            .transition(.blurReplace)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Wind")
                .accessibilityValue(wind.map { accessibilityValue(for: $0) } ?? "")

                glass(layout: layout, speed: wind?.speed, isLoading: wind == nil && !loadAttempted)
            }
            .frame(width: layout.diameter, height: layout.diameter)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .animation(.smooth, value: wind)
        .onChange(of: windDirection, initial: true) { _, newDirection in
            guard let newDirection else { return }
            // Not turned to the first time: set as the sheet comes up and lays
            // the dial out, animated, it carries the ring, the arrow and the
            // degrees in with that layout.
            guard let current = displayedDirection else {
                displayedDirection = newDirection
                return
            }
            // At most half a turn either way.
            withAnimation(.smooth) {
                displayedDirection = current + (newDirection - current).remainder(dividingBy: 360)
            }
        }
        .onChange(of: heading) { _, heading in
            if let heading {
                // Keeping up with the iPhone as it turns, as the sun compass
                // does.
                withAnimation(.smooth(duration: 0.3)) {
                    displayedHeading += (heading - displayedHeading).remainder(dividingBy: 360)
                    flippedLabels = CompassDial.flippedLabels(atHeading: displayedHeading, from: flippedLabels)
                }
            } else {
                // Back to north up by the nearer way.
                withAnimation(.smooth) {
                    displayedHeading = (displayedHeading / 360).rounded() * 360
                    flippedLabels = CompassDial.flippedLabels(atHeading: displayedHeading)
                }
            }
        }
        .onChange(of: isLive) { _, isLive in
            if isLive {
                startCompass()
            } else {
                liveHeading?.stop()
            }
        }
        // Only while it's on screen.
        .onChange(of: scenePhase) { _, phase in
            guard isLive else { return }
            if phase == .active {
                startCompass()
            } else {
                liveHeading?.stop()
            }
        }
        .onAppear {
            if isLive {
                startCompass()
            }
        }
        .onDisappear {
            liveHeading?.stop()
        }
        // Every quarter hour, in case the weather has gone stale.
        .task(id: Int(date.timeIntervalSinceReferenceDate / 900)) {
            await weatherManager.getWeather(for: cityIdentifier)
            loadAttempted = true
        }
        // Live, the wind where the iPhone is as soon as it knows, and each
        // minute after in case it's gone stale or the iPhone has moved.
        .onChange(of: liveLocation) {
            updateLiveWind()
        }
        .onChange(of: date) {
            updateLiveWind()
        }
        // Untitled, as on the watch. Verbatim, so the string catalog doesn't
        // gain an empty key
        .alert(Text(verbatim: ""), isPresented: $showsWindCompassAlert, actions: {}) {
            Text("Wind Compass is only available for Local.")
        }
    }

    /// The glass in the middle, with the speed on it, which turns the live
    /// compass on and off, tinted while it's on.
    private func glass(layout: CompassDialLayout, speed: Measurement<UnitSpeed>?, isLoading: Bool) -> some View {
        let tint: Color? = isLive ? Self.liveColor : nil
        let traits: AccessibilityTraits = isLive ? [.isButton, .isSelected] : .isButton

        return WindSpeedLabel(speed: speed, isLoading: isLoading, unit: windSpeedUnit, glassDiameter: layout.glassDiameter)
            // White would wash out on the tint.
            .foregroundStyle(isLive ? .black : .white)
            // Clear of the glass's edge: a unit longer than this, as
            // kilometers per hour is in Chinese, shrinks to fit.
            .frame(width: layout.glassDiameter * 0.73)
            .frame(width: layout.glassDiameter, height: layout.glassDiameter)
            .glassEffect(.clear.tint(tint).interactive(), in: .circle)
            .contentShape(.circle)
            .onTapGesture(perform: tapGlass)
            .accessibilityElement()
            .accessibilityLabel("Wind Compass")
            .accessibilityAddTraits(traits)
            .accessibilityAction {
                tapGlass()
            }
    }

    private func tapGlass() {
        guard canGoLive else {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            showsWindCompassAlert = true
            return
        }
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        withAnimation(.smooth) {
            isLive.toggle()
        }
    }

    private func startCompass() {
        if liveHeading == nil {
            liveHeading = LiveHeading()
        }
        liveHeading?.start()
    }

    private func updateLiveWind() {
        if let liveLocation {
            weatherManager.updateLiveWind(at: liveLocation)
        }
    }

    private func accessibilityValue(for wind: Wind) -> String {
        let speed = Measurement<UnitSpeed>.FormatStyle(
            width: .wide,
            locale: locale,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
        let degrees = Measurement<UnitAngle>.FormatStyle(
            width: .narrow,
            locale: locale,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
        let formattedSpeed = wind.speed.converted(to: windSpeedUnit.unit).formatted(speed)
        let formattedDirection = wind.direction.converted(to: .degrees).formatted(degrees)
        guard let gust = wind.gust else {
            return String(format: String(localized: "%@ from %@", locale: locale), formattedSpeed, formattedDirection)
        }
        return String(
            format: String(localized: "%@ from %@, gusts %@", locale: locale),
            formattedSpeed,
            formattedDirection,
            gust.converted(to: windSpeedUnit.unit).formatted(speed)
        )
    }
}

/// The wind's measurements on the dial.
private extension CompassDialLayout {
    /// The glass in the middle, with the speed on it.
    var glassDiameter: CGFloat { diameter * 0.3 }
    /// Through the middle of the labels over and under the glass, halfway
    /// from it to the track.
    var glassLabelRadius: CGFloat { (glassDiameter / 2 + trackInnerRadius) / 2 }
    /// The labels', scaled with the dial.
    var glassLabelFontSize: CGFloat { diameter * 0.058 }
    /// As big as the sun compass's sun, with room between it and the track's
    /// rings.
    var windRingDiameter: CGFloat { trackWidth * 0.6 }
    /// As wide as the sun compass's sun's outline.
    var windRingLineWidth: CGFloat { max(diameter * 0.009, 2.5) }
    /// From the arrow's point to its back corners: further across the track
    /// than the ring, which makes it look as big, being slimmer.
    var arrowLength: CGFloat { trackWidth * 0.7 }
    /// Where the lines in from the ring and the arrow fade away: just clear
    /// of the labels, even of the baseline of the unit's letters, turned
    /// outward under the glass.
    var tailEndRadius: CGFloat { glassLabelRadius + glassLabelFontSize * 0.4 }
}

/// On the track, a ring on the side the wind comes from, and an arrow on the
/// side it blows to, pointing the way it blows: outlined and solid like the
/// sun on its track by night and by day. From each, a line runs in toward the
/// middle, fading away.
private struct WindMarks: View, Animatable {
    /// As wide as the dial's ticks.
    private static let tailWidth: CGFloat = 1.5
    /// The arrow, whose glyph fills its frame from its point at the top to its
    /// back corners at the bottom.
    private static let arrowSymbol = "location.north.fill"
    /// How far the notch between the arrow's back corners reaches in toward
    /// its point, as a share of its length.
    private static let arrowNotchShare: CGFloat = 0.29

    /// Where the wind comes from, in degrees clockwise from the top of the
    /// screen.
    var direction: Double
    let color: Color
    let layout: CompassDialLayout

    var animatableData: Double {
        get { direction }
        set { direction = newValue }
    }

    var body: some View {
        let arrow = Image(systemName: Self.arrowSymbol)
            .resizable()
            .scaledToFit()
            .frame(width: layout.arrowLength, height: layout.arrowLength)
            .rotationEffect(.degrees(direction + 180))

        ZStack {
            // From under the ring's line and the end of the arrow's notch,
            // leaving no seam.
            tail(
                atDegrees: direction,
                from: layout.trackRadius - layout.windRingDiameter / 2 + layout.windRingLineWidth / 2
            )
            tail(
                atDegrees: direction + 180,
                from: layout.trackRadius - layout.arrowLength * (0.5 - Self.arrowNotchShare) + 1
            )

            Circle()
                .strokeBorder(color, lineWidth: layout.windRingLineWidth)
                .frame(width: layout.windRingDiameter, height: layout.windRingDiameter)
                .position(layout.point(atDegrees: direction, radius: layout.trackRadius))

            arrow
                .foregroundStyle(color)
                .background {
                    arrow
                        .foregroundStyle(.black.opacity(0.05))
                        .blur(radius: layout.arrowLength * 0.18)
                        .offset(y: layout.arrowLength * 0.09)
                        .blendMode(.plusDarker)
                }
                .position(layout.point(atDegrees: direction + 180, radius: layout.trackRadius))
        }
        .frame(width: layout.diameter, height: layout.diameter)
        // Flattened into one image first: drawn piece by piece in the sheet,
        // the ring and the arrow pale where the lines run in under them.
        .drawingGroup()
    }

    /// A line along the radius at `degrees`, from `radius` in to where it fades
    /// away.
    private func tail(atDegrees degrees: Double, from radius: CGFloat) -> some View {
        let length = max(0, radius - layout.tailEndRadius)

        return Rectangle()
            .fill(LinearGradient(colors: [color.opacity(0), color], startPoint: .leading, endPoint: .trailing))
            .frame(width: length, height: Self.tailWidth)
            // Its opaque end outward.
            .rotationEffect(.degrees(degrees - 90))
            .position(layout.point(atDegrees: degrees, radius: radius - length / 2))
    }
}

/// Text curved over the glass, or under it turned to read left to right.
private struct WindCurvedLabel: View {
    private static let maxAngle = Angle.degrees(120)

    let text: String
    let isAtBottom: Bool
    let layout: CompassDialLayout

    var body: some View {
        CurvedText(
            text: text,
            font: .system(size: layout.glassLabelFontSize, weight: .medium).monospacedDigit(),
            radius: layout.glassLabelRadius,
            maxAngle: Self.maxAngle,
            isAtBottom: isAtBottom
        )
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// Where the wind comes from, in degrees and on the compass, curved over the
/// glass. The degrees count along as the ring and arrow turn.
private struct WindDirectionLabel: View, Animatable {
    /// Degrees clockwise from north.
    var direction: Double
    let layout: CompassDialLayout

    var animatableData: Double {
        get { direction }
        set { direction = newValue }
    }

    var body: some View {
        WindCurvedLabel(text: CompassDial.bearing(direction), isAtBottom: false, layout: layout)
    }
}

/// The wind's speed over `unit` in the middle of the glass.
private struct WindSpeedLabel: View {
    let speed: Measurement<UnitSpeed>?
    let isLoading: Bool
    let unit: WindSpeedUnit
    /// The glass's, which the speed and its unit scale with.
    let glassDiameter: CGFloat

    var body: some View {
        let numberSize = glassDiameter * 0.3
        let numberFont = Font.system(size: numberSize, weight: .medium, design: .rounded).monospacedDigit()

        ZStack {
            if let speed {
                // Into the room under the digits, which have no descenders.
                VStack(spacing: -numberSize * 0.11) {
                    Text(unit.number(speed))
                        .font(numberFont)
                        .contentTransition(.numericText())
                    Text(unit.localizedSymbol)
                        .font(.system(size: glassDiameter * 0.2, weight: .medium))
                }
                // Raised to look centered: the lines leave more room over the
                // digits than under the unit.
                .offset(y: -numberSize * 0.09)
                .transition(.blurReplace)
            } else if isLoading {
                ProgressView()
                    .transition(.blurReplace)
            } else {
                Text(verbatim: "--")
                    .font(numberFont)
                    .transition(.blurReplace)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
    }
}

private extension WindSpeedUnit {
    /// A speed in this unit to the nearest whole number, without the unit.
    func number(_ speed: Measurement<UnitSpeed>) -> String {
        speed.converted(to: unit).value.formatted(.number.precision(.fractionLength(0)))
    }
}
