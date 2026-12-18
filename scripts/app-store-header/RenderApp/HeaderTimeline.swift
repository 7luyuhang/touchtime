//
//  HeaderTimeline.swift
//  App Store product page header
//
//  One loop of the header video: a day in the sky over one city, from noon
//  round to the next noon, as the tick tape slides through it. Every frame
//  is a pure function of its number, and frame `frameCount` would be frame 0
//  again, so the video loops without a seam.
//

import Foundation

/// What the header shows in one frame.
struct HeaderMoment {
    /// The moment of the city's day the sky is drawn at.
    let date: Date
    /// How far the tick tape has slid, in the app's points, whatever size
    /// the header draws the control at. Later in the day is further right,
    /// as it is under a finger in the app.
    let tapeOffset: Double
    /// How far the stars have turned around the pole, in degrees.
    let starTurn: Double
    /// The clouds, as two sets of them to draw on top of each other: this
    /// loop's, and the ones the next loop starts with. Their weights add up
    /// to 1.
    let clouds: [CloudPass]

    /// One set of clouds, as far into its drift as `elapsed` seconds, drawn
    /// with `weight` of its full strength.
    struct CloudPass {
        let elapsed: Float
        let weight: Double
    }
}

struct HeaderTimeline {
    /// The city the sky is over, and the day it's drawn on. Far enough north,
    /// and early enough in spring, for clean air and a deep blue twilight
    /// (see `SkyColorGradient.Atmosphere`), on a day with a moon near full
    /// to light the night.
    static let timeZoneIdentifier = "Europe/Copenhagen"
    private static let day = DateComponents(year: 2027, month: 3, day: 21, hour: 12)
    /// How much of that sky is under cloud.
    static let cloudCover: Float = 0.4

    /// How far the tape slides in one loop, in the app's points. A whole
    /// number of the tape's 50-point pattern (five ticks, 10 points apart),
    /// so the ticks are back where they started when the loop is.
    private static let tapeTravel = 600.0
    /// How much the slide eases off around noon and midnight, as a share of
    /// its mean speed: it never stops, but lingers on the day and the night.
    private static let easing = 0.65
    /// How far the stars turn in one loop, in degrees. A real night would
    /// swing them half way round; this is a slower sky, for a calmer header.
    private static let starTurn = 36.0
    /// Seconds of the clouds' drift to each second of video.
    private static let cloudRate = 3.0
    /// The share of the loop over which one loop's clouds give way to the
    /// next's. In the dark, where it shows least.
    private static let cloudHandover = 0.42...0.58

    let frameCount: Int
    let framesPerSecond: Double

    private let dusk: SkyPassage
    private let dawn: SkyPassage

    init(frameCount: Int, framesPerSecond: Double) {
        self.frameCount = frameCount
        self.framesPerSecond = framesPerSecond

        let longitude = TimeZoneCoordinates.getCoordinate(for: Self.timeZoneIdentifier)?.longitude ?? 0
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: Self.timeZoneIdentifier) ?? .gmt
        let midday = calendar.date(from: Self.day) ?? .now

