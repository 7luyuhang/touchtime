//
//  MoonCompass.swift
//  touchtime
//
//  The moon details sheet's compass: where the moon is in the city's sky
//  at the time the sheet shows, on the north-up CompassDial.
//

import SwiftUI

extension CompassDialLayout {
    /// The moon on its track, just inside the track's lines.
    var moonDiameter: CGFloat { trackWidth - 1 }
}

// MARK: - Reveal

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
            Text(verbatim: CompassDial.bearing(azimuth))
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
