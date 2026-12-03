//
//  SunCompass.swift
//  touchtime
//
//  The sun compass's sun and triangle, drawn like the watch's Sun Compass
//  (touchtimeWatch/Views/CitySunPositionView.swift): the sun on the dial's
//  track, and in the middle a glass triangle casting the sun's shadow.
//

import SwiftUI

// MARK: - Measurements

private extension CompassDialLayout {
    /// The sun on its track, with room between it and the track's rings.
    var sunDiameter: CGFloat { trackWidth * 0.6 }
    var sunOutlineWidth: CGFloat { max(diameter * 0.009, 2.5) }
    /// Where the sun rises and sets, on its track.
    var horizonDotDiameter: CGFloat { trackWidth * 0.2 }
    /// Where a tap on a horizon dot lands: across the track, and at least a
    /// fingertip wide.
    var horizonDotTapDiameter: CGFloat { max(trackWidth, 44) }

    /// From the triangle's center to where its sides would meet.
    var triangleRadius: CGFloat { diameter * 0.14 }
    var triangleCornerRadius: CGFloat { triangleRadius * 0.14 }
    /// Centered on its bounds the triangle looks low under its wide base, and
    /// on its middle a little high; this puts it between.
    var triangleDrop: CGFloat { triangleRadius * 0.058 }

    /// Points around the triangle's rounded outline, which the shadow is
    /// swept from: each rounded corner by its middle and two points either
    /// side.
    var triangleOutline: [CGPoint] {
        // A 60° corner's circle sits twice its radius in from the point.
        let cornerCenterRadius = triangleRadius - triangleCornerRadius * 2
        return [0, 120, 240].flatMap { corner in
            let cornerCenter = point(atDegrees: Double(corner), radius: cornerCenterRadius)
            return stride(from: -60.0, through: 60, by: 20).map { offset in
                let angle = (Double(corner) + offset) * .pi / 180
                return CGPoint(
                    x: cornerCenter.x + triangleCornerRadius * sin(angle),
                    y: cornerCenter.y - triangleCornerRadius * cos(angle)
                )
            }
        }
    }

    /// How tall the triangle stands, for its shadow's length.
    var triangleHeight: CGFloat { triangleRadius * 0.78 }
    /// The shadow at its longest, as the sun meets the horizon: past the
    /// track's inner ring.
    var maxShadowLength: CGFloat { max(trackInnerRadius - triangleRadius, 1) * 1.3 }
}

// MARK: - Sun

extension SolarCalculator {
    /// The sun's altitude at sunrise and sunset: its upper edge on the
    /// horizon, raised by refraction.
    static let horizonAltitude = -0.833
    /// Civil dawn and dusk, from which the sun compass's sun is outlined.
    static let civilTwilightAltitude = -6.0

    /// How much of the sun's light reaches the ground, from 0 to 1 as its
    /// disc, about half a degree across, clears the horizon at sunrise.
    static func sunlight(atAltitude altitude: Double) -> Double {
        smoothstep(from: horizonAltitude, to: horizonAltitude + 0.53, value: altitude)
    }

    /// Degrees clockwise from north that the sun rises at, at `latitude` on
    /// the day of `date`, as its upper edge clears the horizon. It sets as
    /// far round the other way. Nil through a polar day or night.
    static func sunriseAzimuth(latitude: Double, date: Date) -> Double? {
        let declination = subsolarPoint(date: date).latitude * .pi / 180
        let latitude = latitude * .pi / 180
        let altitude = horizonAltitude * .pi / 180
        let cosAzimuth = (sin(declination) - sin(latitude) * sin(altitude)) / (cos(latitude) * cos(altitude))
        guard abs(cosAzimuth) <= 1 else { return nil }
        return acos(cosAzimuth) * 180 / .pi
    }

