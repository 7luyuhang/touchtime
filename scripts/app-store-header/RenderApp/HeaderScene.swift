//
//  HeaderScene.swift
//  App Store product page header
//
//  One frame of the header: the app's sky at one moment of the day, with its
//  stars and its clouds. All of it is drawn by the app's own sky, star and
//  cloud code.
//

import SwiftUI

struct HeaderScene: View {
    let moment: HeaderMoment

    /// How many stars the canvas holds.
    private static let starCount = 120.0
    /// How far down the canvas the pole the stars turn around is, as a share
    /// of its height. The same as in the app's skies.
    private static let poleHeight = 0.4

    /// Where the clouds are, down the canvas as shares of its height. On a
    /// phone the App Store lays the status bar and the page's buttons over
    /// the top two fifths of the header, so the clouds are at their thickest
    /// below the buttons, with fewer of them behind the buttons, none behind
    /// the status bar, and the horizon left clear.
    ///
    /// Where the clouds begin, with none of them above it.
    private static let cloudTop = 0.2
    /// Where there are as many of them as the sky has.
    private static let cloudFull = 0.55
    /// Where they start to thin out toward the horizon.
    private static let cloudThinning = 0.65
    /// Where the last of them are gone.
    private static let cloudBottom = 1.0
    /// How many steps the sky's cloud cover grows in, from none at `cloudTop`
    /// to all of it at `cloudFull`.
    private static let cloudSteps = 8

    var body: some View {
        let sky = SkyColorGradient(date: moment.date, timeZoneIdentifier: HeaderTimeline.timeZoneIdentifier)

        GeometryReader { proxy in
            ZStack {
                Rectangle()
                    .fill(gradient(of: sky))

                stars(in: proxy.size)
                    .opacity(sky.starOpacity)
                    .blendMode(.plusLighter)

                clouds(over: sky, in: proxy.size)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipped()
        // The app's skies are dark-mode only
        .environment(\.colorScheme, .dark)
    }

    /// The sky from zenith to horizon, as `SkyColorGradient.linearGradient()`
    /// has it, in colors fitted to the display beforehand (see `SkyGamut`).
    private func gradient(of sky: SkyColorGradient) -> LinearGradient {
        LinearGradient(
            colors: sky.oklabStops.map { SkyColorGradient.color(fromOKLab: SkyGamut.fitted($0)) },
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// The app's stars, turned around the pole by the timeline. `StarsView`
    /// can turn them itself, but goes by the clock as it does, and a frame
    /// has to come out the same whenever it's drawn.
    private func stars(in size: CGSize) -> some View {
        let pole = CGPoint(x: size.width / 2, y: size.height * Self.poleHeight)
        // A square around the pole that covers the canvas however far it's
        // turned, with as many stars to its area as the canvas has
        let side = 2 * hypot(pole.x, max(pole.y, size.height - pole.y))
        let count = Self.starCount * side * side / (size.width * size.height)

        return Color.clear.overlay {
            StarsView(starCount: Int(count.rounded()))
                .frame(width: side, height: side)
                // Counterclockwise, as they turn over the northern hemisphere
                .rotationEffect(.degrees(-moment.starTurn))
                .position(pole)
        }
    }

    /// The clouds across the sky: this loop's, and the next loop's as they
    /// take over from them.
    private func clouds(over sky: SkyColorGradient, in size: CGSize) -> some View {
        let skylight = sky.cloudLighting(cover: HeaderTimeline.cloudCover)
        // In colors fitted to the display beforehand, as the sky's are
        let lighting = CloudLighting(
            lit: SkyGamut.fitted(skylight.lit),
            shade: SkyGamut.fitted(skylight.shade),
            lightAngle: skylight.lightAngle
        )

        return ZStack {
            ForEach(moment.clouds.indices, id: \.self) { index in
                let pass = moment.clouds[index]
                if pass.weight > 0 {
                    // Toward the horizon the app's clouds thin out by
                    // themselves, breaking up into fewer and smaller ones.
                    // Toward the top they do the same here: the same clouds
                    // are drawn under less and less cover, each where the
                    // sky's cover has come down to it
                    ForEach(1...Self.cloudSteps, id: \.self) { step in
                        CloudDriftView(
                            cover: HeaderTimeline.cloudCover * Float(step) / Float(Self.cloudSteps),
                            lighting: lighting,
                            skyHeight: size.height,
                            bottomFade: 1 - Self.cloudThinning / Self.cloudBottom,
                            staticElapsed: pass.elapsed
                        )
                        .opacity(pass.weight)
                        .mask { Self.cloudShare(ofStep: step) }
                        // Added up, the steps make one set of clouds, and
                        // the two sets one sky's worth of cloud
                        .blendMode(.plusLighter)
                    }
                }
            }
        }
        .compositingGroup()
        .frame(height: size.height * Self.cloudBottom)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// How much of a step's clouds shows, down the height the clouds are
    /// drawn over: all of them where the sky's cover has grown to the
    /// step's, and none from where it's a step less or a step more, so that
    /// from one step to the next the one's clouds turn into the other's. The
    /// last step's, under the whole of the sky's cover, stay from there on
    /// down.
    private static func cloudShare(ofStep step: Int) -> LinearGradient {
        func point(_ step: Int) -> UnitPoint {
            let down = cloudTop + (cloudFull - cloudTop) * Double(step) / Double(cloudSteps)
            return UnitPoint(x: 0.5, y: down / cloudBottom)
        }
        let isLast = step == cloudSteps
        return LinearGradient(
            colors: isLast ? [.clear, .black] : [.clear, .black, .clear],
            startPoint: point(step - 1),
            endPoint: point(isLast ? step : step + 1)
        )
    }
}
