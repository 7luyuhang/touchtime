//
//  Ball.swift
//  touchtime
//
//  What sets a ball apart from what else floats on the water of
//  WaterSurface.swift. It's as light as it's large: it's tossed in from the left,
//  and goes on a way as a finger lets go of it. It doesn't turn, and rolls over
//  rather than lean, ever so slowly while nothing disturbs it. The deeper it lies
//  in the water, the wider it is where it meets that, and there it shines.
//

import SwiftUI

/// How a ball lies in the water, seen from as far up as it is in its pictures:
/// 28°. All of it is in half widths of the ball.
nonisolated enum BallInWater {
    /// How much there is to see from there of what stands upright, and of what
    /// lies on the water toward the viewer.
    private static let upright = cos(28 * Double.pi / 180)
    private static let flat = sin(28 * Double.pi / 180)
    /// How high its middle is over the water that carries it, and how high up
    /// that's seen.
    private static let floating = 0.74
    static let middle = upright * floating
    /// How much higher than that it's seen as the last of it comes out of the
    /// water.
    private static let clear = upright * (upright - floating)

    /// What its pictures take up around where it is on the water: its middle is in
    /// the middle of them.
    static let bounds = CGRect(x: -1.1, y: -1.1 - middle, width: 2.2, height: 2.2)

    /// The lower edge of what there is to see of it, from the left to the right,
    /// as it's seen `raised` that much higher than it floats. It's down from where
    /// its middle would be on the water.
    static func waterline(raised: Double = 0) -> [CGPoint] {
        let steps = 0...24
        guard raised < clear else {
            // There's no water before it: that's below all of it
            return steps.map { _ in CGPoint(x: 0, y: 1.03 - upright * upright) }
        }
        // It meets the water in a circle. What's in front of that shows, up to
        // where it goes around the ball's outline on either side
        let high = max(floating + raised / upright, 0), reach = (1 - high * high).squareRoot()
        let side = asin(min(high * flat / (upright * reach), 1))
        return steps.map { step in
            let angle = .pi - side - (.pi - 2 * side) * Double(step) / Double(steps.upperBound)
            return CGPoint(x: reach * cos(angle), y: flat * reach * sin(angle))
        }
    }
}

/// How a ball goes on from a hand: through the air first, and then over the
/// water, which soon holds it back.
nonisolated struct BallFlight: Equatable {
    /// How fast it rolls over to the right in the air, in radians a second.
    let spin: Double
    /// How far it goes up before it comes down. At 1 it only falls.
    var arc = 1.0

    /// What there's left of it on the water: as much as it goes, or rolls, in the
    /// air in so many seconds. About two thirds of that take it so long.
    private static let skid = (left: 0.15, time: 0.6)
    private static let roll = (left: 0.39, time: 0.75)

    /// How someone tosses it in: from how far to the right of where it's to float,
    /// and how high over that, in half widths of it, and how many seconds it's in
    /// the air for.
    static let toss = (from: SIMD2(-5.1, 1.94), time: 0.7, flight: BallFlight(spin: 5, arc: 1.96))

    /// Seconds in which it would go as far as it will, at the pace it's let go with,
    /// if it's in the air for the first `duration` of them.
    static func sliding(for duration: TimeInterval) -> TimeInterval {
        duration + skid.left
    }

    /// How much of its way there's left `since` it was let go, over the water and
    /// down to it, if it's in the air for the first `duration` seconds of that.
    func left(after since: TimeInterval, of duration: TimeInterval) -> SIMD3<Double> {
        let slid = Self.left(of: Self.skid, after: since - duration) / Self.sliding(for: duration)
        let fallen = min(since / duration, 1)
        return SIMD3(slid, slid, (1 - fallen) * (1 + arc * fallen))
    }

    /// How far it has yet to roll to the right then, in radians.
    func rollLeft(after since: TimeInterval, of duration: TimeInterval) -> Double {
        spin * Self.left(of: Self.roll, after: since - duration)
    }

    /// How many seconds' worth there's left of either, `landed` seconds after it
    /// came down: less than nothing while it's in the air.
    private static func left(of way: (left: Double, time: TimeInterval), after landed: TimeInterval) -> Double {
        guard landed > 0 else { return way.left - landed }
        // None of it by the time it's at rest
        let last = exp(-VesselFall.resting / way.time)
        return way.left * max(exp(-landed / way.time) - last, 0) / (1 - last)
    }
}

nonisolated extension BallFlight {
    /// From a hand that turns it that fast, in radians a second, and goes `speed`
    /// half widths of it a second to the right: it rolls that way then.
    init(turning: Double, going speed: Double) {
        self.init(spin: min(max(turning + 0.83 * speed, -6), 6))
    }
}

