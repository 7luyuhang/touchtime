//
//  SnowFall.swift
//  touchtime
//
//  The snow that falls out of a city's sky, over the top half of the screen:
//  around its details, and down to the water in Focus Time. On Home it falls
//  through the city's card, and on the Clock tab through the clock's face.
//  Core Animation keeps it falling, so the app does no work per frame for it.
//

import SwiftUI

extension SkyColorGradient {
    /// How hard it snows, in [0, 1]. At 0 it doesn't.
    var snowIntensity: Double {
        weatherCondition?.snowIntensity ?? 0
    }

    /// How dark it leaves the snow, in [0, 1]. That's never as dark as the sky
    /// itself: snow throws back what light there is.
    var snowShade: Double {
        0.28 * (1 - (oklabStops.last?.x ?? 1))
    }
}

/// Shows snow falling from the view's top edge, half as far down as the screen
/// is high. It's only ever a few flakes, however hard it snows, and each of
/// them is gone at a height of its own: the snow thins out toward the bottom
/// rather than ending at a line. In a frame, it falls all the way through.
struct SnowFallView: View {
    /// What it falls out of. Without snow in it, nothing does.
    let sky: SkyColorGradient
    /// Which of the flakes are shown, from the furthest at 0 to the nearest at
    /// 1. The nearer, the larger, the sharper and the faster.
    var nearness: ClosedRange<Double> = 0...1
    /// Whether it falls in a frame that cuts it off, like a card on Home or the
    /// clock's face. The flakes are smaller there and slower, and they fall
    /// out of the frame's bottom edge.
    var isInFrame = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let intensity = sky.snowIntensity

