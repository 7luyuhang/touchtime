//
//  CloudDrift.swift
//  touchtime
//
//  SwiftUI wrapper around the cloudDrift Metal shader, and the colors and
//  light the clouds take from the sky they drift across.
//

import SwiftUI

/// How the clouds in a sky are colored and lit. A vector, so that a change of
/// sky can animate from one lighting to the next.
nonisolated struct CloudLighting: VectorArithmetic {
    /// A cloud where the light falls on it, in OKLab.
    var lit: SIMD3<Double>
    /// A cloud where the light doesn't reach, in OKLab.
    var shade: SIMD3<Double>
    /// The way from a cloud to the light, in radians from straight up, turning
    /// left and on round toward the horizon.
    var lightAngle: Double

    static let zero = CloudLighting(lit: .zero, shade: .zero, lightAngle: 0)

    static func + (lhs: CloudLighting, rhs: CloudLighting) -> CloudLighting {
        CloudLighting(
            lit: lhs.lit + rhs.lit,
            shade: lhs.shade + rhs.shade,
            lightAngle: lhs.lightAngle + rhs.lightAngle
        )
    }

    static func - (lhs: CloudLighting, rhs: CloudLighting) -> CloudLighting {
        CloudLighting(
            lit: lhs.lit - rhs.lit,
            shade: lhs.shade - rhs.shade,
            lightAngle: lhs.lightAngle - rhs.lightAngle
        )
    }

    mutating func scale(by rhs: Double) {
        lit *= rhs
        shade *= rhs
        lightAngle *= rhs
    }

    var magnitudeSquared: Double {
        (lit * lit).sum() + (shade * shade).sum() + lightAngle * lightAngle
    }
}

extension SkyColorGradient {
    /// How clouds in this sky are colored and lit, with `cover` of it under
    /// cloud, in [0, 1]. They take their colors from the sky between them,
    /// the broken cloud left out: their lit faces take its horizon's color,
    /// close to white under a high sun and gold to coral around sunrise and
    /// sunset; their shade takes the sky overhead, grayed and lifted. The
    /// light comes from high on the left by day and swings down to the
    /// horizon with the sun, to catch the clouds from below.
    ///
    /// Under a deck of cloud, as on an overcast day or in the rain, the sun's
    /// colors don't get through: there's no glow of sunrise and sunset on
    /// the clouds, as there's none in the sky behind them, which has gone
    /// over to the deck's grays, and the clouds gray toward the colors'
    /// lightness alone. The thinner the deck, the lighter those grays, so a
    /// deck without rain stays pale.
    func cloudLighting(cover: Float) -> CloudLighting {
        let stops = oklabStopsBetweenClouds
        guard let zenith = stops.first, let horizon = stops.last else { return .zero }
        let white = SIMD3<Double>(1, 0, 0)

        // 0 under broken cloud, 1 under a deck that keeps the sun out
        let overcast = Self.cloudRamp(from: 0.6, to: 0.95, at: Double(cover))
        // 0 with the sun on the horizon, 1 once it is well up
        let day = Self.cloudRamp(from: -2, to: 22, at: solarAltitude)
        // 1 around sunrise and sunset, 0 well before and after, and none
        // under a deck, or where the sky behind has gone over to one's grays
        let glow = Self.cloudRamp(from: -7, to: -1, at: solarAltitude)
            * (1 - Self.cloudRamp(from: 2, to: 12, at: solarAltitude))
            * (1 - overcast)
            * (1 - cloudDeck)
        // 1 in the dark, 0 from civil twilight on
        let night = 1 - Self.cloudRamp(from: -18, to: -5, at: solarAltitude)

        var lit = horizon + (white - horizon) * (0.15 + 0.70 * day)
        // Faint as they are, clouds still stand out from a night sky
        lit.x += 0.05 * night
        // From the horizon's orange toward coral
        lit.y += 0.02 * glow
        lit.z -= 0.03 * glow

        var shade = zenith + (horizon - zenith) * 0.15
        let chroma = 0.75 - 0.40 * day
        shade.y *= chroma
        shade.z *= chroma
        shade.x += 0.24 * day + 0.11 * night + 0.08 * glow
        // Toward mauve
        shade.y += 0.025 * glow

        // A deck takes most of the color out of both, lit faces and shade,
        // and the rain more of it still
        let isRaining = weatherCondition?.isRainy ?? false
        let gray = 1 - (isRaining ? 0.7 : 0.45) * overcast
        lit.y *= gray
        lit.z *= gray
        shade.y *= gray
        shade.z *= gray

        // 0 with the sun on the horizon or under it, 1 once it is high
        let high = Self.cloudRamp(from: 1, to: 14, at: solarAltitude)
        let lightDegrees = 125 - 105 * high

        return CloudLighting(lit: lit, shade: shade, lightAngle: lightDegrees * .pi / 180)
    }

