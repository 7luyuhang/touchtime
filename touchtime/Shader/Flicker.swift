//
//  Flicker.swift
//  touchtime
//
//  How the candle burns in the lantern on the water of WaterSurface.swift.
//

import SwiftUI

/// The flicker of a flame. It starts over after a while, and is different all
/// through that.
nonisolated enum Flicker {
    private static let round: TimeInterval = 17
    private static let steps = 408

    /// How bright the flame is `time` seconds in, from about 0.7 to 1.
    static func brightness(at time: TimeInterval) -> Double {
        let turn = 2 * .pi * time / round
        // Now and then it leans in a draft, and trembles the more for it
        let draft = max(sin(2 * turn + 0.6) + 0.6 * sin(5 * turn + 2), 0) / 1.6
        let trembling = 0.5 * sin(31 * turn) + 0.3 * sin(53 * turn + 1) + 0.2 * sin(83 * turn + 2.2)
        return 0.92 + 0.03 * sin(7 * turn) - 0.07 * draft + (0.02 + 0.06 * draft) * trembling
    }

    /// Has the opacity of a layer go by that, for good, in step with water that
    /// started at `beginning`.
    static func animation(beginning: CFTimeInterval) -> CAAnimation {
        let flickering = CAKeyframeAnimation(keyPath: "opacity")
        flickering.values = (0...steps).map { brightness(at: round * Double($0) / Double(steps)) }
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