        ZStack {
            Color.clear
            if intensity > 0 && !reduceMotion {
                FallingSnow(intensity: intensity, nearness: nearness, isInFrame: isInFrame, shade: sky.snowShade)
                    // More snow or less is other flakes, which fade in as
                    // these fade out
                    .id(intensity)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 1), value: intensity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension UIView {
    /// Fades snow over half a second, or right away before it's on screen.
    ///
    /// SwiftUI's animation won't do for how dark the sky leaves the snow. It
    /// would animate whatever changes along with that, like the width a view
    /// gets as it opens, and the snow would fill in from the left meanwhile.
    func fadeSnow(to alpha: Double) {
        UIView.animate(withDuration: window == nil ? 0 : 0.5) {
            self.alpha = alpha
        }
    }
}

/// The flakes, which have been falling all along when they come on screen.
private struct FallingSnow: UIViewRepresentable {
    let intensity: Double
    let nearness: ClosedRange<Double>
    let isInFrame: Bool
    let shade: Double
    @Environment(\.isWeatherPaused) private var isPaused

    func makeUIView(context: Context) -> SnowView {
        SnowView(intensity: intensity, nearness: nearness, isInFrame: isInFrame)
    }

    func updateUIView(_ view: SnowView, context: Context) {
        view.isPaused = isPaused
        view.shade = shade
    }

    final class SnowView: UIView {
        private let intensity: Double
        private let nearness: ClosedRange<Double>
        private let isInFrame: Bool
        /// Holds the flakes, the furthest of them first, and their time.
        private let snow = CALayer()

        /// How large the flakes are, and how fast they fall, next to those over
        /// the screen.
        private var scale: Double { isInFrame ? 0.55 : 1 }

        /// How dark the sky leaves them, in [0, 1].
        var shade = 0.0 {
            didSet { updateAlpha() }
        }

        /// What they fall over.
        private var pane = CGSize.zero {
            didSet {
                guard pane != oldValue else { return }
                if oldValue == .zero {
                    fall()
                } else {
                    fallAnew()
                }
            }
        }

        /// Waits for the pane to hold still, once it changes.
        private var settling: Task<Void, Never>? {
            didSet { updateAlpha() }
        }

        /// Whether they hold still where they are.
        var isPaused = false {
            didSet {
                guard isPaused != oldValue else { return }
                let now = CACurrentMediaTime()
                if isPaused {
                    snow.timeOffset = snow.convertTime(now, from: nil)
                    snow.speed = 0
                } else {
                    let held = snow.timeOffset
                    snow.speed = 1
                    snow.timeOffset = 0
                    snow.beginTime = 0
                    snow.beginTime = snow.convertTime(now, from: nil) - held
                }
            }
        }

        init(intensity: Double, nearness: ClosedRange<Double>, isInFrame: Bool) {
            self.intensity = intensity
            self.nearness = nearness
            self.isInFrame = isInFrame
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            // They hardly ever overlap, so each can be that much fainter by
            // itself
            layer.allowsGroupOpacity = false
            layer.addSublayer(snow)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let window, bounds.width > 0 else { return }
            // Over the screen, by the window's height and not the view's, which
            // changes all the while a sheet is dragged
            pane = isInFrame ? bounds.size : CGSize(width: bounds.width, height: window.bounds.height / 2)
        }

        /// Has them start over once the pane holds still. It can change for many
        /// frames on end, and other flakes in each of them would flicker, so
        /// there are none until then.
        private func fallAnew() {
            settling?.cancel()
            settling = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, let self else { return }
                fall()
                settling = nil
            }
        }

        private func updateAlpha() {
            fadeSnow(to: settling == nil ? 1 - shade : 0)
        }

        /// Has flakes fall all over the pane, in place of those that did.
        private func fall() {
            // 34 of them at the most on the upper half of an iPhone, and the
            // smaller they are, the more of them
            let most = 34 * pane.width * pane.height / (402 * 437) / scale
            // The further off, the more
            let shares = nearness.lowerBound.squareRoot()...nearness.upperBound.squareRoot()
            let count = Int((most * (0.2 + 0.8 * intensity) * (shares.upperBound - shares.lowerBound)).rounded())
            let flakes = (0..<count)
                .map { _ in pow(Double.random(in: shares), 2) }
                .sorted()
            // So few would bunch up here and leave gaps there, so each keeps to
            // its own part of the width
            let parts = (0..<count).shuffled().map { part in
                Double(max(part - 1, 0)) / Double(count)...Double(min(part + 2, count)) / Double(count)
            }

            let now = snow.convertTime(CACurrentMediaTime(), from: nil)
            snow.sublayers = zip(flakes, parts).map { flake(at: $0, over: $1, now: now) }
        }

        /// A flake as near as `nearness`, somewhere on its way down by `now`
        /// over a part of the width.
        private func flake(at nearness: Double, over part: ClosedRange<Double>, now: CFTimeInterval) -> CALayer {
            let size = (5.5 + 9 * nearness) * scale
            let opacity = 0.7 + 0.3 * nearness
            let speed = (20 + 26 * nearness) * scale * .random(in: 0.9...1.1)
            // Where it's gone: in a frame, past its bottom edge, which cuts it off
            let bottom = isInFrame ? pane.height + size : pane.height * .random(in: 0.78...1)
            let time = (bottom + size) / speed
            // To the right, where the wind takes the waves and the clouds
            let drift = bottom * .random(in: 0.02...0.1)

            let flake = CALayer()
            flake.contents = (nearness < 0.5 ? FlakePicture.soft : FlakePicture.sharp).randomElement()
            flake.bounds.size = CGSize(width: size, height: size)
            flake.opacity = isInFrame ? Float(opacity) : 0

            // It comes down somewhere else each time, for a few times
            let falls = 6
            let way: [CGPoint] = (0..<falls).flatMap { _ in
                let x = .random(in: part) * (pane.width + drift) - drift
                return [CGPoint(x: x, y: -size), CGPoint(x: x + drift, y: bottom)]
            }
            let fall = CAKeyframeAnimation(keyPath: "position")
            fall.values = way
            fall.keyTimes = (0..<falls).flatMap { [$0, $0 + 1] }.map { NSNumber(value: Double($0) / Double(falls)) }
            fall.duration = Double(falls) * time

            var animations = [fall]
            if !isInFrame {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [opacity, opacity, 0]
                fade.keyTimes = [0, 0.75, 1]
                fade.duration = time
                animations.append(fade)
            }

            let beginning = now - .random(in: 0..<1) * fall.duration
            for animation in animations {
                animation.beginTime = beginning
                animation.repeatCount = .infinity
                // Or it would be gone once the app had left the foreground
                animation.isRemovedOnCompletion = false
                animation.preferredFrameRateRange = .calm
                flake.add(animation, forKey: animation.keyPath)
            }
            // The air has it sway on its way
            flake.swing(
                [
                    Swing(reach: (5 + 7 * nearness) * scale, period: .random(in: 6...10), phase: .random(in: 0..<2 * .pi)),
                    Swing(reach: (2 + 2 * nearness) * scale, period: .random(in: 2.5...4), phase: .random(in: 0..<2 * .pi)),
                ],
                "transform.translation.x",
                beginning: now
            )
            return flake
        }
    }
}

/// What flakes look like, in white: crystals clumped together, too small to
/// tell apart, so they're soft, and a little uneven all around.
private enum FlakePicture {
    static let soft = (0..<3).compactMap { draw($0, softness: 0.45) }
    static let sharp = (0..<3).compactMap { draw($0, softness: 0.32) }

    private static func draw(_ variation: Int, softness: Double) -> CGImage? {
        let side = 48
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 4 * side, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for row in 0..<side {
            for column in 0..<side {
                // From the middle, where the sides are 1 away
                let x = (Double(column) + 0.5) / Double(side / 2) - 1
                let y = (Double(row) + 0.5) / Double(side / 2) - 1
                let angle = atan2(y, x) + 2.4 * Double(variation)
                let edge = 0.94 + 0.05 * sin(2 * angle) + 0.03 * sin(3 * angle + 1)
                    + 0.03 * sin(5 * angle + 3 * Double(variation))
                // Gone from twice the softness inside the edge to the edge
                let inside = min(max((edge - (x * x + y * y).squareRoot()) / (2 * softness), 0), 1)
                let alpha = UInt8((255 * inside * inside * (3 - 2 * inside)).rounded())
                for channel in 0..<4 {
                    pixels[4 * (row * side + column) + channel] = alpha
                }
            }
        }
        return context.makeImage()
    }
}