/// The pictures of a ball. However far it has rolled, its outline is the same, and
/// the light comes from where it did. So in those from over the water it keeps
/// still, and the light goes around it to the left, a little further from one to
/// the next. Turned to the right as far as it has rolled, the one for that has the
/// light where it belongs. What's printed on it is on the same spot in all of them,
/// and stays sharp as one fades into the next. The water sees it at a slant from
/// below, so in those it does roll.
nonisolated enum BallPictures {
    /// Seconds in which it comes by another of them at least, left to itself.
    private static let pause: TimeInterval = 8

    /// Which of `count` of them comes closest to how it looks once it has `rolled`
    /// that far to the right, in radians.
    static func index(at rolled: Double, of count: Int) -> Int {
        wrapped(Int(place(of: rolled, in: count).rounded()), in: count)
    }

    /// How far it has rolled in that one, within half a turn either way.
    static func closest(to rolled: Double, of count: Int) -> Double {
        (2 * .pi * place(of: rolled, in: count).rounded() / Double(count)).remainder(dividingBy: 2 * .pi)
    }

    /// The two of them it's between then, and how much there is to see of the
    /// second.
    static func neighbors(of rolled: Double, in count: Int) -> (last: Int, next: Int, share: Double) {
        let place = place(of: rolled, in: count), last = place.rounded(.down)
        return (wrapped(Int(last), in: count), wrapped(Int(last) + 1, in: count), place - last)
    }

    /// Goes through `pictures` as it rolls by itself, for good, in step with water
    /// that started at `beginning`. `rolled` is how far it has so many seconds into
    /// that, and after every `turn` it all begins again.
    static func turning(
        through pictures: [CGImage], as rolled: (TimeInterval) -> Double, every turn: TimeInterval,
        beginning: CFTimeInterval
    ) -> CAAnimation? {
        let rate = 12.0, steps = rate * turn
        let passed = passed(
            as: (0...Int(steps + rate * pause)).map { rolled(Double($0) / rate) }, of: pictures.count
        )
        guard let first = passed.first else { return nil }
        // A turn before that, or it wouldn't have begun yet
        let turning = fading(
            through: passed.prefix { $0.step < first.step + steps - 0.5 } + [(first.step + steps, first.index)],
            of: pictures, rate: rate, from: beginning - turn
        )
        turning?.repeatCount = .infinity
        turning?.preferredFrameRateRange = .calm
        return turning
    }

    /// Goes through them as something has it roll, from `time` on. It has `rolled`
    /// that far at each of `rate` steps a second, and so many seconds after the last
    /// of them as far as `itself` has it. Nil if it holds still then.
    static func passing(
        through pictures: [CGImage], as rolled: [Double], thenBy itself: ((TimeInterval) -> Double)?,
        rate: Double, from time: CFTimeInterval
    ) -> CAAnimation? {
        guard let start = rolled.first, let rest = rolled.last else { return nil }
        let further = itself.map { itself in (1...Int(rate * pause)).map { itself(Double($0) / rate) } } ?? []
        var passed = passed(as: rolled + further, of: pictures.count)
        // Up to the first it comes by on its own, where it's in step with that
        let end = Double(rolled.count - 1)
        if let last = passed.firstIndex(where: { $0.step >= end }) {
            passed.removeSubrange((last + 1)...)
        } else {
            passed.append((end, index(at: rest, of: pictures.count)))
        }
        // By now it's some of the way to the first, from the one on its other side
        let (last, next, share) = neighbors(of: start, in: pictures.count)
        let isOnward = passed[0].index == next, seen = isOnward ? share : 1 - share
        passed.insert((-passed[0].step * seen / max(1 - seen, 0.05), isOnward ? last : next), at: 0)
        return fading(through: passed, of: pictures, rate: rate, from: time)
    }

    /// Which of `count` of them it comes by as it rolls, and when that is. It has
    /// `rolled` that far at each of evenly spaced steps. On its way from one to the
    /// next, the one fades into the other.
    private static func passed(as rolled: [Double], of count: Int) -> [(step: Double, index: Int)] {
        let places = rolled.map { place(of: $0, in: count) }
        var passed: [(step: Double, index: Int)] = []
        for (step, (last, next)) in zip(places, places.dropFirst()).enumerated() {
            let from = Int(last.rounded(.down)), to = Int(next.rounded(.down))
            guard from != to else { continue }
            // It may come by more than one in a step, and from either side
            let between: [Int] = from < to ? Array(from + 1...to) : (to + 1...from).reversed()
            passed += between.map { (Double(step) + (Double($0) - last) / (next - last), wrapped($0, in: count)) }
        }
        return passed
    }

    /// Fades through those of `pictures` that it has `passed`, at `rate` steps a
    /// second from `start` on.
    private static func fading(
        through passed: [(step: Double, index: Int)], of pictures: [CGImage], rate: Double, from start: CFTimeInterval
    ) -> CAAnimation? {
        guard let first = passed.first?.step, let last = passed.last?.step, last > first else { return nil }
        let fading = CAKeyframeAnimation(keyPath: "contents")
        fading.values = passed.map { pictures[$0.index] }
        fading.keyTimes = passed.map { NSNumber(value: ($0.step - first) / (last - first)) }
        fading.duration = (last - first) / rate
        fading.beginTime = start + first / rate
        // It goes on in the background too
        fading.isRemovedOnCompletion = false
        return fading
    }

    /// Where among `count` of them it is once it has `rolled` that far.
    private static func place(of rolled: Double, in count: Int) -> Double {
        rolled / (2 * .pi) * Double(count)
    }

    private static func wrapped(_ index: Int, in count: Int) -> Int {
        (index % count + count) % count
    }
}

