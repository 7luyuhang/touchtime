//
//  MoonCompass.swift
//  touchtime
//
//  The moon details sheet's compass: where the moon is in the city's sky
//  at the time the sheet shows, on a north-up dial drawn like the watch's
//  Sun Position
//  (touchtimeWatch/Views/CompassDial.swift).
//

import SwiftUI

// MARK: - Layout

/// The moon compass's measurements, all scaled from the dial's diameter.
struct MoonCompassLayout {
    static let lineWidth: CGFloat = 1

    let diameter: CGFloat

    var center: CGPoint { CGPoint(x: diameter / 2, y: diameter / 2) }
    /// The dial's edge, inset to keep its line inside.
    var edgeRadius: CGFloat { (diameter - Self.lineWidth) / 2 }
    /// The outer band N, E, S, W and the degrees sit in.
    var labelBandWidth: CGFloat { diameter * 0.074 }
    /// Through the middle of the labels' band.
    var labelRadius: CGFloat { diameter / 2 - labelBandWidth / 2 }
    var labelFontSize: CGFloat { diameter * 0.045 }
    /// The track the moon travels in, inside the labels' band.
    var trackWidth: CGFloat { diameter * 0.145 }
    var trackOuterRadius: CGFloat { diameter / 2 - labelBandWidth }
    var trackInnerRadius: CGFloat { trackOuterRadius - trackWidth }
    /// Through the middle of the track, where the moon's center runs.
    var trackRadius: CGFloat { trackOuterRadius - trackWidth / 2 }
    /// The moon on its track, just inside the track's lines.
    var moonDiameter: CGFloat { trackWidth - 1 }

    /// `radius` from the center, `degrees` clockwise from the top.
    func point(atDegrees degrees: Double, radius: CGFloat) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }
}

// MARK: - Dial

/// The dial's rings, north up: N, E, S and W and the degrees between them
/// around the outside, a small tick between each two, and inside them the
/// moon's track.
struct MoonCompassDial: View {
    private static let labelDegrees = Array(stride(from: 0, to: 360, by: 30))
    /// Halfway between each two labels.
    private static let tickDegrees = labelDegrees.map { $0 + 15 }
    private static let tickSize = CGSize(width: 1.5, height: 6)
    /// The rings' and the ticks', lightening what's behind them.
    private static let lineColor = Color.white.opacity(0.12)
    private static let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    let layout: MoonCompassLayout

    /// `degrees` clockwise from north, in whole degrees and on the compass,
    /// as "114°SE".
    static func bearing(_ degrees: Double) -> String {
        let degrees = (Int(degrees.rounded()) % 360 + 360) % 360
        return "\(degrees)°\(directions[(degrees + 22) / 45 % 8])"
    }

