//
//  Flicker.swift
//  touchtime
//
//  How the candle burns in the lantern on the water of WaterSurface.swift. Its
//  flame never quite stands still, and its light comes from wherever that is.
//

import SwiftUI

/// The flame of a candle at some moment.
nonisolated struct Flame {
    /// How far it leans over: all the way to the left at -1, and to the right at 1.
    let lean: Double
    /// How far it shoots up, to as high as it gets at 1, or ducks, at -1.
    let height: Double
    /// How bright it is, from about 0.6 to 1.
    let brightness: Double

    /// The ways it goes from where it stands still, in the order they have in the
    /// file of where its light goes with it.
    enum Way: Int, CaseIterable {
        case left, right, up, down
    }

    /// How far it has gone that way, from 0 to 1.
    func share(of way: Way) -> Double {
        switch way {
        case .left: max(-lean, 0)
        case .right: max(lean, 0)
        case .up: max(height, 0)
        case .down: max(-height, 0)
        }
    }
}

/// The flicker of a flame. It starts over after a while, and is different all
/// through that.
nonisolated enum Flicker {
    private static let round: TimeInterval = 30
    private static let steps = 900
    /// The breaths of air that get to it in that time: when, and how strong they
    /// are, from the left, or below 0 from the right.
    private static let breaths: [(start: TimeInterval, force: Double)] = [
        (0.7, 0.45), (2.3, -0.7), (3.0, -0.3), (5.6, 0.9), (6.4, 0.4), (8.9, -0.35),
        (10.2, 0.6), (12.9, -1), (13.5, 0.35), (16.1, 0.3), (17.0, -0.55), (19.6, 0.8),
        (20.2, 0.45), (22.8, -0.4), (24.1, 0.5), (26.5, -0.85), (27.3, 0.3),
    ]

    /// How it burns `time` seconds in.
    static func flame(at time: TimeInterval) -> Flame {
        /// What goes back and forth as often in a round as each of `counts`, from -1
        /// to 1 if they're all at their end.
        func sway(_ counts: Double...) -> Double {
            counts.reduce(0) { $0 + sin(2 * .pi * $1 * time / round + $1 * $1) } / Double(counts.count)
        }
        // By itself it only wanders a little
        var lean = 0.8 * sway(5, 8, 13, 29) + 0.15 * sway(61, 74, 89)
        var height = 0.9 * sway(7, 11, 18, 37) + 0.2 * sway(53, 67, 83)
        var trembling = 0.35
        for breath in breaths {
            // It's blown over and ducks, and swings back and up past where it was, less
            // and less far, until it has calmed down
            let since = (time - breath.start).truncatingRemainder(dividingBy: round)
            let after = since < 0 ? since + round : since
            let left = breath.force * exp(-after / 0.5)
            lean += 1.5 * left * sin(2 * .pi * after / 0.95)
            height -= 1.4 * abs(left) * sin(2 * .pi * after / 1.15)
            trembling += abs(left)
        }
        lean = tanh(lean)
        height = tanh(height)
        // The taller it is, the brighter
        let glow = 0.895 + 0.19 * height - 0.1 * lean * lean + 0.12 * trembling * sway(157, 211, 263)
        return Flame(lean: lean, height: height, brightness: min(glow, 1))
    }

    /// It at even times all through a round.
    private static let flames = (0...steps).map { flame(at: round * Double($0) / Double(steps)) }

    /// Has `keyPath` of a layer go by what it is with each flame, for good, in step
    /// with water that started at `beginning`.
    static func animation(of keyPath: String, beginning: CFTimeInterval, by value: (Flame) -> Double) -> CAAnimation {
        let flickering = CAKeyframeAnimation(keyPath: keyPath)
        flickering.values = flames.map(value)
        flickering.duration = round
        flickering.repeatCount = .infinity
        flickering.beginTime = beginning
        // Or it would be gone once the app had left the foreground
        flickering.isRemovedOnCompletion = false
        // As often as the water is drawn
        flickering.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
        return flickering
    }

    /// The glow in the air around a flame, or a bulb: warm light that's gone at the
    /// edge.
    static let halo: CGImage? = {
        let side = 256
        let stops = (0...12).map { CGFloat($0) / 12 }
        let colors = stops.map { CGColor(srgbRed: 1, green: 0.66, blue: 0.32, alpha: pow(1 - $0, 2.4)) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops),
              let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let middle = CGPoint(x: side / 2, y: side / 2)
        context.drawRadialGradient(
            gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: middle.x, options: []
        )
        return context.makeImage()
    }()
}
