//
//  HeaderScene.swift
//  App Store product page header
//
//  One frame of the header: the app's sky at one moment of the day, its
//  stars and clouds, and the Slide to Adjust control on Liquid Glass in the
//  middle. All of it is drawn by the app's own sky, star and cloud code.
//

import SwiftUI

struct HeaderScene: View {
    let moment: HeaderMoment

    /// How many stars the canvas holds.
    private static let starCount = 120.0
    /// How far down the canvas the pole the stars turn around is, as a share
    /// of its height. The same as in the app's skies.
    private static let poleHeight = 0.4

    /// How far down the canvas the clouds reach, as a share of its height,
    /// and how much of that they take to thin out, so they keep to the top
    /// and are gone by the control.
    private static let cloudDepth = 0.5
    private static let cloudFade = 0.7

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

                SlidePill(tapeOffset: moment.tapeOffset)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipped()
        // The app's skies are dark-mode only, and so is its glass over them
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

    /// The clouds across the top of the sky: this loop's, and the next
    /// loop's as they take over from them.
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
                    CloudDriftView(
                        cover: HeaderTimeline.cloudCover,
                        lighting: lighting,
                        skyHeight: size.height,
                        bottomFade: Self.cloudFade,
                        staticElapsed: pass.elapsed
                    )
                    .opacity(pass.weight)
                    // Added up, the two sets make one sky's worth of cloud
                    .blendMode(.plusLighter)
                }
            }
        }
        .compositingGroup()
        .frame(height: size.height * Self.cloudDepth)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