    var body: some View {
        ZStack {
            Path { path in
                for radius in [layout.edgeRadius, layout.trackOuterRadius, layout.trackInnerRadius] {
                    path.addEllipse(in: CGRect(
                        x: layout.center.x - radius,
                        y: layout.center.y - radius,
                        width: radius * 2,
                        height: radius * 2
                    ))
                }
            }
            .stroke(Self.lineColor, lineWidth: MoonCompassLayout.lineWidth)
            .blendMode(.plusLighter)

            ForEach(Self.tickDegrees, id: \.self) { degrees in
                Capsule()
                    .fill(Self.lineColor)
                    .blendMode(.plusLighter)
                    .frame(width: Self.tickSize.width, height: Self.tickSize.height)
                    .rotationEffect(.degrees(Double(degrees)))
                    .position(layout.point(atDegrees: Double(degrees), radius: layout.labelRadius))
            }

            ForEach(Self.labelDegrees, id: \.self) { degrees in
                let label = Text(verbatim: degrees.isMultiple(of: 90) ? ["N", "E", "S", "W"][degrees / 90] : String(degrees))

                Group {
                    if degrees == 0 {
                        // Just clear of the lines either side of the labels,
                        // with the N cut out of it, as on the watch.
                        Circle()
                            .fill(.white)
                            .frame(width: layout.labelBandWidth - 2, height: layout.labelBandWidth - 2)
                            .overlay {
                                label.blendMode(.destinationOut)
                            }
                            .compositingGroup()
                    } else {
                        label.foregroundStyle(.white)
                    }
                }
                // Turned along the dial, and over across its bottom half
                // (E and W read along the top) to read left to right, as
                // on the watch.
                .scaleEffect(degrees > 90 && degrees < 270 ? -1 : 1)
                .rotationEffect(.degrees(Double(degrees)))
                .position(layout.point(atDegrees: Double(degrees), radius: layout.labelRadius))
            }
            .font(.system(size: layout.labelFontSize, weight: .semibold, design: .rounded))
        }
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// Brings the dial or the readout in as the moon shrinks out of the
/// middle, and out as it comes back: blurred, smaller and clear, like
/// blurReplace. It follows the moon's own progress rather than being a
/// transition, which can't turn back halfway: tapped open and shut
/// quickly, the last tap's copy was still fading out under the next.
struct MoonCompassReveal: ViewModifier, Animatable {
    /// 0 with the compass closed, 1 open, as the moon's.
    var progress: Double
    /// How far along the moon is before this starts to show.
    var start: Double = 0

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = min(max((progress - start) / (1 - start), 0), 1)
        let shown = t * t * (3 - 2 * t)
        content
            .opacity(shown)
            // None while hidden, so the closed compass costs nothing
            .blur(radius: shown > 0 ? (1 - shown) * 12 : 0)
            .scaleEffect(0.85 + 0.15 * shown)
    }
}

// MARK: - Moon on the dial

/// Takes the moon from the middle of the stage, full size, straight out to
/// its place on the dial's track, shrinking to fit it on the way.
struct MoonOrbitEffect: GeometryEffect {
    /// 0 in the middle, full size; 1 on the track.
    var progress: CGFloat
    /// Degrees clockwise from north, which is up.
    let azimuth: Double
    let radius: CGFloat
    /// The moon's size on the track over its size in the middle.
    let trackScale: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let angle = azimuth * .pi / 180
        let distance = radius * progress
        let scale = 1 + (trackScale - 1) * progress

        let transform = CGAffineTransform(
            translationX: size.width / 2 + distance * sin(angle),
            y: size.height / 2 - distance * cos(angle)
        )
        .scaledBy(x: scale, y: scale)
        .translatedBy(x: -size.width / 2, y: -size.height / 2)
        return ProjectionTransform(transform)
    }
}

// MARK: - Middle of the dial

/// The moon's direction and under it its height, centered together in the
/// middle of the dial.
struct MoonCompassReadout: View {
    let azimuth: Double
    /// Apparent degrees above the horizon, or nil while the moon is below it.
    let altitude: Double?

    @Environment(\.locale) private var locale

    private var altitudeText: String {
        let style = Measurement<UnitAngle>.FormatStyle(
            width: .narrow,
            locale: locale,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
        return Measurement(value: altitude ?? 0, unit: UnitAngle.degrees).formatted(style)
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: MoonCompassDial.bearing(azimuth))
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())

            Group {
                if altitude != nil {
                    Text("Altitude \(altitudeText)")
                } else {
                    Text("Below Horizon")
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .contentTransition(.numericText())
            .blendMode(.plusLighter)
        }
        // Any larger and it spills out of the dial's middle.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - Altitude

extension MoonAstronomy {
    /// The moon's altitude as it looks from the ground: its geocentric
    /// `altitude` lowered by parallax (about a degree, as the moon is near)
    /// and raised by refraction near the horizon (Sæmundsson).
    static func apparentAltitude(geocentric altitude: Double, distanceKilometers: Double) -> Double {
        let earthRadiusKilometers = 6378.14
        let parallax = asin(earthRadiusKilometers / distanceKilometers) * 180 / .pi
        let topocentric = altitude - parallax * cos(altitude * .pi / 180)
        guard topocentric > -1 else { return topocentric }
        let refractionArcminutes = 1.02 / tan((topocentric + 10.3 / (topocentric + 5.11)) * .pi / 180)
        return topocentric + refractionArcminutes / 60
    }
}
