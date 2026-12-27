//
//  VesselPictures.swift
//  touchtime
//
//  What floats on the water of WaterSurface.swift, as it looks in the light of
//  any time of day. It was rendered from models, of a boat folded from a sheet
//  of white paper, of a paper lantern, of a rubber duck and of a beach ball, at
//  one heading after another. The files have none of the sky's colors in them:
//  they hold how much of the light of the sky, of the sun and of its own lamp each
//  spot gives back.
//

import Accelerate
import ImageIO
import SwiftUI

/// The light that falls on what floats, in linear color.
nonisolated struct VesselLight: Equatable, Sendable {
    /// The colors of the sky at its top and at its bottom, and how bright it is
    /// on top of that at night.
    private let zenith: SIMD3<Float>
    private let horizon: SIMD3<Float>
    private let starlight: Float
    /// How well a lamp shows in that: from 0 by day to 1 at night.
    let dimness: Double

    /// The light under a sky of the color `zenith` at its top and `horizon` at
    /// its bottom, and as bright as `starlight` on top of that.
    init(zenith: Color, horizon: Color, starlight: Double, dimness: Double) {
        func linear(_ color: Color) -> SIMD3<Float> {
            let resolved = color.resolve(in: EnvironmentValues())
            return SIMD3(resolved.linearRed, resolved.linearGreen, resolved.linearBlue)
        }
        self.zenith = linear(zenith)
        self.horizon = linear(horizon)
        self.starlight = Float(starlight)
        self.dimness = dimness
    }

    /// What comes from high up in the sky, from low over the horizon, and from
    /// the sun, or the moon, with that much of the sky's colors left in it.
    func lights(colorfulness: Float = 1) -> [SIMD3<Float>] {
        /// The light of a sky that color, or a paler one: white paper is to
        /// look white in it.
        func light(_ color: SIMD3<Float>, _ share: Float) -> SIMD3<Float> {
            let gray = (SIMD3(0.21, 0.72, 0.07) * color).sum()
            return gray + colorfulness * share * (color - gray)
        }
        let moonlight = starlight * SIMD3<Float>(0.62, 0.74, 1.0)
        return [
            light(zenith, 0.7) + 0.9 * moonlight,
            light(horizon, 0.85) + 0.9 * moonlight,
            // It goes with the sky's colors, only warmer and much brighter
            3.7 * light(horizon, 0.6) * SIMD3(1.12, 1.0, 0.82) + 3.2 * moonlight,
        ]
    }

    /// What drops of water look like in it, and in that much of the light of a
    /// lamp right next to them: no darker than what that shines through.
    func dropColor(by lamplight: Double) -> CGColor {
        let lights = lights()
        let light = 0.35 * lights[0] + 0.5 * lights[1] + 0.3 * lights[2]
            + 1.1 * Float(lamplight) * SIMD3(1, 0.62, 0.3)
        return CGColor(
            srgbRed: CGFloat(Self.shown(light.x)), green: CGFloat(Self.shown(light.y)), blue: CGFloat(Self.shown(light.z)),
            alpha: 0.8
        )
    }

    /// What some light looks like. The brightest is held short of white, rather
    /// than cut off there.
    static func shown(_ light: Float) -> Float {
        powf(min(light / (1 + 0.18 * light * light), 1), 1 / 2.2)
    }
}

/// How something looks at one of its headings.
nonisolated struct VesselPicture {
    let plain: CGImage
    /// The same with its lamp on, if it has one. Where that's off by day, it
    /// looks no different.
    let lit: CGImage?
    /// What's laid over that for the light of its candle to come from where its
    /// flame is all the way over, for each of `Flame.Way`. Small, as it's soft, and
    /// none if it has no candle or is seen from below.
    var shifts: [CGImage] = []
}