    /// Eases from 0 at `start` to 1 at `end`.
    private static func cloudRamp(from start: Double, to end: Double, at value: Double) -> Double {
        let t = min(max((value - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Clouds drifting across a sky, for cloudy weather. Goes above the sky and
/// its stars, which show through the gaps, and spans the sky's whole height:
/// the clouds thin out toward the bottom edge, the horizon.
struct CloudDriftView: View {
    /// How much of the sky is under cloud, in [0, 1]. Nothing is drawn at 0.
    var cover: Float
    var lighting: CloudLighting
    /// Opacity of the sky the clouds drift across, which they take on too.
    var skyOpacity: Double = 1
    /// Tells one sky from another: skies given the same text show the same
    /// clouds, others different ones. Changing it fades one sky's clouds out
    /// as the other's fade in.
    var variation: String = ""
    /// How big the clouds are, as a share of the size they take from the
    /// view's height. Below 1 they're smaller, and more of them show.
    var scale: CGFloat = 1
    /// The height of the whole sky, when the view covers only its top. The
    /// clouds take their size, and how they thin out toward the horizon, from
    /// it rather than from the view, so they're cut off as the view's height
    /// changes rather than growing and shrinking with it. Nil goes by the
    /// view's own height.
    var skyHeight: CGFloat? = nil
    /// How far up from the view's bottom edge the clouds thin out, as a share
    /// of its height, to be gone by the edge: they break up into fewer and
    /// smaller clouds, and fade. 0 leaves them cut off by it.
    var bottomFade: CGFloat = 0
    /// The same for the view's trailing edge, as a share of its width.
    var trailingFade: CGFloat = 0
    /// When non-nil, the clouds hold still as they are this many seconds in,
    /// rather than drifting. Used for `ImageRenderer` snapshots, where
    /// animations don't run.
    var staticElapsed: Float? = nil

    /// The clouds grow with the view's height, within these limits, so a
    /// short row and a tall card both hold a few.
    nonisolated fileprivate static let unitRange: ClosedRange<CGFloat> = 72...200
    /// How far the clouds are blurred, as a share of their size, so they're
    /// as soft whatever size they are.
    nonisolated fileprivate static let blurPerUnit: CGFloat = 0.0175
    /// How many pixels the clouds are drawn with to their blur's radius. The
    /// blur leaves no detail that more would show, so they're drawn smaller
    /// than the view, with only this many, and scaled up to fill it.
    nonisolated fileprivate static let pixelsPerBlur: CGFloat = 2

    var body: some View {
        let seed = Self.seed(for: variation)

        // SwiftUI animates a shader's arguments, the seed among them, and on
        // its way from one sky's to another's the seed would sweep the clouds
        // past by the dozen. So each sky's clouds are a view of their own,
        // and another sky's fade in as they fade out.
        ZStack {
            CloudDriftLayer(
                cover: cover,
                lighting: lighting,
                skyOpacity: skyOpacity,
                seed: seed,
                scale: scale,
                skyHeight: skyHeight,
                bottomFade: bottomFade,
                trailingFade: trailingFade,
                staticElapsed: staticElapsed
            )
            .id(seed)
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.5), value: seed)
        .allowsHitTesting(false)
    }

    /// A number in [0, 1) that stays the same for the same text, from one
    /// launch to the next.
    private static func seed(for variation: String) -> Float {
        // FNV-1a
        var hash: UInt32 = 2_166_136_261
        for byte in variation.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Float(hash >> 8) / Float(1 << 24)
    }
}

/// One sky's clouds, drifting while there are any to draw and they're in
/// sight.
private struct CloudDriftLayer: View {
    let cover: Float
    let lighting: CloudLighting
    let skyOpacity: Double
    let seed: Float
    let scale: CGFloat
    let skyHeight: CGFloat?
    let bottomFade: CGFloat
    let trailingFade: CGFloat
    let staticElapsed: Float?

    @State private var isVisible = false
    /// The moment the clouds hold still at while something is up over them,
    /// as they can still show past its edge.
    @State private var heldDate: Date?
    /// The moment the clouds last moved off again from, behind the clock by
    /// as long as they had held still, and when they did.
    @State private var resumed: (from: Date, at: Date)?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isWeatherPaused) private var isWeatherPaused

    /// Seconds after which the clouds' time starts over, as the shader's
    /// arithmetic gets coarser the larger the time is.
    private static let timePeriod: TimeInterval = 6 * 60 * 60
    /// Where the clouds hold still with Reduce Motion, in seconds.
    private static let stillElapsed: Float = 30
    /// How much faster than the clock the clouds' time runs while it's
    /// behind, so they drift back to where the same sky's clouds are
    /// anywhere else rather than jump there.
    private static let catchUpRate = 0.25

    var body: some View {
        if let elapsed = staticElapsed ?? (reduceMotion ? Self.stillElapsed : nil) {
            CloudDriftFrame(
                cover: cover,
                lighting: lighting,
                skyOpacity: skyOpacity,
                seed: seed,
                scale: scale,
                skyHeight: skyHeight,
                bottomFade: bottomFade,
                trailingFade: trailingFade,
                elapsed: elapsed
            )
        } else {
            // Only drive the shader while there are clouds to draw, the
            // view is on-screen with nothing up over it, and the app is in
            // the foreground
            let isInSight = cover > 0 && isVisible && scenePhase == .active
            // Not through the app's time in the background: back from it,
            // they're where the clock has them
            let isHeld = isWeatherPaused && scenePhase != .background
            TimelineView(WeatherFrameSchedule(paused: !isInSight || isWeatherPaused)) { context in
                CloudDriftFrame(
                    cover: cover,
                    lighting: lighting,
                    skyOpacity: skyOpacity,
                    seed: seed,
                    scale: scale,
                    skyHeight: skyHeight,
                    bottomFade: bottomFade,
                    trailingFade: trailingFade,
                    elapsed: Self.elapsed(at: heldDate ?? cloudDate(at: context.date))
                )
            }
            .onAppear {
                isVisible = true
                // Out of sight until now, they're where the clock has them
                resumed = nil
                heldDate = isHeld ? WeatherFrameSchedule.frameDate(at: .now) : nil
            }
            .onDisappear { isVisible = false }
            .onChange(of: isHeld) { _, isHeld in
                let now = WeatherFrameSchedule.frameDate(at: .now)
                if isHeld {
                    heldDate = cloudDate(at: now)
                } else if let heldDate {
                    // In sight, they carry on from where they held
                    resumed = isInSight ? (from: heldDate, at: now) : nil
                    self.heldDate = nil
                }
            }
        }
    }

    /// The moment the clouds are at by `date`: that same moment, or an
    /// earlier one while they still make up for having held still.
    private func cloudDate(at date: Date) -> Date {
        guard let resumed else { return date }
        // The timeline can still be on the frame before they moved off
        let sinceResumed = max(date.timeIntervalSince(resumed.at), 0)
        return min(resumed.from.addingTimeInterval((1 + Self.catchUpRate) * sinceResumed), date)
    }

    /// The clouds' time, read off the clock rather than counted from when the
    /// view appeared, so a sky's clouds carry on from where they had got to
    /// and are the same wherever that sky shows.
    private static func elapsed(at date: Date) -> Float {
        Float(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: timePeriod))
    }
}

/// The clouds at one moment. The cover and the lighting animate; the time is
/// left out on purpose, so its steady updates don't cut an animation of the
/// others short.
private struct CloudDriftFrame: View, Animatable {
    var cover: Float
    var lighting: CloudLighting
    let skyOpacity: Double
    let seed: Float
    let scale: CGFloat
    let skyHeight: CGFloat?
    let bottomFade: CGFloat
    let trailingFade: CGFloat
    let elapsed: Float

    @Environment(\.displayScale) private var displayScale

    var animatableData: AnimatablePair<Float, CloudLighting> {
        get { AnimatablePair(cover, lighting) }
        set {
            cover = newValue.first
            lighting = newValue.second
        }
    }

    var body: some View {
        let unitRange = CloudDriftView.unitRange
        let blurPerUnit = CloudDriftView.blurPerUnit
        // The blur thins the clouds out toward the edges it runs into, so
        // they're drawn that far past the view's edges, out of sight
        let overdraw = (3 * unitRange.upperBound * scale * blurPerUnit).rounded(.up)

        // Fills its space even with no clouds to draw. Shrunk to nothing, it
        // would take the frame it's clipped to along, and as clouds came or
        // went in an animation, that frame's edge would wipe them across the
        // sky.
        GeometryReader { proxy in
            if cover > 0 {
                // Premultiplied by the sky's opacity on their way to the shader
                let lit = SkyColorGradient.color(fromOKLab: lighting.lit).opacity(skyOpacity)
                let shade = SkyColorGradient.color(fromOKLab: lighting.shade).opacity(skyOpacity)
                // y runs down
                let toLight = CGPoint(x: -sin(lighting.lightAngle), y: -cos(lighting.lightAngle))
                let height = skyHeight ?? (proxy.size.height - 2 * overdraw)
                let unit = min(max(height, unitRange.lowerBound), unitRange.upperBound) * scale
                let blur = unit * blurPerUnit
                let reduction = max(displayScale * blur / CloudDriftView.pixelsPerBlur, 1)
                // As tall as the sky, overdraw included, however much of it
                // the view covers
                let size = CGSize(width: proxy.size.width, height: height + 2 * overdraw)
                // Gone by the view's bottom edge, short of the overdraw below
                let fadeEnd = proxy.size.height - overdraw
                let fadeStart = fadeEnd - bottomFade * (proxy.size.height - 2 * overdraw)
                // And by its trailing edge, short of the overdraw beside it
                let sideFadeEnd = proxy.size.width - overdraw
                let sideFadeStart = sideFadeEnd - trailingFade * (proxy.size.width - 2 * overdraw)

                // The shader runs once for each of the smaller view's
                // pixels, and is given its sizes in that view's points
                Rectangle()
                    .fill(.white)
                    .frame(width: proxy.size.width / reduction, height: proxy.size.height / reduction)
                    .colorEffect(
                        ShaderLibrary.cloudDrift(
                            .float2(size.width / reduction, size.height / reduction),
                            .float(unit / reduction),
                            .float(elapsed),
                            .float(cover),
                            .float(seed),
                            .color(lit),
                            .color(shade),
                            .float2(toLight),
                            .float2(fadeStart / reduction, fadeEnd / reduction),
                            .float2(sideFadeStart / reduction, sideFadeEnd / reduction)
                        )
                    )
                    .blur(radius: blur / reduction)
                    .scaleEffect(reduction, anchor: .topLeading)
            }
        }
        .padding(-overdraw)
    }
}
