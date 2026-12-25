//
//  RainOverWater.swift
//  touchtime
//
//  The rain that falls onto the water of WaterSurface.swift, out of the sky
//  over it. Core Animation keeps it falling, so the app does no work per frame
//  for it.
//

import SwiftUI

/// Shows rain falling onto the water, whose horizon is the view's top edge, out
/// of the sky over that, as high as the water reaches down. It comes on with a
/// few drops, and lets up with a few, but is already falling where it's there
/// from the start.
struct RainOverWaterView: UIViewRepresentable {
    /// How hard it rains, in [0, 1]. At 0 it doesn't.
    let intensity: Double
    /// The size of the part of the water on the screen, in the middle under
    /// the horizon.
    let pane: CGSize
    /// The color of the sky at the horizon, whose light the drops catch.
    let horizon: Color.Resolved
    let displayScale: CGFloat

    func makeUIView(context: Context) -> RainView {
        RainView(rain: self)
    }

    func updateUIView(_ view: RainView, context: Context) {
        view.rain = self
    }

    final class RainView: UIView {
        var rain: RainOverWaterView {
            didSet { change(from: oldValue) }
        }

        /// The middle of the horizon.
        private let horizon = CALayer()
        /// What emits the rain that's falling, the furthest of it first.
        private var emitters: [CAEmitterLayer] = []

        /// Seconds in which it comes on, and in which it lets up. The last
        /// drops are still in the air by then.
        private static let onset: TimeInterval = 2
        private static let letup: TimeInterval = 1

        init(rain: RainOverWaterView) {
            self.rain = rain
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            layer.addSublayer(horizon)
            change(from: nil)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            withoutActions { horizon.position.x = bounds.midX }
        }

        private func change(from old: RainOverWaterView?) {
            withoutActions {
                if old?.pane != rain.pane {
                    // All over the new one at once: the screen is turning
                    emitters.forEach { $0.removeFromSuperlayer() }
                    emitters = []
                    start()
                } else if old?.intensity != rain.intensity {
                    stop()
                    start(gently: true)
                } else if old?.horizon != rain.horizon {
                    // It's only the drops still to come that take it on
                    emitters.forEach { $0.setValue(rain.light, forKeyPath: "emitterCells.drop.color") }
                }
            }
        }

        private func withoutActions(_ changes: () -> Void) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            changes()
            CATransaction.commit()
        }

        private func start(gently: Bool = false) {
            guard rain.intensity > 0, rain.pane.width > 0, rain.pane.height > 0 else { return }
            emitters = RainDepth.all.map { $0.emitter(for: rain) }
            for emitter in emitters {
                if gently {
                    // Or it would be as if it had been falling all along
                    emitter.beginTime = CACurrentMediaTime()
                    let onset = CABasicAnimation(keyPath: "birthRate")
                    onset.fromValue = 0
                    onset.toValue = 1
                    onset.duration = Self.onset
                    emitter.add(onset, forKey: "birthRate")
                }
                horizon.addSublayer(emitter)
            }
        }

        private func stop() {
            let last = emitters
            emitters = []
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                last.forEach { $0.removeFromSuperlayer() }
            }
            for emitter in last {
                emitter.birthRate = 0
                // It goes on until the last of the rings is gone
                let letup = CAKeyframeAnimation(keyPath: "birthRate")
                letup.duration = Self.letup + 2
                letup.values = [1, 0, 0]
                letup.keyTimes = [0, NSNumber(value: Self.letup / letup.duration), 1]
                emitter.add(letup, forKey: "birthRate")
            }
            CATransaction.commit()
        }
    }

    /// The color of the drops: they gather the light from all around, so they
    /// stand out from any part of the sky.
    fileprivate var light: CGColor {
        func lit(_ value: Float) -> CGFloat { CGFloat(min(0.38 + 1.25 * value, 1)) }
        return CGColor(srgbRed: lit(horizon.red), green: lit(horizon.green), blue: lit(horizon.blue), alpha: 0.8)
    }
}

/// The drops that land about as far out on the water as each other, and so look
/// alike: the nearer, the larger and the faster.
private struct RainDepth {
    /// How far below the horizon they land, at the least and at the most, as a
    /// share of the way down to the pane's bottom edge.
    let far: Double
    let near: Double

    /// From just under the horizon to below the pane, where those that fall
    /// close to the eye land.
    static let all: [RainDepth] = {
        let edges = [0.02, 0.05, 0.1, 0.18, 0.3, 0.48, 0.74, 1.08, 1.8]
        return zip(edges, edges.dropFirst()).map { RainDepth(far: $0, near: $1) }
    }()

    /// How many of all drops these are, in [0, 1]. The further out the more,
    /// if not by as much as there's more water there: most of the furthest
    /// would be too small to see.
    private var share: Double {
        func beyond(_ edge: Double) -> Double { pow(edge, -0.35) }
        return (beyond(far) - beyond(near)) / (beyond(Self.all.first!.far) - beyond(Self.all.last!.near))
    }

