//
//  AloftGust.swift
//  touchtime
//
//  A gust that drives the clouds apart. It comes down where a finger does, and they break
//  into pieces that fly away from there. A while later those drift back, until they're as if
//  nothing had been. See AloftGust.metal for what that does to them.
//

import CoreGraphics
import Foundation
import simd

nonisolated struct AloftGust {
    /// Where it came down, as far as the lens has come over the clouds since it set out, in
    /// kilometers: to the right, and away.
    let place: SIMD2<Double>
    /// How far to the side it gets, in kilometers.
    let reach: Double
    /// Which pieces they break into.
    let luck: Float
    /// How long ago that was, in seconds.
    var age = 0.0

    /// How many there can be at once.
    static let most = 12

    /// One that comes down at a point of the screen, as that's seen at that moment. Nil if it's
    /// the sky that's there.
    init?(at point: CGPoint, on pane: AloftPane, from moment: AloftMoment) {
        let side = (2 * point.x / pane.size.width - 1) * Double(pane.reach.x)
        let up = (1 - 2 * point.y / pane.size.height) * Double(pane.reach.y)
        let way = simd_normalize(SIMD3(side, up, 1))
        // That way until it's down at their tops, on a round earth: Aloft.h has the same
        let over = Double(moment.height) - 0.42, part = way.y * way.y - 4 * over / 12742
        guard over > 0, way.y < 0, part > 0 else { return nil }
        let away = 2 * over / (part.squareRoot() - way.y)
        // Right under the horizon they're lost in the haze. A finger there is meant for those in front of it
        guard away < 200 else { return nil }
        let far = min(away, 100)
        place = moment.way + far * SIMD2(way.x, way.z)
        // Far off it gets further, or there'd be nothing to see of it
        reach = 4.5 * pow(far / 10, 0.7)
        luck = .random(in: 0..<4096).rounded(.down)
    }

    // MARK: What comes of it

    /// How long it takes to open them, how long it lasts, and how long they take to come back.
    private static let opens = 0.24, lasts = 1.2, closes = 8.0

    /// Whether they're still on their way out.
    var isQuick: Bool { age < 1.2 }
    /// Whether they're all back.
    var isOver: Bool { age >= Self.lasts + Self.closes }

    /// What it's like after so long: how far it has got, how much of that is cleared, how high the
    /// pieces are thrown, and how torn they are.
    private static func state(after age: Double, reach: Double) -> SIMD4<Double> {
        func come(in time: Double) -> Double { 1 - exp(-age / time) }
        // Slowly at first, and slowly at last, when they grow together again
        func back(from start: Double) -> Double { simd_smoothstep(start, lasts + closes, age) }
        // They fly out all at once, and go on a little, slower and slower
        let cleared = 0.17 * come(in: 0.05) * (1 + 0.15 * come(in: 1.5)) * pow(1 - back(from: lasts), 2)
        return SIMD4(
            max(reach * come(in: opens), 0.02), max(cleared, 0.00001),
            0.15 * come(in: 0.08) * exp(-age / 0.6), come(in: 0.10) * (1 - back(from: 0.7 * lasts))
        )
    }

    /// What the GPU is told of it. Aloft.h has its twin.
    struct Shown {
        var place: SIMD4<Float>
        var reach: SIMD4<Float>
        var force: SIMD4<Float>

        /// What the picture of what they do has to show, as Aloft.h has it: how far to the side, up to `most`
        /// of how far away that is, and how far away.
        static func sight(of gusts: [Shown], from lens: SIMD3<Float>, to most: Float) -> SIMD4<Float> {
            guard !gusts.isEmpty else { return .zero }
            var (left, right, near, far) = (most, -most, Float(140), Float(2.5))
            for gust in gusts {
                // The pieces get a little further than the gust itself, and all of it gets further away than
                // to the side: AloftGust.metal has the same
                let wide = 1.25 / gust.reach.x.squareRoot(), long = 1.3 * wide
                let side = gust.place.x - lens.x, away = gust.place.y - lens.z
                let from = max(away - long, 2.5), to = max(away + long, from)
                (near, far) = (min(near, from), max(far, to))
                left = min(left, (side - wide) / (side < wide ? from : to))
                right = max(right, (side + wide) / (side > -wide ? from : to))
            }
            (left, right) = (max(left, -most), min(right, most))
            return SIMD4(left, max(right - left, 0.01), log2(near), max(log2(far / near), 0.01))
        }
    }

    /// The same as it's seen at that moment, and as it was in the picture before, at the age of `last`.
    func shown(at moment: AloftMoment, last: Double) -> Shown {
        let off = place - moment.way, now = Self.state(after: age, reach: reach), before = Self.state(after: last, reach: reach)
        return Shown(
            place: SIMD4(moment.lens.x + Float(off.x), moment.lens.z + Float(off.y), Float(0.25 * reach), luck),
            reach: SIMD4<Float>(SIMD4(1 / (now.x * now.x), now.y, 1 / (before.x * before.x), before.y)),
            force: SIMD4<Float>(SIMD4(now.z, now.w, before.z, before.w))
        )
    }
}
