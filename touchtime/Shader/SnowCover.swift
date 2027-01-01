//
//  SnowCover.swift
//  touchtime
//
//  The snow that lies about while it snows in a city: on its time card, and at
//  the bottom of the clock's face. It's drawn once for the width it has there,
//  and Core Animation shows it.
//

import SwiftUI

/// Snow lying on what the view covers. Only how hard it snows tells how deep:
/// all of it is there from the start, and it gets no deeper as more falls.
struct SnowCoverView: View {
    /// What it lies on.
    enum Ground {
        /// A card, whose corners are continuous. It's heaped along the card's
        /// top edge, reaching above it, and hangs over the edge a little in
        /// front.
        case card(cornerRadius: CGFloat)
        /// The inside of a circle as wide as the view, at the bottom. The view
        /// is to be clipped to the circle.
        case circle
    }

    /// What it fell out of. Without snow in it, none lies there.
    let sky: SkyColorGradient
    let ground: Ground

    var body: some View {
        let intensity = sky.snowIntensity

        ZStack {
            Color.clear
            if intensity > 0 {
                SnowCover(intensity: intensity, ground: ground, shade: sky.snowShade)
                    .id(intensity)
                    .transition(.opacity)
            }
        }
        // It takes a while to settle, and to melt
        .animation(.easeInOut(duration: 1.5), value: intensity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SnowCover: UIViewRepresentable {
    let intensity: Double
    let ground: SnowCoverView.Ground
    let shade: Double
    @Environment(\.displayScale) private var displayScale

    func makeUIView(context: Context) -> CoverView {
        CoverView()
    }

    func updateUIView(_ view: CoverView, context: Context) {
        view.cover = self
        view.dark.fadeSnow(to: shade)
    }

    final class CoverView: UIView {
        var cover: SnowCover?
        private let snow = UIView()
        /// The dark of the night, over the snow.
        let dark = UIView()

        /// The width the snow was drawn for.
        private var drawnWidth: CGFloat?

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            addSubview(snow)
            addSubview(dark)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let cover, bounds.width > 0, bounds.width != drawnWidth else { return }
            drawnWidth = bounds.width
            let picture = SnowCoverPicture(
                on: cover.ground,
                width: bounds.width,
                depth: 2 + 8 * cover.intensity,
                scale: cover.displayScale
            )
            snow.frame = picture?.frame ?? .zero
            dark.frame = snow.frame
            snow.layer.contents = picture?.snow
            dark.layer.contents = picture?.dark
        }
    }
}

/// What the snow looks like on something of some width.
private struct SnowCoverPicture {
    /// The snow in daylight, and the shadow it casts on what it lies on.
    let snow: CGImage
    /// The dark of the night, in the shape of the snow.
    let dark: CGImage
    /// Where they go, from the top left of what the snow lies on.
    let frame: CGRect

    /// The snow's color where the light falls on it, and where it doesn't.
    private static let lit = SIMD3(0.976, 0.981, 0.986)
    private static let shade = SIMD3(0.651, 0.705, 0.784)
    private static let night = SIMD3(0.065, 0.083, 0.14)

    /// Draws snow that's `depth` points deep.
    init?(on ground: SnowCoverView.Ground, width: Double, depth: Double, scale: Double) {
        switch ground {
        case .card:
            // From above the card's top edge to below it
            frame = CGRect(x: 0, y: -16, width: width, height: 36)
        case .circle:
            // Down to the circle's bottom from where its right end lies, which
            // is the higher one
            let radius = width / 2
            let reach = Section.reach(inCircleOfWidth: width)
            let end = Section.lean + reach
            let top = radius + max(radius * radius - end * end, 0).squareRoot() - 2
            frame = CGRect(x: radius + Section.lean - reach, y: top, width: 2 * reach, height: width - top).integral
        }
        let columns = Int((frame.width * scale).rounded())
        let rows = Int((frame.height * scale).rounded())
        // As many columns as to either side tell its slope
        let reach = Int((0.6 * scale).rounded(.up))
        let sections = (-reach..<columns + reach).map { [frame] column in
            let x = frame.minX + (Double(column) + 0.5) / scale
            return switch ground {
            case .card(let cornerRadius): Section(at: x, onCardOfWidth: width, cornerRadius: cornerRadius, depth: depth)
            case .circle: Section(at: x, inCircleOfWidth: width, depth: depth)
            }
        }
        let rounding = 0.45 * depth + 0.6
        var grain: UInt32 = 1
        var snow = [UInt8](repeating: 0, count: 4 * columns * rows)
        var dark = snow

        for column in 0..<columns {
            let here = sections[column + reach]
            guard here.hold > 0 else { continue }
            let before = sections[column]
            let after = sections[column + 2 * reach]
            let run = Double(2 * reach) / scale
            let topSlope = (after.top - before.top) / run
            let bottomSlope = (after.bottom - before.bottom) / run
            let presence = smoothstep(from: 0.2, to: 1.6, here.bottom - here.top)

            for row in max(Int((here.top - 1 - frame.minY) * scale), 0)..<rows {
                // How far in from its top and from its bottom this is, across
                // either edge rather than straight down
                let y = frame.minY + (Double(row) + 0.5) / scale
                let fromTop = (y - here.top) / (1 + topSlope * topSlope).squareRoot()
                let fromBottom = (here.bottom - y) / (1 + bottomSlope * bottomSlope).squareRoot()
                let underTop = smoothstep(from: -0.45, to: 0.45, fromTop)
                let overBottom = smoothstep(from: -0.35, to: 0.35, fromBottom)
                let coverage = presence * underTop * overBottom

                // Round at the top, toward the light, which comes from a little
                // to the right, and at the bottom, away from it
                let facingUp = 1 - smoothstep(from: 0, to: rounding, fromTop)
                let facingDown = 1 - smoothstep(from: 0, to: rounding, fromBottom)
                var light = 0.7 - 0.62 * facingDown
                light += (0.3 + 0.22 * min(max(topSlope, -1), 1)) * facingUp
                // Grainy
                grain = grain &* 1_664_525 &+ 1_013_904_223
                light += 0.1 * (Double(grain) / Double(UInt32.max) - 0.5)
                light = min(max(light, 0), 1)
                let color = Self.shade + (Self.lit - Self.shade) * light

                let below = max(y - here.bottom, 0)
                let shadow = y < here.top ? 0 : here.shadow * exp(-below / (0.22 * depth + 0.8))

                let pixel = 4 * (row * columns + column)
                for channel in 0..<3 {
                    snow[pixel + channel] = UInt8((255 * coverage * color[channel]).rounded())
                    dark[pixel + channel] = UInt8((255 * coverage * Self.night[channel]).rounded())
                }
                snow[pixel + 3] = UInt8((255 * (coverage + shadow * (1 - coverage))).rounded())
                dark[pixel + 3] = UInt8((255 * coverage).rounded())
            }
        }

        guard let snow = Self.image(of: snow, columns: columns, rows: rows),
              let dark = Self.image(of: dark, columns: columns, rows: rows) else { return nil }
        self.snow = snow
        self.dark = dark
    }

    /// The snow at one place along what it lies on, measured down from the top
    /// of that.
    private struct Section {
        let top: Double
        let bottom: Double
        /// How well it's held there, from 0 to 1.
        let hold: Double
        /// How dark its shadow is right under it.
        let shadow: Double

        init(at x: Double, onCardOfWidth width: Double, cornerRadius: Double, depth: Double) {
            // The card's own edge. Continuous corners run further along the
            // sides than their radius; this follows them to within a fifth of
            // a point
            let corner = 1.21 * cornerRadius
            let over = min(max(1 - min(x, width - x) / corner, 0), 0.995)
            let inner = 1 - pow(over, 2.5)
            let edge = corner * (1 - pow(inner, 0.4))
            // Snow slides off what's steeper than about 45 degrees
            hold = 1 - smoothstep(from: 0.15, to: 1.15, pow(over, 1.5) * pow(inner, -0.6))
            // Fainter toward its ends, where it's thinner
            shadow = 0.26 * smoothstep(from: 0, to: 0.8, hold)

            // Heaped up in long, soft swells. The highest are clear of the
            // buttons over either end of the card
            let heap = 0.82 + 0.9 * noise(at: (x - 45) / 83, 27) + 0.25 * noise(at: x / 27, 28)
            // Hanging over in front in rounded lobes of all sizes
            let lobes = 0.62 * noise(at: x / 11, 9) + noise(at: x / 26, 10)
            let hang = 0.8 + 0.12 * depth + 0.42 * depth * smoothstep(from: -0.3, to: 0.55, lobes)
            // Loose at its edges, down to the grains
            let loose = 0.35 * noise(at: x / 1.7, 11)

            top = edge - depth * heap * pow(hold, 0.6) + loose
            bottom = edge + hang * hold.squareRoot() + 0.5 * loose
        }

        init(at x: Double, inCircleOfWidth width: Double, depth: Double) {
            let radius = width / 2
            let side = x - radius
            let edge = radius + max(radius * radius - side * side, 0).squareRoot()
            // It slides down the sides to the middle, and lies a little to the
            // right of that, where the wind takes the flakes
            hold = 1 - smoothstep(from: 0, to: Self.reach(inCircleOfWidth: width), abs(side - Self.lean))
            shadow = 0

            // The highest swell is between two of the clock's numbers, which
            // keeps even heavy snow clear of them
            let heap = 1.25 + 1.1 * noise(at: side / 52, 43) + 0.5 * noise(at: side / 19, 44)
            let loose = 0.35 * noise(at: side / 1.7, 33)

            top = edge - depth * heap * hold + loose
            // A little further than the circle, which cuts it off before it
            // gets as dark as it is under a card's edge
            bottom = edge + 2
        }

        /// How far to the right of a circle's middle the snow in it lies.
        static let lean = 8.0

        /// How far to either side of there it reaches.
        static func reach(inCircleOfWidth width: Double) -> Double {
            0.26 * width
        }
    }

    private static func image(of pixels: [UInt8], columns: Int, rows: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: columns,
            height: rows,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: 4 * columns,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

/// Goes from 0 at `start` to 1 at `end`, and is level at either.
private func smoothstep(from start: Double, to end: Double, _ value: Double) -> Double {
    let share = min(max((value - start) / (end - start), 0), 1)
    return share * share * (3 - 2 * share)
}

/// Goes up and down along a line without ever repeating, from about -0.5 to
/// 0.5, and differently for each `variation`.
private func noise(at x: Double, _ variation: UInt32) -> Double {
    func slope(at cell: Double) -> Double {
        var hash = UInt32(truncatingIfNeeded: Int(cell)) &* 0x27d4_eb2d &+ variation &* 0x9e37_79b9
        hash ^= hash >> 15
        hash = hash &* 0x2c1b_3c6d
        hash ^= hash >> 12
        hash = hash &* 0x297a_2d39
        hash ^= hash >> 15
        return 2 * Double(hash) / Double(UInt32.max) - 1
    }
    let cell = x.rounded(.down)
    let along = x - cell
    let blend = smoothstep(from: 0, to: 1, along)
    return (1 - blend) * slope(at: cell) * along + blend * slope(at: cell + 1) * (along - 1)
}