/// Something that floats in some light, at each of its headings.
nonisolated struct VesselPictures: @unchecked Sendable {
    /// It as it's seen from over the water.
    let above: [VesselPicture]
    /// It as the water sees it from below, half as large, and how bright it is
    /// in those, next to how bright it is.
    let below: [VesselPicture]
    let exposureBelow: Double
    /// Where level water hides it in those from above, if they show what's under
    /// that as well: the lower edge of what's over it, from the left to the
    /// right, in half widths of it, at headings evenly from the first to the last.
    let waterlines: [[CGPoint]]
    /// The light it's in, and how much there is of its lamp's in the air.
    let light: VesselLight
    let haze: Double

    /// The pictures of `vessel` in `light`, those from over the water `width`
    /// pixels wide, but no wider than in the files. Nil if they can't be made, as
    /// when that's next to nothing.
    static func make(of vessel: Vessel, in light: VesselLight, width: Int) -> VesselPictures? {
        // The water mirrors only some of a night light, which keeps its color in
        // pictures that aren't as bright
        let isGlowing = vessel.lamp.map { !$0.isCandle && $0.strength(in: light.dimness) > 0 } ?? false
        let exposureBelow = isGlowing ? 0.5 : 1

        func pictures(
            from name: String, count: Int, in bounds: CGRect, width: Int, exposure: Double = 1
        ) -> [VesselPicture]? {
            guard width > 0, let sheets = VesselSheets(
                of: vessel, named: name, count: count, in: light, exposure: Float(exposure)
            ) else { return nil }
            let width = min(width, sheets.width)
            let height = Int((CGFloat(width) * bounds.height / bounds.width).rounded())
            guard height > 0 else { return nil }
            let size = vImage.Size(width: width, height: height)
            let pictures = (0..<count).compactMap { sheets.picture(at: $0, size: size) }
            return pictures.count == count ? pictures : nil
        }
        guard let above = pictures(
                  from: vessel.aboveName, count: vessel.headingCount, in: vessel.aboveBounds, width: width
              ),
              let below = pictures(
                  from: vessel.belowName, count: vessel.belowCount ?? vessel.headingCount,
                  in: vessel.belowBounds, width: width / 2, exposure: exposureBelow
              ),
              let waterlines = vessel.waterlineName.map(waterlines) ?? [] else { return nil }
        return VesselPictures(
            above: above, below: below, exposureBelow: exposureBelow, waterlines: waterlines,
            light: light, haze: vessel.lamp?.haze(in: light.dimness) ?? 0
        )
    }

    /// All that's over the water where its waterline is `line`, from `top` on, in
    /// half widths of it around its middle, or in those times `size`.
    static func dryRegion(over line: [CGPoint], from top: Double, size: Double = 1) -> CGPath {
        // Far enough to the sides for all of it
        let side = 2.0
        // Next to where it's in the water there's only what hangs over that,
        // such as a beak, and that's to be seen right down to it
        let line = line.map { CGPoint(x: $0.x, y: max($0.y, 0)) }
        let region = CGMutablePath()
        region.addLines(
            between: [CGPoint(x: -side, y: top), CGPoint(x: -side, y: 0)] + line + [
                CGPoint(x: side, y: 0), CGPoint(x: side, y: top),
            ],
            transform: CGAffineTransform(scaleX: size, y: size)
        )
        region.closeSubpath()
        return region
    }

    private static func waterlines(named name: String) -> [[CGPoint]]? {
        Bundle.main.url(forResource: name, withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([[CGPoint]].self, from: $0) }
    }
}