    /// The sun's altitude as it looks from the ground: its geometric
    /// `altitude` raised by refraction near the horizon (Sæmundsson).
    static func apparentAltitude(geometric altitude: Double) -> Double {
        guard altitude > -1 else { return altitude }
        let refractionArcminutes = 1.02 / tan((altitude + 10.3 / (altitude + 5.11)) * .pi / 180)
        return altitude + refractionArcminutes / 60
    }
}

/// The sun on the dial's track, as on the daylight ring: a disc while it's
/// light out, and an outline from civil dusk to dawn.
struct SunOrbit: View, Animatable {
    /// Degrees clockwise from the top of the dial.
    var azimuth: Double
    let isFilled: Bool
    let isLive: Bool
    /// The sun's color while live, in place of white.
    let liveColor: Color
    let layout: CompassDialLayout

    var animatableData: Double {
        get { azimuth }
        set { azimuth = newValue }
    }

    var body: some View {
        let fill: CGFloat = isFilled ? 1 : 0
        let disc = SunDisc(fill: fill, lineWidth: layout.sunOutlineWidth)

        ZStack {
            disc
                .fill(.white, style: FillStyle(eoFill: true))
                .opacity(isLive ? 0 : 1)
                .blendMode(.plusLighter)

            // Unblended, as lightening the sky washes the color out, and over
            // the white rather than in its place, as switching blend modes
            // blinks
            disc
                .fill(liveColor, style: FillStyle(eoFill: true))
                .opacity(isLive ? 1 : 0)
        }
        .background {
            // A layer of its own: plusDarker on the white disc would make it vanish.
            Circle()
                .fill(.black.opacity(0.05))
                .blur(radius: layout.sunDiameter * 0.18)
                .offset(y: layout.sunDiameter * 0.09)
                .blendMode(.plusDarker)
                .opacity(fill)
        }
        .animation(.smooth, value: fill)
        .frame(width: layout.sunDiameter, height: layout.sunDiameter)
            .position(layout.point(atDegrees: azimuth, radius: layout.trackRadius))
            .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// The sun rising or setting.
enum SunHorizonCrossing {
    case sunrise
    case sunset
}

/// Where the sun rises and sets, small glass dots on its track, turned with
/// the dial. Tapping one goes to the sun rising or setting there.
struct SunHorizonDots: View, Animatable {
    /// Degrees clockwise from north that the sun rises at. It sets as far
    /// round the other way.
    var sunriseAzimuth: Double
    /// How far the dial is turned counterclockwise, in degrees.
    var heading: Double
    let layout: CompassDialLayout
    let onTap: (SunHorizonCrossing) -> Void

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(sunriseAzimuth, heading) }
        set {
            sunriseAzimuth = newValue.first
            heading = newValue.second
        }
    }

    var body: some View {
        ZStack {
            dot(atAzimuth: sunriseAzimuth, for: .sunrise)
            dot(atAzimuth: 360 - sunriseAzimuth, for: .sunset)
        }
        .frame(width: layout.diameter, height: layout.diameter)
    }

    private func dot(atAzimuth azimuth: Double, for crossing: SunHorizonCrossing) -> some View {
        Color.clear
            .frame(width: layout.horizonDotDiameter, height: layout.horizonDotDiameter)
            // Clear, as the triangle's glass is
            .glassEffect(.clear, in: Circle())
            .frame(width: layout.horizonDotTapDiameter, height: layout.horizonDotTapDiameter)
            .contentShape(Circle())
            .onTapGesture {
                onTap(crossing)
            }
            .position(layout.point(atDegrees: azimuth - heading, radius: layout.trackRadius))
    }
}

/// The sun's way round its track from sunrise to sunset, lit as the watch's
/// weather ring is from now: brightest where the sun rises, rounding off
/// around its dot there, and fading the way it goes to all but nothing where
/// it sets. Turned with the dial.
struct SunDayGlow: View, Animatable {
    /// Where the sun rises, where it's brightest.
    private static let opacity = 0.14
    /// How far the light would reach before it's faded away, in the sun's
    /// ways from sunrise to sunset: past sunset, so it's all but gone there.
    private static let reachScale = 1.4
    /// The furthest `RingGlow`'s light reaches, half way round.
    private static let maxReach = 180.0