        let noon = Self.solarTurningPoint(near: midday, hourAngle: 0, longitude: longitude)
        let midnight = Self.solarTurningPoint(near: noon + 12 * 3600, hourAngle: 180, longitude: longitude)
        let nextNoon = Self.solarTurningPoint(near: noon + 24 * 3600, hourAngle: 0, longitude: longitude)
        dusk = SkyPassage(from: noon, to: midnight)
        dawn = SkyPassage(from: midnight, to: nextNoon)
    }

    func moment(atFrame frame: Int) -> HeaderMoment {
        // 0 at the loop's first frame, 1 where it starts over
        let phase = Double(frame) / Double(frameCount)
        // How far the slide has got: with the phase at noon and at midnight,
        // slowest there and fastest half way between them
        let progress = phase - Self.easing * sin(4 * .pi * phase) / (4 * .pi)

        let date = progress < 0.5
            ? dusk.date(atShare: progress * 2)
            : dawn.date(atShare: progress * 2 - 1)

        let seconds = Double(frame) / framesPerSecond
        let loopSeconds = Double(frameCount) / framesPerSecond
        // This loop's clouds, and the ones the next loop starts with, which
        // are where this loop's were a loop ago
        let elapsed = Self.cloudRate * seconds
        let handover = Self.smoothstep(
            (phase - Self.cloudHandover.lowerBound) / (Self.cloudHandover.upperBound - Self.cloudHandover.lowerBound)
        )
        return HeaderMoment(
            date: date,
            tapeOffset: Self.tapeTravel * progress,
            // Out of sight by day, so where they start over doesn't show
            starTurn: Self.starTurn * (progress - 0.5),
            clouds: [
                HeaderMoment.CloudPass(elapsed: Float(Self.cloudRate * loopSeconds + elapsed), weight: 1 - handover),
                HeaderMoment.CloudPass(elapsed: Float(elapsed), weight: handover),
            ]
        )
    }

    /// The moment near `date` when the sun's hour angle over `longitude` is
    /// `hourAngle` degrees: 0 for solar noon, 180 for solar midnight.
    private static func solarTurningPoint(near date: Date, hourAngle: Double, longitude: Double) -> Date {
        var result = date
        for _ in 0..<3 {
            let offset = (SolarCalculator.hourAngle(longitude: longitude, date: result) - hourAngle)
                .remainder(dividingBy: 360)
            // The sun's hour angle grows a degree every four minutes
            result -= offset * 240
        }
        return result
    }

    private static func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Half a day of sky, between solar noon and solar midnight, and how far
/// through its change of color each moment of it is.
///
/// The sky stands nearly still through the middle of the day and of the
/// night and turns over in the couple of hours around sunset and sunrise, so
/// a slide at an even pace through the clock would rush the part worth
/// seeing. Paced by color instead, the sky and its clouds change as much in
/// one second of the slide as in any other.
private struct SkyPassage {
    /// How many steps the passage is measured in: one every half minute.
    private static let stepCount = 1440
    /// The share of the pace that still goes by the clock, so every moment
    /// of the passage has its place in it, even where the colors hold.
    private static let clockShare = 0.01

    private let start: Date
    private let step: TimeInterval
    /// How far through the passage each step's end is, from 0 up to 1.
    private let shares: [Double]

    init(from start: Date, to end: Date) {
        self.start = start
        step = end.timeIntervalSince(start) / Double(Self.stepCount)

        var traveled = [0.0]
        var previous = Self.colors(at: start)
        for index in 1...Self.stepCount {
            let colors = Self.colors(at: start + Double(index) * step)
            let squares = zip(previous, colors).map { before, after -> Double in
                let delta = after - before
                return (delta * delta).sum()
            }
            traveled.append(traveled[index - 1] + (squares.reduce(0, +) / Double(squares.count)).squareRoot())
            previous = colors
        }

        let total = max(traveled[Self.stepCount], .leastNonzeroMagnitude)
        shares = traveled.enumerated().map { index, distance in
            (1 - Self.clockShare) * distance / total + Self.clockShare * Double(index) / Double(Self.stepCount)
        }
    }

    /// The moment `share` of the way through the passage's colors.
    func date(atShare share: Double) -> Date {
        let target = min(max(share, 0), 1)
        // The first step that ends at or past the target
        var low = 1
        var high = Self.stepCount
        while low < high {
            let middle = (low + high) / 2
            if shares[middle] < target {
                low = middle + 1
            } else {
                high = middle
            }
        }
        let span = shares[low] - shares[low - 1]
        let fraction = span > 0 ? (target - shares[low - 1]) / span : 0
        return start + (Double(low - 1) + fraction) * step
    }

    /// The colors the header draws the sky in at `date`, in OKLab: its five
    /// stops, zenith to horizon, and its clouds' lit and shaded sides.
    private static func colors(at date: Date) -> [SIMD3<Double>] {
        let sky = SkyColorGradient(date: date, timeZoneIdentifier: HeaderTimeline.timeZoneIdentifier)
        let lighting = sky.cloudLighting(cover: HeaderTimeline.cloudCover)
        return (sky.oklabStops + [lighting.lit, lighting.shade]).map(SkyGamut.fitted)
    }
}
