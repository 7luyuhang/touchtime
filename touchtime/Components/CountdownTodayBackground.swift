//
//  CountdownTodayBackground.swift
//  touchtime
//
//  What moves behind a pinned countdown's card on the day it has counted
//  down to: a grid of its cover emoji, sliding up it, or the colours of its
//  blurred cover photo, flowing around each other.
//

import SwiftUI
import UIKit

/// The cover emoji repeated behind the card in the staggered rows of an emoji
/// wallpaper, in all sizes and some out of focus, sliding up the card without
/// an end. Place it over the card's colour and clip it to the card.
struct EmojiGridView: View {
    let emoji: String
    let clock: DriftClock

    /// How far the grid slides up in a second, in points.
    private static let speed = 12.0

    var body: some View {
        // Sharp edges on the move look jerky at the weather's frame rate
        DriftTimeline(clock: clock, rate: 2) { elapsed in
            EmojiGrid(emoji: emoji)
                .offset(y: -(Self.speed * elapsed).truncatingRemainder(dividingBy: EmojiGrid.period))
                // Starting over isn't part of any animation of the card's
                .animation(nil, value: elapsed)
        }
        .opacity(0.4)
        .allowsHitTesting(false)
    }
}

/// The grid itself. It's only drawn once, as far down past the space it's given
/// as it takes for it to look the same again, and then just moved.
private struct EmojiGrid: View {
    let emoji: String

    /// From one emoji to the next along a row, and from row to row. Every
    /// other row is shifted by half a step.
    private static let spacing = CGSize(width: 80, height: 46)
    /// How many rows there are before they start over.
    private static let rows = 4
    /// How far down the grid is the same again.
    static let period = CGFloat(rows) * spacing.height
    /// How large the emojis are and how far out of focus, as if at random: each
    /// row goes through these from another one on. The largest are the most out
    /// of focus, as if they were closest, and so don't get in the text's way.
    private static let looks: [(size: CGFloat, blurRadius: CGFloat)] = [
        (22, 0), (34, 3), (15, 1), (28, 0), (40, 4), (17, 0), (25, 2),
    ]

    var body: some View {
        Canvas { context, size in
            // Columns on either side of the middle, and rows from the one
            // above the top edge, which can reach in
            let reach = Int((size.width / 2 / Self.spacing.width).rounded(.up))
            for row in 0...Int((size.height / Self.spacing.height).rounded(.up)) + 1 {
                let shift = row.isMultiple(of: 2) ? 0 : 0.5
                for column in -reach...reach {
                    let look = Self.looks[(row % Self.rows * 3 + column + reach) % Self.looks.count]
                    var icon = context
                    icon.addFilter(.blur(radius: look.blurRadius))
                    icon.draw(Text(emoji).font(.system(size: look.size)), at: CGPoint(
                        x: size.width / 2 + (CGFloat(column) + shift) * Self.spacing.width,
                        y: (CGFloat(row) - 0.5) * Self.spacing.height
                    ))
                }
            }
        }
        .padding(.bottom, -Self.period)
    }
}

/// The cover photo blurred, filling the card. On the day itself, and given a
/// clock to go by, its colours flow slowly around each other: they set off from
/// where they are in the photo, and return there when the card leaves the day.
/// With Reduce Motion they stay there.
struct BlurredPhotoView: View {
    let photo: UIImage
    let clock: DriftClock?
    let isToday: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let clock {
            let isFlowing = isToday && !reduceMotion
            DriftTimeline(clock: clock, isActive: isFlowing) { elapsed in
                PhotoFlow(photo: photo, elapsed: elapsed, strength: isFlowing ? 1 : 0)
            }
            .animation(.smooth(duration: 1.5), value: isFlowing)
        } else {
            PhotoFlow(photo: photo, elapsed: 0, strength: 0)
        }
    }
}

/// The blurred photo at one moment of its flow. How far that carries the colours
/// animates; the time is left out on purpose, so its steady updates don't cut
/// the animation short.
private struct PhotoFlow: View, Animatable {
    let photo: UIImage
    let elapsed: TimeInterval
    /// From 0, where the colours are where they are in the photo, to 1.
    var strength: Double