/// The files of something, and what there is to work out of them for the light
/// it's in. The first has four pictures for each heading, side by side: what it
/// gives back of the light from high up, of that from low over the horizon and
/// of the sun's, and what it covers. If there's a lamp in it, another has what
/// that lights up of it, and if that's a candle, one more how many times as much
/// of its light gets to each spot with its flame all the way over, each way.
nonisolated private struct VesselSheets {
    private let sheet: Sheet
    private let hasLamp: Bool
    /// Nil if there's no lamp, or it's off.
    private let glow: Sheet?
    /// Nil if that's not a candle, or it's seen from below: there's no telling in
    /// waves.
    private let flicker: Sheet?
    private let mellowing: Mellowing?
    /// What a value stored for each of the lights adds to the red, to the green
    /// and to the blue, as a share of the most there can be of them together.
    private let shares: [[[Float]]]
    /// What the square root of any share of that looks like. By the root, the
    /// dark ones are told apart as finely as the bright ones.
    private let looks: [UInt8]

    /// How bright the brightest is that's stored of a lamp's light.
    private static let brightestGlow: Float = 3

    /// The width of a picture in the files, in pixels.
    var width: Int { sheet.width }

    /// The files by that name, of it at `count` headings, in pictures `exposure`
    /// times as bright as it is.
    init?(of vessel: Vessel, named name: String, count: Int, in light: VesselLight, exposure: Float) {
        guard let sheet = Sheet(named: name, rows: count, columns: 4) else { return nil }
        self.sheet = sheet
        hasLamp = vessel.lamp != nil
        let strength = exposure * Float(vessel.lamp?.strength(in: light.dimness) ?? 0)
        var glow: Sheet?
        if strength > 0 {
            glow = Sheet(named: name + "Glow", rows: count, columns: 1)
            guard glow != nil else { return nil }
        }
        self.glow = glow
        var flicker: Sheet?
        if vessel.lamp?.isCandle == true, name == vessel.aboveName {
            flicker = Sheet(named: name + "Flicker", rows: count, columns: Flame.Way.allCases.count)
            guard flicker != nil else { return nil }
        }
        self.flicker = flicker

        // What's in gray is white paper, which has a little color after all
        let tint = sheet.isGray ? SIMD3<Float>(1.03, 1.02, 0.994) : SIMD3(repeating: 1)
        var lights = light.lights(colorfulness: vessel.colorfulness).map { exposure * vessel.gain * tint * $0 }
        if glow != nil {
            lights.append(SIMD3(repeating: Self.brightestGlow * strength))
        }
        let most = max(lights.reduce(.zero, +).max(), 1e-4)
        // One like that has it glow all over, too bright for its color
        mellowing = glow != nil && vessel.lamp?.isCandle == false
            ? Mellowing(brightest: Self.brightestGlow * strength, most: most) : nil
        shares = lights.map { light in
            (0..<3).map { channel in
                // It's stored with a gamma of 2.2
                (0..<256).map { light[channel] / most * powf(Float($0) / 255, 2.2) }
            }
        }
        looks = (0..<4096).map { step in
            let root = Float(step) / 4095
            return UInt8((255 * VesselLight.shown(most * root * root)).rounded())
        }
    }

    /// How it looks at its heading `index`.
    func picture(at index: Int, size: vImage.Size) -> VesselPicture? {
        var added = vImage.PixelBuffer<vImage.PlanarF>(size: size)
        var sums = (0..<3).map { _ in
            var sum = vImage.PixelBuffer<vImage.PlanarF>(size: size)
            vDSP.clear(&sum)
            return sum
        }
        func add(_ light: Int, from planes: [vImage.PixelBuffer<vImage.Planar8>], mellowing: Mellowing? = nil) {
            let mellowed = mellowing.map { mellowing in
                [mellowing.left, mellowing.pale].map { values in
                    let plane = vImage.PixelBuffer<vImage.PlanarF>(size: size)
                    planes[0].applyLookup(values, destination: plane)
                    return plane
                }
            }
            for channel in sums.indices {
                planes[channel % planes.count].applyLookup(shares[light][channel], destination: added)
                if let mellowed {
                    vDSP.multiply(added, mellowed[0], result: &added)
                    vDSP.add(multiplication: (mellowed[1], Mellowing.cream[channel]), added, result: &added)
                }
                vDSP.add(sums[channel], added, result: &sums[channel])
            }
        }
        let cover = sheet.picture(row: index, column: 3, size: size)[0]
        /// What has been added up so far, where that's there at all.
        func shown() -> CGImage? {
            let colors = sums.map { sum in
                vForce.sqrt(sum, result: &added)
                let color = vImage.PixelBuffer<vImage.Planar8>(size: size)
                added.applyLookup(looks, destination: color)
                return color
            }
            let picture = vImage.PixelBuffer<vImage.Interleaved8x4>(size: size)
            picture.interleave(planarSourceBuffers: colors + [cover])
            picture.premultiply(channelOrdering: .RGBA)
            return Self.image(of: picture)
        }

        for light in 0..<3 {
            add(light, from: sheet.picture(row: index, column: light, size: size))
        }
        guard let plain = shown() else { return nil }
        guard let glow else { return VesselPicture(plain: plain, lit: hasLamp ? plain : nil) }
        let unlit = flicker.map { Self.reduced(sums, to: $0.size) }
        add(3, from: glow.picture(row: index, column: 0, size: size), mellowing: mellowing)
        guard let lit = shown() else { return nil }
        guard let flicker, let unlit else { return VesselPicture(plain: plain, lit: lit) }
        let shifts = shifts(at: index, in: flicker, from: unlit, to: Self.reduced(sums, to: flicker.size))
        return shifts.count == Flame.Way.allCases.count ? VesselPicture(plain: plain, lit: lit, shifts: shifts) : nil
    }

    /// What's laid over it at its heading `index` for its flame to have gone each
    /// way, where there's as much light on it as in `unlit` without that, and in `lit`
    /// with it upright. It's the least that does, which leaves all there's to see of
    /// the paper to what it's laid over.
    private func shifts(at index: Int, in flicker: Sheet, from unlit: [[Float]], to lit: [[Float]]) -> [CGImage] {
        let size = flicker.size
        /// What that much light looks like, up to 255.
        func look(_ light: [Float]) -> [Float] {
            let roots = vImage.PixelBuffer<vImage.PlanarF>(pixelValues: vForce.sqrt(light), size: size)
            let color = vImage.PixelBuffer<vImage.Planar8>(size: size)
            roots.applyLookup(looks, destination: color)
            return vDSP.integerToFloatingPoint(color.array, floatingPointType: Float.self)
        }
        let cover = vDSP.multiply(1 / 255, vDSP.integerToFloatingPoint(
            sheet.picture(row: index, column: 3, size: size)[0].array, floatingPointType: Float.self
        ))
        let upright = lit.map(look)
        return Flame.Way.allCases.compactMap { way in
            let times = vImage.PixelBuffer<vImage.PlanarF>(size: size)
            flicker.picture(row: index, column: way.rawValue, size: size)[0].applyLookup(Self.times, destination: times)
            let changes = lit.indices.map { channel in
                let glow = vDSP.subtract(lit[channel], unlit[channel])
                let moved = look(vDSP.clip(vDSP.add(multiplication: (glow, times.array), unlit[channel]), to: 0...1))
                return vDSP.subtract(moved, upright[channel])
            }
            // Something white gets it that much brighter, and something black that much
            // darker. It takes as much as the color does that changes the most
            var share = [Float](repeating: 0, count: cover.count)
            for (change, color) in zip(changes, upright) {
                let brighter = vDSP.divide(change, vDSP.add(256, vDSP.negative(color)))
                let darker = vDSP.divide(vDSP.negative(change), vDSP.add(1, color))
                share = vDSP.maximum(share, vDSP.maximum(brighter, darker))
            }
            let colors = zip(changes, upright).map { change, color in
                vDSP.add(multiplication: (share, color), change)
            }
            let picture = vImage.PixelBuffer<vImage.Interleaved8x4>(size: size)
            picture.interleave(planarSourceBuffers: (colors + [vDSP.multiply(255, share)]).map { values in
                vImage.PixelBuffer<vImage.Planar8>(
                    pixelValues: vDSP.floatingPointToInteger(
                        vDSP.clip(vDSP.multiply(values, cover), to: 0...255),
                        integerType: UInt8.self, rounding: .towardNearestInteger
                    ),
                    size: size
                )
            })
            return Self.image(of: picture)
        }
    }

    /// How many times as much light there is for each value stored of that.
    private static let times = (0..<256).map { 3 * powf(Float($0) / 255, 2.2) }

    /// The same light on a picture of that `size`.
    private static func reduced(_ sums: [vImage.PixelBuffer<vImage.PlanarF>], to size: vImage.Size) -> [[Float]] {
        sums.map { sum in
            let reduced = vImage.PixelBuffer<vImage.PlanarF>(size: size)
            sum.scale(destination: reduced)
            // Next to an edge it can come out as less than none
            return vDSP.clip(reduced.array, to: 0...1)
        }
    }

    private static func image(of picture: vImage.PixelBuffer<vImage.Interleaved8x4>) -> CGImage? {
        vImage_CGImageFormat(
            bitsPerComponent: 8, bitsPerPixel: 32,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        ).flatMap { picture.makeCGImage(cgImageFormat: $0) }
    }
}

