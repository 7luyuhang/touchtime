//
//  PaperBoatPictures.swift
//  touchtime
//
//  What the paper boat on the water of WaterSurface.swift looks like. It was
//  rendered from a model of a boat folded from a sheet of white paper, at one
//  heading after another. The files have no color in them: they hold how much
//  of the light of the sky and of the sun each spot of the boat gives back,
//  so that it can be shown in the light of any time of day.
//

import Accelerate
import ImageIO
import SwiftUI

/// The light that falls on the boat, in linear color.
nonisolated struct PaperBoatLight: Equatable, Sendable {
    /// What comes from high up in the sky, from low over the horizon, and from
    /// the sun, or the moon.
    let zenith: SIMD3<Float>
    let horizon: SIMD3<Float>
    let sun: SIMD3<Float>

    /// The light under a sky of the color `zenith` at its top and `horizon` at
    /// its bottom, and as bright as `starlight` on top of that.
    init(zenith: Color, horizon: Color, starlight: Double) {
        /// The light of a sky that color, or a paler one: white paper is to
        /// look white in it.
        func light(_ color: Color, colorfulness: Float) -> SIMD3<Float> {
            let resolved = color.resolve(in: EnvironmentValues())
            let color = SIMD3(resolved.linearRed, resolved.linearGreen, resolved.linearBlue)
            let gray = (SIMD3(0.21, 0.72, 0.07) * color).sum()
            return gray + colorfulness * (color - gray)
        }
        let moonlight = Float(starlight) * SIMD3<Float>(0.62, 0.74, 1.0)
        self.zenith = light(zenith, colorfulness: 0.7) + 0.9 * moonlight
        self.horizon = light(horizon, colorfulness: 0.85) + 0.9 * moonlight
        // It goes with the sky's colors, only warmer and much brighter
        sun = 3.7 * light(horizon, colorfulness: 0.6) * SIMD3(1.12, 1.0, 0.82) + 3.2 * moonlight
    }
}

/// The boat in some light, at each of its headings.
nonisolated struct PaperBoatPictures: @unchecked Sendable {
    /// The boat as it's seen from over the water.
    let above: [CGImage]
    /// The boat as the water sees it from below, half as large.
    let below: [CGImage]

    /// How many headings there are: from nearly side on, every three quarters
    /// of a degree, to the left tip a third of a right angle nearer.
    static let headingCount = 37
    /// What a picture takes up around the middle of the boat on the water, in
    /// half lengths of the boat.
    static let bounds = CGRect(x: -1.05, y: -0.74, width: 2.1, height: 1)

    /// The pictures in `light`, those from over the water `width` pixels wide.
    /// Nil if they can't be made, as when that's next to nothing.
    static func make(in light: PaperBoatLight, width: Int) -> PaperBoatPictures? {
        // What white paper makes of each light in red, green and blue, as a
        // share of the most there can be of them together
        let lights = [light.zenith, light.horizon, light.sun].map { SIMD3(1.03, 1.02, 0.994) * $0 }
        let most = max(lights.reduce(.zero, +).max(), 1e-4)
        let shares = lights.flatMap { [$0.x / most, $0.y / most, $0.z / most] }
        // And what any share of that looks like. The brightest is held short
        // of white, rather than cut off there
        let looks = (0..<4096).map { step in
            let light = most * Float(step) / 4095
            let seen = light / (1 + 0.18 * light * light)
            return UInt8((255 * powf(min(seen, 1), 1 / 2.2)).rounded())
        }
        func pictures(from name: String, width: Int) -> [CGImage]? {
            guard let sheet = Sheet(named: name) else { return nil }
            let pictures = (0..<headingCount).compactMap {
                sheet.picture(at: $0, width: width, shares: shares, looks: looks)
            }
            return pictures.count == headingCount ? pictures : nil
        }
        guard let above = pictures(from: "PaperBoatAbove", width: width),
              let below = pictures(from: "PaperBoatBelow", width: width / 2) else { return nil }
        return PaperBoatPictures(above: above, below: below)
    }
}

/// A file with a row for each heading. In it are four pictures in gray, side
/// by side: what the boat gives back of the light from high up, of that from
/// low over the horizon and of the sun's, and what the boat covers.
nonisolated private struct Sheet {
    private let pixels: vImage.PixelBuffer<vImage.Planar8>

    /// What's stored, in linear light.
    private static let linear = (0..<256).map { powf(Float($0) / 255, 2.2) }

    init?(named name: String) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              var format = vImage_CGImageFormat(
                bitsPerComponent: 8, bitsPerPixel: 8,
                colorSpace: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue)
              ),
              let pixels = try? vImage.PixelBuffer<vImage.Planar8>(cgImage: image, cgImageFormat: &format)
        else { return nil }
        self.pixels = pixels
    }

    /// The boat at the heading `index`. `shares` is what there is of each
    /// light in each color, and `looks` what that looks like.
    func picture(at index: Int, width: Int, shares: [Float], looks: [UInt8]) -> CGImage? {
        let bounds = PaperBoatPictures.bounds
        let height = Int((CGFloat(width) * bounds.height / bounds.width).rounded())
        guard width > 0, height > 0 else { return nil }
        let size = vImage.Size(width: width, height: height)
        let stored = CGSize(width: pixels.width / 4, height: pixels.height / PaperBoatPictures.headingCount)
        let planes = (0..<4).map { plane in
            let scaled = vImage.PixelBuffer<vImage.Planar8>(size: size)
            pixels.withUnsafeRegionOfInterest(CGRect(
                origin: CGPoint(x: CGFloat(plane) * stored.width, y: CGFloat(index) * stored.height),
                size: stored
            )) {
                $0.scale(destination: scaled)
            }
            return scaled
        }

        let lights = vImage.PixelBuffer<vImage.PlanarFx3>(size: size)
        lights.withUnsafePixelBuffers { lights in
            for (plane, light) in zip(planes, lights) {
                plane.applyLookup(Self.linear, destination: light)
            }
        }
        let sums = vImage.PixelBuffer<vImage.PlanarFx3>(size: size)
        lights.multiply(by: shares, preBias: [0, 0, 0], postBias: [0, 0, 0], destination: sums)
        let colors = sums.withUnsafePixelBuffers { sums in
            sums.map { sum in
                let color = vImage.PixelBuffer<vImage.Planar8>(size: size)
                sum.applyLookup(looks, destination: color)
                return color
            }
        }

        let picture = vImage.PixelBuffer<vImage.Interleaved8x4>(size: size)
        picture.interleave(planarSourceBuffers: colors + [planes[3]])
        picture.premultiply(channelOrdering: .RGBA)
        return vImage_CGImageFormat(
            bitsPerComponent: 8, bitsPerPixel: 32,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        ).flatMap { picture.makeCGImage(cgImageFormat: $0) }
    }
}