    /// How many times smaller than the card the photo is drawn to flow, to be
    /// scaled up to fill it: blurred, it has no detail more pixels would show.
    private static let reduction: CGFloat = 8
    /// The strength by which it has faded in over the still photo, whose blur
    /// comes out a little different along the card's edges.
    private static let fadedInStrength = 0.1

    var animatableData: Double {
        get { strength }
        set { strength = newValue }
    }

    var body: some View {
        ZStack {
            if strength < Self.fadedInStrength {
                blurred(photo, scale: 1)
                    .transition(.identity)
            }
            if strength > 0 {
                GeometryReader { card in
                    blurred(SmallPhoto.of(photo), scale: 1 / Self.reduction)
                        .visualEffect { [elapsed, strength] photo, proxy in
                            photo.layerEffect(
                                ShaderLibrary.photoFlow(
                                    .float2(proxy.size),
                                    .float(elapsed),
                                    .float(strength)
                                ),
                                // As far as the shader carries a colour
                                maxSampleOffset: CGSize(width: 0.27 * proxy.size.width, height: 0.27 * proxy.size.width)
                            )
                        }
                        .frame(width: card.size.width / Self.reduction, height: card.size.height / Self.reduction)
                        .scaleEffect(Self.reduction, anchor: .topLeading)
                }
                .opacity(min(strength / Self.fadedInStrength, 1))
                .transition(.identity)
            }
        }
    }

    private func blurred(_ photo: UIImage, scale: CGFloat) -> some View {
        Image(uiImage: photo)
            .resizable()
            .scaledToFill()
            .blur(radius: 24 * scale, opaque: true)
    }
}

/// Photos at about the size they're drawn at to flow, each decoded once: that
/// draws them anew for every frame, which would decode the JPEG of a full-size
/// photo again each time.
private enum SmallPhoto {
    private static let cache = NSCache<UIImage, UIImage>()
    /// The longer side, in pixels.
    private static let side: CGFloat = 200

    static func of(_ photo: UIImage) -> UIImage {
        if let small = cache.object(forKey: photo) { return small }

        let scale = min(1, side / max(photo.size.width, photo.size.height))
        // In whole pixels: the edge would fade out over part of one
        let size = CGSize(
            width: (photo.size.width * scale).rounded(.up),
            height: (photo.size.height * scale).rounded(.up)
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            photo.draw(in: CGRect(origin: .zero, size: size))
        }
        cache.setObject(small, forKey: photo)
        return small
    }
}

/// How long the backgrounds have been moving for. Home's cards all go by the
/// same one: as they fold into a stack or unfold, other views take the place
/// of those on screen, and have to carry on from where they were.
final class DriftClock {
    private(set) var elapsed: TimeInterval = 0
    private var lastFrame = Date.distantPast

    /// Moves on to the frame due at `date`, unless a card already has, and
    /// returns the seconds it has been moving for by then. A longer gap since
    /// the last frame is time in which every card held still: it doesn't count.
    func advance(to date: Date) -> TimeInterval {
        let step = date.timeIntervalSince(lastFrame)
        if step > 0 {
            elapsed += min(step, 2 * WeatherFrameSchedule.frameInterval)
            lastFrame = date
        }
        return elapsed
    }
}

/// Hands `content` the seconds it has been moving for by `clock`, a frame at a
/// time, in step with the rain and the clouds (see `WeatherFrameSchedule`), or
/// `rate` times as often. It only moves while it `isActive` and in sight: on
/// screen with nothing up over it, and the app in the foreground. Until then,
/// and always with Reduce Motion, it holds still.
private struct DriftTimeline<Content: View>: View {
    let clock: DriftClock
    var rate = 1.0
    var isActive = true
    @ViewBuilder let content: (TimeInterval) -> Content

    @State private var isVisible = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isWeatherPaused) private var isWeatherPaused

    var body: some View {
        let isPaused = !isActive || !isVisible || isWeatherPaused || scenePhase != .active || reduceMotion
        TimelineView(WeatherFrameSchedule(paused: isPaused, rate: rate)) { context in
            content(isPaused ? clock.elapsed : clock.advance(to: context.date))
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }
}