/// What becomes of a lamp's light where there's more of it than can be shown.
/// Held back color by color, its red would be the first to go and then its green,
/// which leaves a greenish yellow: it's held back with all of its color instead,
/// and goes from warm to cream.
nonisolated private struct Mellowing {
    static let cream: [Float] = [1, 0.62, 0.45]
    /// How much of the light is left by the value stored for its red, which
    /// there's the most of, and how much cream comes in for it.
    let left: [Float]
    let pale: [Float]

    /// The light is `brightest` where it's stored as 255, and the cream a share
    /// of `most`.
    init(brightest: Float, most: Float) {
        // From how bright on it's held back, and how much more there can be
        let knee: Float = 1.2, room: Float = 0.8
        let values = (0..<256).map { value -> (left: Float, pale: Float) in
            let red = max(brightest * powf(Float(value) / 255, 2.2), 1e-5)
            let held = red > knee ? knee + room * (1 - expf((knee - red) / room)) : red
            let share = 0.5 * min(max((red - knee) / 1.6, 0), 1)
            return ((1 - share) * held / red, share * held / most)
        }
        left = values.map(\.left)
        pale = values.map(\.pale)
    }
}

/// A file of pictures in rows and columns, in color or in gray.
nonisolated private struct Sheet {
    let isGray: Bool
    /// Holds the values as they're stored. Those in color come with a fourth
    /// channel that's left unused.
    private let context: CGContext
    private let data: UnsafeMutableRawPointer
    /// The size of each picture, in pixels.
    let width: Int
    private let height: Int
    var size: vImage.Size { vImage.Size(width: width, height: height) }

    init?(named name: String, rows: Int, columns: Int) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = image.colorSpace else { return nil }
        isGray = space.model == .monochrome
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: (isGray ? CGImageAlphaInfo.none : .noneSkipLast).rawValue
        ), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        self.context = context
        self.data = data
        width = image.width / columns
        height = image.height / rows
    }

    /// One of the pictures, scaled to `size`: its red, its green and its blue,
    /// or all there is of it in gray.
    func picture(row: Int, column: Int, size: vImage.Size) -> [vImage.PixelBuffer<vImage.Planar8>] {
        let corner = data + row * height * context.bytesPerRow + column * width * (isGray ? 1 : 4)
        if isGray {
            let scaled = vImage.PixelBuffer<vImage.Planar8>(size: size)
            vImage.PixelBuffer<vImage.Planar8>(data: corner, width: width, height: height, byteCountPerRow: context.bytesPerRow)
                .scale(destination: scaled)
            return [scaled]
        }
        let scaled = vImage.PixelBuffer<vImage.Interleaved8x4>(size: size)
        vImage.PixelBuffer<vImage.Interleaved8x4>(data: corner, width: width, height: height, byteCountPerRow: context.bytesPerRow)
            .scale(destination: scaled)
        return Array(scaled.planarBuffers().prefix(3))
    }
}
