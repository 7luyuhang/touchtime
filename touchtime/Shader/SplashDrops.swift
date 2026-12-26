//
//  SplashDrops.swift
//  touchtime
//
//  The drops that something throws up all around it as it falls into the water
//  of WaterSurface.swift, and that fall back into that. Core Animation has them
//  fly.
//

import UIKit

/// The drops of one splash.
struct SplashDrops {
    /// Those on the far side of what falls in, and those on its near side.
    private let behind = CALayer()
    private let before = CALayer()

    private static let count = 30.0
    /// How far around the middle of it they start, and how far below that the
    /// middle of them is, in half widths of it, as all that follows.
    private static let reach = 0.80
    private static let middle = 0.06
    /// How high they go, and how large they are.
    private static let rises = 0.15...1.05
    private static let widths = 0.026...0.062
    /// How fast they're pulled back down, a second squared.
    private static let gravity = 19.0

    /// Has drops of `color` go up around what `layer` shows, half as wide as
    /// `size`, as that's at `place` of the layer it's in by `time`, and comes down
    /// with `force` there.
    init(
        around layer: CALayer, at place: CGPoint, size: Double, force: Double, color: CGColor, time: CFTimeInterval
    ) {
        layer.superlayer?.insertSublayer(behind, below: layer)
        layer.superlayer?.insertSublayer(before, above: layer)
        for side in [behind, before] { side.position = place }

        CATransaction.begin()
        CATransaction.setCompletionBlock(remove)
        for _ in 0..<Int((Self.count * min(force, 1)).rounded()) {
            let angle = Double.random(in: 0...(2 * .pi))
            // The water around it, as flat as it's seen
            let out = SIMD2(cos(angle), 0.42 * sin(angle))
            let start = size * (SIMD2(0, Self.middle) + Self.reach * out)
            // Few of them go high, and those not far
            let share = pow(Double.random(in: 0...1), 1.8)
            let rise = force * size * (Self.rises.lowerBound + (Self.rises.upperBound - Self.rises.lowerBound) * share)
            let way = force * size * .random(in: 0.25...0.75) * (1.15 - 0.6 * share) * out
            let gravity = Self.gravity * size
            let speed = (2 * gravity * rise).squareRoot()
            let flight = 2 * speed / gravity

            let drop = CALayer()
            let width = size * .random(in: Self.widths) * (1.25 - 0.6 * share)
            drop.bounds.size = CGSize(width: width, height: width)
            drop.cornerRadius = width / 2
            drop.backgroundColor = color
            drop.opacity = 0
            (sin(angle) < 0 ? behind : before).addSublayer(drop)

            let flying = CAKeyframeAnimation(keyPath: "position")
            flying.values = (0...14).map { step in
                let share = Double(step) / 14, since = flight * share
                let at = start + share * way
                return CGPoint(x: at.x, y: at.y - speed * since + gravity * since * since / 2)
            }
            let showing = CAKeyframeAnimation(keyPath: "opacity")
            showing.values = [0, 1, 0.85, 0]
            showing.keyTimes = [0, 0.06, 0.8, 1]
            let moving = CAAnimationGroup()
            moving.animations = [flying, showing]
            moving.duration = flight
            // It goes on throwing them up as it sinks in
            moving.beginTime = time + .random(in: -0.03...0.04)
            drop.add(moving, forKey: "splash")
        }
        CATransaction.commit()
    }

    func remove() {
        CATransaction.begin()
        // Or all that's in the layer they're in would fade from how it was with them
        CATransaction.setDisableActions(true)
        behind.removeFromSuperlayer()
        before.removeFromSuperlayer()
        CATransaction.commit()
    }
}