/// The thin line of light where the water climbs up the side of a ball. It catches
/// the sky there, now here and now there, as the water laps at it.
struct Meniscus {
    let layer = CALayer()
    /// Where the water meets it: nothing shows but along that.
    let line = CAShapeLayer()
    private let glints: [(layer: CAGradientLayer, glint: Glint)]

    /// Some of that light, in half widths of the ball.
    private struct Glint {
        /// Where it's brightest, to the right of the ball's middle, how far it goes
        /// to either side of there, and how bright it is.
        let middle: Double
        let reach: Double
        let opacity: Float
        /// How it wanders along the line.
        var wanders: [Swing] = []
    }

    init() {
        glints = [
            // All along it, but for its ends
            Glint(middle: 0, reach: 0.5, opacity: 0.30),
            Glint(middle: -0.275, reach: 0.17, opacity: 0.55, wanders: [Swing(reach: 0.05, period: 4.3)]),
            Glint(middle: 0.01, reach: 0.11, opacity: 0.42, wanders: [
                Swing(reach: 0.08, period: 6.1, phase: 2), Swing(reach: 0.025, period: 2.3),
            ]),
            Glint(middle: 0.25, reach: 0.15, opacity: 0.50, wanders: [Swing(reach: 0.06, period: 5.2, phase: 4)]),
        ].map { (CAGradientLayer(), $0) }
        line.fillColor = nil
        line.strokeColor = CGColor(gray: 0, alpha: 1)
        line.lineJoin = .round
        layer.mask = line
        for (shown, glint) in glints {
            shown.startPoint = CGPoint(x: 0, y: 0.5)
            shown.endPoint = CGPoint(x: 1, y: 0.5)
            shown.locations = [0, 0.3, 0.5, 0.7, 1]
            shown.opacity = glint.opacity
            layer.addSublayer(shown)
        }
    }

    /// Lays it out for a ball of `size`, half its width in points, and has it wander
    /// in step with water that started at `beginning`. Nil if that holds still.
    func layOut(for size: Double, beginning: CFTimeInterval?) {
        line.lineWidth = 0.017 * size
        for (shown, glint) in glints {
            // Far enough up and down for the line wherever it turns to
            shown.frame = CGRect(
                x: (glint.middle - glint.reach) * size, y: -0.6 * size,
                width: 2 * glint.reach * size, height: 1.2 * size
            )
            shown.removeAllAnimations()
            if let beginning {
                shown.swing(glint.wanders, "position.x", scale: size, beginning: beginning)
            }
        }
    }

    /// Gives it the color of the sky's `light`, in so many seconds.
    func shine(in light: VesselLight, over duration: TimeInterval) {
        let color = light.dropColor(by: 0)
        let colors = [0, 0.5, 1, 0.5, 0].compactMap { color.copy(alpha: $0) }
        for (shown, _) in glints {
            if duration > 0 {
                let change = CABasicAnimation(keyPath: "colors")
                change.fromValue = shown.colors
                change.duration = duration
                shown.add(change, forKey: "light")
            }
            shown.colors = colors
        }
    }

    /// Has it come once the ball is in the water, from `landing` on: there's nothing
    /// for that to climb up until then.
    func come(after landing: CFTimeInterval) {
        let coming = CABasicAnimation(keyPath: "opacity")
        coming.fromValue = 0
        coming.duration = 0.7
        coming.beginTime = landing + 0.1
        coming.fillMode = .backwards
        layer.add(coming, forKey: "coming")
    }
}