    /// What emits these drops in `rain`, to go in the middle of the horizon.
    /// Each depth has one of its own: of several kinds of drops in one that set
    /// something off as they land, only the first would keep its picture.
    func emitter(for rain: RainOverWaterView) -> CAEmitterLayer {
        let height = Double(rain.pane.height)
        // From the top of the sky to the water
        let way = height * (1 + (far + near) / 2)
        let nearness = (far * near).squareRoot()
        // By rights the furthest would be slower still, but that looks like snow
        let speed = height * 4.3 * pow(nearness, 0.4) * (0.7 + 0.3 * rain.intensity)
        let time = way / speed
        // To the right, where the wind takes the waves and the clouds
        let slant = (1.5 + 3 * rain.intensity) * .pi / 180

        let drop = CAEmitterCell()
        drop.name = "drop"
        drop.birthRate = Float(share * 400 * pow(rain.intensity, 1.7) * Double(rain.pane.width) / 466)
        // A frame longer than it takes: that's the one that sets off what it
        // leaves on the water
        drop.lifetime = Float(time + 1.0 / 60)
        drop.velocity = speed / cos(slant)
        // What it takes to spread them over their part of the water
        drop.velocityRange = height * (near - far) / time
        // Counted from straight up, to the right
        drop.emissionLongitude = .pi - slant
        drop.color = rain.light
        drop.alphaRange = 0.4
        drop.scaleRange = 0.3
        drop.contentsScale = rain.displayScale
        drop.contents = RainPicture.streak(
            // As far as it falls while the eye takes it in
            length: speed / 33 * (0.6 + 0.4 * rain.intensity),
            width: 0.5 + 0.9 * nearness,
            slant: slant,
            strength: 0.55 - 0.25 * min(nearness, 1),
            scale: rain.displayScale
        )
        if far < 1 {
            drop.emitterCells = landing(after: time, below: height * nearness, in: rain)
        }

        let emitter = CAEmitterLayer()
        emitter.emitterShape = .line
        // They come in from the left on their way down
        let drift = 2 * height * tan(slant)
        emitter.emitterPosition = CGPoint(x: -drift / 2, y: -height)
        emitter.emitterSize = CGSize(width: Double(rain.pane.width) + drift, height: 0)
        emitter.emitterCells = [drop]
        return emitter
    }

    /// What a drop leaves on the water once it has fallen for `time`, `below`
    /// points under the horizon: a ring that spreads, and a splash.
    private func landing(after time: TimeInterval, below: Double, in rain: RainOverWaterView) -> [CAEmitterCell] {
        let ring = CAEmitterCell()
        ring.lifetime = 0.9
        ring.scale = 0.1
        ring.scaleRange = 0.1
        ring.scaleSpeed = 1
        ring.alphaSpeed = -1.1
        // In the end it's a fifth as wide on the water as the eye is above it
        ring.contents = RainPicture.ring(
            width: 0.21 * below,
            height: 0.21 * below * below / Double(WaterCamera.focal(in: rain.pane)),
            scale: rain.displayScale
        )

        let splash = CAEmitterCell()
        splash.lifetime = 0.16
        splash.scale = 0.4
        splash.scaleRange = 0.4
        splash.scaleSpeed = 4
        splash.alphaSpeed = -6
        splash.contents = RainPicture.streak(
            length: 1.5 + 0.035 * below,
            width: 0.7 + 0.7 * near,
            slant: 0,
            strength: 0.8,
            scale: rain.displayScale
        )

        for cell in [ring, splash] {
            cell.contentsScale = rain.displayScale
            // One from each drop, just as it's landed
            cell.birthRate = Float(1 / time)
        }
        return [ring, splash]
    }
}

/// What the emitters show, in white, which takes on the color they give it, and
/// in black.
private enum RainPicture {
    /// A drop blurred along its way, which leans by `slant`. Its lower end is
    /// in the middle of the picture, where the emitter has the drop.
    static func streak(length: Double, width: Double, slant: Double, strength: Double, scale: CGFloat) -> CGImage? {
        let size = CGSize(
            width: 2 * (length * sin(slant) + 2 * width),
            height: 2 * (length * cos(slant) + width)
        )
        return draw(size, scale: scale) { x, y in
            let along = -(x * sin(slant) + y * cos(slant)) / length
            let across = (x * cos(slant) - y * sin(slant)) / (width / 2)
            guard along > 0, along < 1 else { return 0 }
            return strength * min(along / 0.12, 1) * (1 - along) * exp(-across * across)
        }
    }

    /// Two waves, one in the other. Their slopes away from the eye mirror the
    /// light at the horizon, and those toward it the darker sky higher up.
    static func ring(width: Double, height: Double, scale: CGFloat) -> CGImage? {
        // Enough for both to show
        let height = max(height, 1.4)
        return draw(CGSize(width: 1.15 * width, height: 1.3 * height), scale: scale) { x, y in
            let across = x / (width / 2)
            let down = y / (height / 2)
            let distance = max((across * across + down * down).squareRoot(), 0.001)
            func slope(ofWaveAt radius: Double) -> Double {
                let off = (distance - radius) / 0.07
                return -1.65 * off * exp(-off * off / 2)
            }
            return 0.65 * (slope(ofWaveAt: 0.88) + 0.6 * slope(ofWaveAt: 0.6)) * down / distance
        }
    }

    /// A picture of `size` points, each of them as `shade` has it by where it
    /// is from the middle: from black at -1, over clear at 0, to white at 1.
    private static func draw(_ size: CGSize, scale: CGFloat, shade: (Double, Double) -> Double) -> CGImage? {
        let width = max(Int((size.width * scale).rounded(.up)), 1)
        let height = max(Int((size.height * scale).rounded(.up)), 1)
        var pixels = [UInt8](repeating: 0, count: 4 * width * height)
        for row in 0..<height {
            for column in 0..<width {
                let value = shade(
                    (Double(column) + 0.5 - Double(width) / 2) / scale,
                    (Double(row) + 0.5 - Double(height) / 2) / scale
                )
                let alpha = UInt8((255 * min(abs(value), 1)).rounded())
                let pixel = 4 * (row * width + column)
                for channel in pixel..<pixel + 3 {
                    pixels[channel] = value > 0 ? alpha : 0
                }
                pixels[pixel + 3] = alpha
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: 4 * width,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