    /// Degrees clockwise from north that the sun rises at. It sets as far
    /// round the other way.
    var sunriseAzimuth: Double
    /// How far the dial is turned counterclockwise, in degrees.
    var heading: Double
    /// Whether the sun goes round clockwise, passing south of overhead,
    /// rather than counterclockwise by the north.
    let passesSouth: Bool
    let layout: CompassDialLayout

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(sunriseAzimuth, heading) }
        set {
            sunriseAzimuth = newValue.first
            heading = newValue.second
        }
    }

    var body: some View {
        // Degrees round the dial from sunrise to sunset, the way the sun goes
        let way = passesSouth ? 360 - 2 * sunriseAzimuth : 2 * sunriseAzimuth
        let reach = min(way * Self.reachScale, Self.maxReach)
        // Any further, and the band would come round into the light reaching
        // the other way
        let length = min(way, reach)

        RingGlow(
            bandWidth: layout.trackWidth,
            opacity: Self.opacity,
            reach: reach,
            counterclockwiseLength: passesSouth ? 0 : length,
            clockwiseLength: passesSouth ? length : 0
        )
        .frame(width: layout.trackOuterRadius * 2, height: layout.trackOuterRadius * 2)
        .rotationEffect(.degrees(sunriseAzimuth - heading))
        .blendMode(.plusLighter)
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

// MARK: - Triangle

/// The glass triangle in the middle of the dial, pointing to its top, which
/// casts the sun's shadow on the sky: away from the sun, longer as it sinks,
/// and gone once it sets. Tapping it turns the live compass on and off, and
/// it's tinted while it's on.
struct SunCompassTriangle: View {
    /// The sun's degrees clockwise from the top of the dial.
    let sunAzimuth: Double
    /// The sun's degrees above the horizon.
    let sunAltitude: Double
    let isLive: Bool
    let liveColor: Color
    let layout: CompassDialLayout
    let onTap: () -> Void

    var body: some View {
        let shape = RoundedTriangle(cornerRadius: layout.triangleCornerRadius)

        Color.clear
            .frame(width: layout.triangleRadius * 2, height: layout.triangleRadius * 2)
            .glassEffect(.clear.tint(isLive ? liveColor : nil).interactive(), in: shape)
            // Over the glass, as behind it the glass would bend the shadow
            // into its edges and corners
            .overlay {
                TriangleShadow(azimuth: sunAzimuth, altitude: sunAltitude, layout: layout)
            }
            .contentShape(shape)
            .onTapGesture(perform: onTap)
            .accessibilityElement()
            .accessibilityLabel("Sun Compass")
            .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction {
                onTap()
            }
            .offset(y: layout.triangleDrop)
            .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// The triangle's shadow, cast away from the sun as on the watch: as long as
/// the sun's altitude makes it, fading along its length, and gone once the
/// sun sets.
private struct TriangleShadow: View, Animatable {
    private static let opacity = 0.24

    /// The sun's degrees clockwise from the top of the dial.
    var azimuth: Double
    /// The sun's degrees above the horizon.
    var altitude: Double
    let layout: CompassDialLayout

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(azimuth, altitude) }
        set {
            azimuth = newValue.first
            altitude = newValue.second
        }
    }

    private var length: CGFloat {
        // Below the horizon the shadow holds its longest length as it fades.
        let elevation = max(altitude, 0.5) * .pi / 180
        let length = layout.triangleHeight / tan(elevation)
        // Ease toward the longest, rather than stopping there, so a low sun's
        // shadow keeps changing as it nears the horizon.
        return layout.maxShadowLength * tanh(length / layout.maxShadowLength)
    }

    var body: some View {
        let center = layout.center
        let radians = azimuth * .pi / 180
        // Away from the sun.
        let away = CGVector(dx: -sin(radians), dy: cos(radians))
        let length = max(length, 0.5)
        let outline = layout.triangleOutline

        // Along each side's sweep. The longer the shadow, the nearer its end
        // fades to nothing.
        let falloff = Gradient(colors: [
            .black.opacity(Self.opacity),
            .black.opacity(Self.opacity * pow(1 - Double(length / layout.maxShadowLength), 2))
        ])

        // From the triangle's farthest reach along the shadow to the shadow's end.
        let reach = outline.map { ($0.x - center.x) * away.dx + ($0.y - center.y) * away.dy }.max() ?? 0
        let blurStart = CGPoint(x: center.x + away.dx * reach, y: center.y + away.dy * reach)
        let blurEnd = CGPoint(x: blurStart.x + away.dx * length, y: blurStart.y + away.dy * length)

        return Canvas { context, size in
            func drawSweeps(in context: inout GraphicsContext) {
                for (index, start) in outline.enumerated() {
                    let end = outline[(index + 1) % outline.count]
                    let side = hypot(end.x - start.x, end.y - start.y)
                    guard side > 0 else { continue }
                    // Outward, as the outline runs clockwise.
                    let normal = CGVector(dx: (end.y - start.y) / side, dy: (start.x - end.x) / side)
                    let facing = normal.dx * away.dx + normal.dy * away.dy
                    guard facing > 0 else { continue }

                    var sweep = Path()
                    sweep.addLines([
                        start,
                        end,
                        CGPoint(x: end.x + away.dx * length, y: end.y + away.dy * length),
                        CGPoint(x: start.x + away.dx * length, y: start.y + away.dy * length)
                    ])
                    sweep.closeSubpath()
                    // Shaded by how far the shadow has fallen from this side.
                    let depth = length * facing
                    context.fill(sweep, with: .linearGradient(
                        falloff,
                        startPoint: start,
                        endPoint: CGPoint(x: start.x + normal.dx * depth, y: start.y + normal.dy * depth)
                    ))
                }
            }

            // Crisp where the shadow leaves the triangle and softer toward its
            // end: a sharp copy and a blurred one, crossfaded along its length.
            let bounds = Path(CGRect(origin: .zero, size: size))
            for (blur, colors) in [(0.6, [Color.black, .clear]), (0.6 + length * 0.16, [Color.clear, .black])] {
                var layer = context
                layer.addFilter(.blur(radius: blur))
                layer.blendMode = .plusLighter
                layer.drawLayer { content in
                    drawSweeps(in: &content)
                    content.blendMode = .destinationIn
                    content.fill(bounds, with: .linearGradient(
                        Gradient(colors: colors),
                        startPoint: blurStart,
                        endPoint: blurEnd
                    ))
                }
            }

            // Off the glass it's drawn over
            context.blendMode = .destinationOut
            context.fill(
                RoundedTriangle(cornerRadius: layout.triangleCornerRadius).path(in: CGRect(
                    x: center.x - layout.triangleRadius,
                    y: center.y - layout.triangleRadius,
                    width: layout.triangleRadius * 2,
                    height: layout.triangleRadius * 2
                )),
                with: .color(.black)
            )
        }
        .frame(width: layout.diameter, height: layout.diameter)
        .opacity(SolarCalculator.sunlight(atAltitude: altitude))
        .blendMode(.plusDarker)
        .allowsHitTesting(false)
    }
}

/// An equilateral triangle pointing up, its corners rounded.
private struct RoundedTriangle: Shape {
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let vertices = [0.0, 120, 240].map { degrees in
            let angle = degrees * .pi / 180
            return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
        }
        let start = CGPoint(x: (vertices[2].x + vertices[0].x) / 2, y: (vertices[2].y + vertices[0].y) / 2)

        var path = Path()
        path.move(to: start)
        for index in vertices.indices {
            path.addArc(
                tangent1End: vertices[index],
                tangent2End: vertices[(index + 1) % vertices.count],
                radius: cornerRadius
            )
        }
        path.closeSubpath()
        return path
    }
}

private func smoothstep(from edge0: Double, to edge1: Double, value: Double) -> Double {
    let t = min(max((value - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
}
