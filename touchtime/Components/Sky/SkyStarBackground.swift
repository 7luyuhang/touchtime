//
//  SkyBackgroundView.swift
//  touchtime
//
//  Created for background usage
//

import SwiftUI
import WeatherKit

// The stars (StarsView, and StarParticle for each star) live in Shared/ so the
// widget's Daylight ring and the Apple Watch app render the same stars.

struct SkyBackgroundView: View {
    let date: Date
    let timeZoneIdentifier: String
    var weatherCondition: WeatherCondition? = nil
    /// When true, the weather shows in the sky: an animated rainy-glass
    /// shader is layered on top whenever `weatherCondition` is a rainy one.
    var showWeatherEffects: Bool = false
    /// When true, clouds drift across the sky whenever `weatherCondition` is
    /// a cloudy one. Only a sky that fills a whole screen, sheet or pane shows
    /// them; cards, Home's rows and the details' time card among them, stay
    /// clear.
    var showClouds: Bool = false
    /// When true, snow falls through the sky, as through a card, whenever
    /// `weatherCondition` is a snowy one. Only Home's rows show it: in a city's
    /// details, snow falls around the time card instead.
    var showSnow: Bool = false
    /// When non-nil, the weather shaders are rendered as a single static frame
    /// at the given elapsed time. Used by `ImageRenderer` snapshots since
    /// `TimelineView` animations don't run during rendering.
    var staticWeatherElapsed: Float? = nil
    /// Tells this sky's clouds from another's: skies given the same text show
    /// the same clouds. Nil goes by the time zone, which cities can share.
    var cloudVariation: String? = nil
    /// How big the clouds are, as a share of the size they'd take from the
    /// sky's height. Below 1 they're smaller, and more of them show.
    var cloudScale: CGFloat = 1
    /// Where the clouds give out, in global coordinates, as the bottom edge of
    /// what sits over the top of the sky. The clouds are only drawn above it,
    /// thinning out toward it. Nil leaves them to thin out down the top half.
    var cloudsBottom: CGFloat? = nil
    /// Where the clouds give out to the side, in global coordinates, as the
    /// trailing edge of the part of the sky they're over. The clouds are only
    /// drawn short of it, thinning out toward it. Nil lets them run across
    /// the whole sky.
    var cloudsTrailing: CGFloat? = nil
    /// How wide the clouds are drawn, if wider than the sky, for one about to
    /// get that wide. Nil goes by the sky's width.
    var cloudsWidth: CGFloat? = nil
    /// Set to false when the containing card already applies clipping and
    /// border chrome around the complete card.
    var appliesCardChrome: Bool = true
    /// Draws the sky opaque, as it looks over black.
    var drawsOverBlack: Bool = false
    /// How many stars show at night, and how they turn (nil keeps them still).
    var starCount: Int = 25
    var starsMotion: StarsView.Motion? = nil

    // Create sky color gradient instance. Its colors take in all of the
    // weather's cloud, with or without clouds drawn over it, so this sky
    // matches the same city's anywhere else.
    private var skyColorGradient: SkyColorGradient {
        SkyColorGradient(
            date: date,
            timeZoneIdentifier: timeZoneIdentifier,
            weatherCondition: weatherCondition
        )
    }

    /// The sky is drawn this translucent, or as it looks this translucent
    /// over black.
    static let skyOpacity = 0.65

    private var rainIntensity: Float {
        guard showWeatherEffects, let condition = weatherCondition else { return 0 }
        return condition.rainIntensity
    }

    private var skyContent: some View {
        // Build the gradient once per body evaluation. `skyColorGradient` is a
        // computed property that constructs a new `SkyColorGradient` on every access
        // (each init does Calendar copies + dateComponents), and it was previously
        // read 5x per body. Reuse a single instance and its derived values.
        let gradient = skyColorGradient
        let starOpacity = gradient.starOpacity
        let cloudCover = weatherCondition?.cloudCover ?? 0
        return ZStack {
            // Fill the full bounding rectangle so the rain shader never samples
            // transparent pixels (which would show as black refractive halos
            // around drops near the rounded corners).
            Rectangle()
                .fill(drawsOverBlack ? gradient.linearGradientOverBlack(opacity: Self.skyOpacity) : gradient.linearGradient(opacity: Self.skyOpacity))
                .animation(.easeInOut(duration: 0.5), value: gradient.animationValue)

            // Stars overlay for nighttime
            if starOpacity > 0 {
                StarsView(starCount: starCount, motion: starsMotion)
                    .opacity(starOpacity)
                    .blendMode(.plusLighter)
                    .animation(.easeInOut(duration: 0.5), value: starOpacity)
                    .allowsHitTesting(false)
            }

            // Clouds for cloudy weather, over the stars they hide. Kept in
            // place under a clear sky too, so that they gather and clear
            // rather than cut in and out as the weather changes.
            if showClouds {
                SkyCloudsView(
                    gradient: gradient,
                    skyOpacity: Self.skyOpacity,
                    variation: cloudVariation ?? timeZoneIdentifier,
                    scale: cloudScale,
                    bottom: cloudsBottom,
                    trailing: cloudsTrailing,
                    minimumWidth: cloudsWidth,
                    staticElapsed: staticWeatherElapsed
                )
                .animation(.easeInOut(duration: 0.5), value: gradient.animationValue)
                .animation(.easeInOut(duration: 1.0), value: cloudCover)
            }
        }
        .rainFallEffect(intensity: rainIntensity, staticElapsed: staticWeatherElapsed)
        // Over the rain's shader, which can't draw the flakes' layers
        .overlay {
            if showSnow {
                SnowFallView(sky: gradient, isInFrame: true)
            }
        }
    }

    @ViewBuilder
    var body: some View {
        if appliesCardChrome {
            // Run effects on the full rectangle, then round the complete sky so
            // shaders keep enough sampling room near the corners.
            skyContent.skyBackgroundCardChrome()
        } else {
            skyContent
        }
    }
}

/// Clouds drifting over the top of a sky that fills the view, for cloudy
/// weather. They're sized by the whole sky, so they look as they would drawn
/// over all of it, but drawn only as far down and across as they show, so the
/// shader and its blur cover no more of it than that.
struct SkyCloudsView: View {
    /// The sky the clouds drift across: it lights them, and its weather says
    /// how cloudy it is.
    let gradient: SkyColorGradient
    /// Opacity of the sky, which the clouds take on too.
    let skyOpacity: Double
    /// Tells this sky's clouds from another's: skies given the same text show
    /// the same clouds.
    let variation: String
    /// How big the clouds are, as a share of the size they'd take from the
    /// sky's height. Below 1 they're smaller, and more of them show.
    var scale: CGFloat = 1
    /// Where the clouds give out, in global coordinates, as the bottom edge of
    /// what sits over the top of the sky. The clouds are only drawn above it,
    /// thinning out toward it. Nil leaves them to thin out down the top half.
    var bottom: CGFloat? = nil
    /// Where the clouds give out to the side, in global coordinates, as the
    /// trailing edge of the part of the sky they're over. The clouds are only
    /// drawn short of it, thinning out toward it. Nil lets them run across
    /// the whole sky.
    var trailing: CGFloat? = nil
    /// How wide the clouds are drawn, if wider than the sky and nothing sets
    /// `trailing`. Nil goes by the sky's width.
    var minimumWidth: CGFloat? = nil
    /// When non-nil, the clouds hold still as they are this many seconds in.
    /// Used for `ImageRenderer` snapshots, where animations don't run.
    var staticElapsed: Float? = nil

    /// How far down the sky the clouds reach, as a share of its height, when
    /// nothing sets `bottom`.
    private static let depth: CGFloat = 0.45
    /// How far up from `bottom` the clouds thin out, as a share of the way
    /// from the top of the sky.
    private static let bottomFade: CGFloat = 0.6
    /// How far in from `trailing` the clouds thin out, as a share of the way
    /// from the leading edge of the sky.
    private static let trailingFade: CGFloat = 0.3

    var body: some View {
        let cover = gradient.weatherCondition?.cloudCover ?? 0
        let clouds = { (skyHeight: CGFloat, bottomFade: CGFloat) in
            CloudDriftView(
                cover: cover,
                lighting: gradient.cloudLighting(cover: cover),
                skyOpacity: skyOpacity,
                variation: variation,
                scale: scale,
                skyHeight: skyHeight,
                bottomFade: bottomFade,
                trailingFade: trailing == nil ? 0 : Self.trailingFade,
                staticElapsed: staticElapsed
            )
        }

        Group {
            if let bottom {
                // Cut off, not resized, as those edges move
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .global)
                    clouds(proxy.size.height, Self.bottomFade)
                        .frame(width: width(across: frame), height: max(bottom - frame.minY, 0))
                        .clipped()
                }
            } else {
                // Only the top of the sky is cloudy; they thin out and are
                // gone before what sits further down
                GeometryReader { proxy in
                    clouds(proxy.size.height, 1 - 0.15 / Self.depth)
                        .frame(width: width(across: proxy.frame(in: .global)), height: proxy.size.height * Self.depth)
                        .clipped()
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// How wide the clouds are drawn over the sky at `frame`, in global
    /// coordinates: up to `trailing`, or nil for all the way across.
    private func width(across frame: CGRect) -> CGFloat? {
        guard let trailing else {
            return minimumWidth.map { max($0, frame.width) }
        }
        return max(trailing - frame.minX, 0)
    }
}

extension View {
    func skyBackgroundCardChrome(cornerRadius: CGFloat = 26) -> some View {
        clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.1), lineWidth: 1.0)
                .blendMode(.plusLighter)
        )
    }
}
