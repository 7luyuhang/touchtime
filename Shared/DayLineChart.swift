//
//  DayLineChart.swift
//  touchtime
//
//  Shared between the Apple Watch app's gauges and the iPhone app's UV index
//  and pressure sheets, which are drawn like them.
//

import SwiftUI

/// The chosen day's value through the day, under Precipitation's, UV Index's,
/// Humidity's and Pressure's gauges, from midnight at the left to midnight at
/// the right, on a scale as tall as the chart, raised or lowered so the line
/// has as much room over it as under it, whatever its height: a line in the
/// scale's colors for how high it is at each point, and on today's, a dot at
/// now, both as on the weather ring's temperatures, with the line before it,
/// and any of it too low to color, uncolored, as the ring's track is.
/// From day to day, the line reshapes into the next day's rather than
/// replacing it, and without a day to chart, it blurs away.
struct DayLineChart: View {
    /// Across the day, a quarter hour apart, as many for every day so one
    /// day's line can turn into another's.
    static let sampleCount = 96
    /// Of the gauge's diameter: room for the value to rise and fall, staying
    /// clear below the arc's ends and the days beside them.
    static let heightShare: CGFloat = 0.10

    /// Evenly spaced through the day, from midnight to midnight. Nil without
    /// a day to chart.
    let samples: Samples?
    /// The values the chart's height spans, bottom to top. Any beyond are held
    /// to its bounds.
    let scale: ClosedRange<Double>
    /// Up the scale, from its bottom to its top, or one for all of it.
    let colors: [Color]
    /// Where the line is under it, it's left uncolored, as what's gone by is.
    /// Nil to color all the rest of the day.
    var leastColoredValue: Double? = nil
    /// How far through today now is, where today's dot goes.
    let nowFraction: Double
    /// Whether the chosen day is today, the one with the dot.
    let isToday: Bool
    let lineWidth: CGFloat

    /// As thick as the weather ring's arc of temperatures.
    static func lineWidth(ringWidth: CGFloat) -> CGFloat {
        ringWidth * 0.10
    }

    /// How far down to move the chart from the bottom of the gauge's circle,
    /// a line's width under the label over it, to sit as far below the label
    /// as above the date `spaceBelow` under the circle.
    static func offset(lineWidth: CGFloat, spaceBelow: CGFloat) -> CGFloat {
        max(spaceBelow - lineWidth, 0) / 2
    }

    var body: some View {
        ZStack {
            // What's gone by, and any of the rest too low to color,
            // uncolored as the weather ring's track is: lighter where the sky
            // is, but on its own, since the color on it would wash out.
            // Blended outside the blur it comes and goes with, so it lightens
            // the sky as it blurs in and out too, rather than only once it's
            // in.
            ZStack {
                if let samples {
                    part(.past, samples: samples)
                        .transition(.blurReplace)
                }
            }
            .blendMode(.plusLighter)

            ZStack {
                if let samples {
                    part(.ahead, samples: samples)
                        .transition(.blurReplace)
                }
            }
        }
    }

    private func part(_ part: DayLinePart.Part, samples: Samples) -> DayLinePart {
        DayLinePart(
            part: part,
            samples: samples,
            scale: scale,
            colors: colors,
            leastColoredValue: leastColoredValue,
            nowFraction: nowFraction,
            isToday: isToday,
            lineWidth: lineWidth
        )
    }
}

/// One of the chart's parts, which blur in and out each on its own, so the
/// part gone by can blend with the sky outside its blur.
private struct DayLinePart: View, Animatable {
    enum Part {
        /// What's gone by, and any of the rest too low to color, with a hole
        /// where today's dot is.
        case past
        /// The rest of the day where it's colored, in the scale's colors, and
        /// today's dot.
        case ahead
    }

    /// From `start` to `end` of the way through the day.
    private typealias Stretch = (start: Double, end: Double)

    /// How far the dot and the sky ringing it reach from its middle, in line
    /// widths.
    private static let dotReach: CGFloat = 1.125

    let part: Part
    var samples: DayLineChart.Samples
    let scale: ClosedRange<Double>
    let colors: [Color]
    let leastColoredValue: Double?
    let nowFraction: Double
    let isToday: Bool
    let lineWidth: CGFloat
    /// How much of the day has gone by: up to now on today, and none on the
    /// days ahead.
    private var pastFraction: Double

    init(
        part: Part,
        samples: DayLineChart.Samples,
        scale: ClosedRange<Double>,
        colors: [Color],
        leastColoredValue: Double?,
        nowFraction: Double,
        isToday: Bool,
        lineWidth: CGFloat
    ) {
        self.part = part
        self.samples = samples
        self.scale = scale
        self.colors = colors
        self.leastColoredValue = leastColoredValue
        self.nowFraction = nowFraction
        self.isToday = isToday
        self.lineWidth = lineWidth
        pastFraction = isToday ? nowFraction : 0
    }

    var animatableData: AnimatablePair<DayLineChart.Samples, Double> {
        get { AnimatablePair(samples, pastFraction) }
        set { (samples, pastFraction) = (newValue.first, newValue.second) }
    }

    var body: some View {
        GeometryReader { geometry in
            // In from the edges by the dot's reach, so neither it nor the line
            // is cut off.
            let room = CGRect(origin: .zero, size: geometry.size)
                .insetBy(dx: lineWidth * Self.dotReach, dy: lineWidth * Self.dotReach)
            // The scale's, moved up or down for the line's lowest and highest
            // points to be as far from the bottom of the room as from its top.
            // Following the samples as they animate, the line stays there as
            // it reshapes.
            let plot = room.offsetBy(dx: 0, dy: (lineMiddle - 0.5) * room.height)
            let width = max(geometry.size.width, 1)
            let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            let dotPoint = point(at: nowFraction, value: value(at: nowFraction), in: plot)
            let colored = coloredStretches

            switch part {
            case .past:
                ZStack {
                    line(along: uncoloredStretches(around: colored), in: plot)
                        .stroke(.white.opacity(0.10), style: style)
                    dot(isHole: true)
                        .position(dotPoint)
                }
                .compositingGroup()
            case .ahead:
                ZStack {
                    line(along: colored, in: plot)
                        .stroke(
                            // Along the day, each point in the color at its
                            // value all the way across the line. Up the
                            // scale, the line is thick enough against the
                            // chart to run from one color at its bottom edge
                            // to the next at its top.
                            LinearGradient(
                                stops: colorStops,
                                startPoint: UnitPoint(x: plot.minX / width, y: 0.5),
                                endPoint: UnitPoint(x: plot.maxX / width, y: 0.5)
                            ),
                            style: style
                        )
                    dot(isHole: false)
                        .position(dotPoint)
                }
                .compositingGroup()
            }
        }
    }

    /// From `start` to `end` of the way through the day.
    private func line(from start: Double, to end: Double, in plot: CGRect) -> Path {
        guard end > start else { return Path() }
        return Path { path in
            path.addLines(corners(from: start, to: end).map { point(at: $0, value: value(at: $0), in: plot) })
        }
    }

    private func line(along stretches: [Stretch], in plot: CGRect) -> Path {
        Path { path in
            for stretch in stretches {
                path.addPath(line(from: stretch.start, to: stretch.end, in: plot))
            }
        }
    }

    /// `start`, `end`, and each sample's place between them, the line running
    /// straight from one to the next.
    private func corners(from start: Double, to end: Double) -> [Double] {
        let last = max(samples.values.count - 1, 1)
        return [start] + (0...last).map { Double($0) / Double(last) }.filter { $0 > start && $0 < end } + [end]
    }

    /// The rest of the day, or with a least value colored, only where the
    /// line is at it or over.
    private var coloredStretches: [Stretch] {
        guard pastFraction < 1 else { return [] }
        guard let leastColoredValue else { return [(pastFraction, 1)] }
        let corners = corners(from: pastFraction, to: 1)
        var stretches: [Stretch] = []
        var stretchStart: Double? = value(at: pastFraction) >= leastColoredValue ? pastFraction : nil
        for (previous, next) in zip(corners, corners.dropFirst()) {
            let (previousValue, nextValue) = (value(at: previous), value(at: next))
            guard (previousValue >= leastColoredValue) != (nextValue >= leastColoredValue) else { continue }
            // Where the straight line between them crosses the least value.
            let share = (leastColoredValue - previousValue) / (nextValue - previousValue)
            let crossing = previous + (next - previous) * share
            if let start = stretchStart {
                stretches.append((start, crossing))
                stretchStart = nil
            } else {
                stretchStart = crossing
            }
        }
        if let start = stretchStart {
            stretches.append((start, 1))
        }
        return stretches
    }

    /// Each of the line's corners through the day, in the color at its value.
    private var colorStops: [Gradient.Stop] {
        corners(from: 0, to: 1).map { fraction in
            Gradient.Stop(color: color(at: share(of: value(at: fraction))), location: fraction)
        }
    }

    /// `share` of the way up the scale's colors, blended as a gradient of
    /// them blends them, so the line matches the gauge's arc where they're
    /// at the same value.
    private func color(at share: Double) -> Color {
        guard colors.count > 1 else { return colors.first ?? .clear }
        let position = share * Double(colors.count - 1)
        let index = min(Int(position), colors.count - 2)
        return colors[index].mix(with: colors[index + 1], by: position - Double(index), in: .device)
    }

    /// What's gone by, and the rest of the day between `coloredStretches`.
    private func uncoloredStretches(around coloredStretches: [Stretch]) -> [Stretch] {
        var stretches: [Stretch] = []
        var start = 0.0
        for stretch in coloredStretches {
            stretches.append((start, stretch.start))
            start = stretch.end
        }
        stretches.append((start, 1))
        return stretches
    }

    /// Today's, placed even while hidden so it comes and goes where it is, in
    /// a ring cut out of its layer so the sky rings it, or for the layer of
    /// what's gone by, only the hole, as on the weather ring.
    private func dot(isHole: Bool) -> some View {
        ZStack {
            if isToday {
                Circle()
                    .fill(.white)
                    .blendMode(isHole ? .destinationOut : .normal)
                    .background {
                        // White rather than the foreground style, which on
                        // the glass of an iPhone sheet is drawn without the
                        // blend mode, and would show rather than cut.
                        Circle()
                            .stroke(.white, lineWidth: lineWidth * 0.75)
                            .blendMode(.destinationOut)
                    }
                    .frame(width: lineWidth * 1.5, height: lineWidth * 1.5)
                    .transition(.scale)
            }
        }
    }

    /// On the line, between the samples either side.
    private func value(at fraction: Double) -> Double {
        let values = samples.values
        guard values.count > 1 else { return values.first ?? 0 }
        let position = min(max(fraction, 0), 1) * Double(values.count - 1)
        let index = min(Int(position), values.count - 2)
        return values[index] + (values[index + 1] - values[index]) * (position - Double(index))
    }

    private func point(at fraction: Double, value: Double, in plot: CGRect) -> CGPoint {
        CGPoint(x: plot.minX + plot.width * fraction, y: plot.maxY - plot.height * share(of: value))
    }

    /// Halfway between the line's lowest and highest points, as a share of
    /// the scale from its bottom.
    private var lineMiddle: Double {
        let shares = samples.values.map(share(of:))
        guard let lowest = shares.min(), let highest = shares.max() else { return 0.5 }
        return (lowest + highest) / 2
    }

    /// How far up the scale `value` is, from 0 at its bottom to 1 at its top.
    private func share(of value: Double) -> Double {
        let span = scale.upperBound - scale.lowerBound
        guard span > 0 else { return 0.5 }
        return (min(max(value, scale.lowerBound), scale.upperBound) - scale.lowerBound) / span
    }
}

extension DayLineChart {
    /// A day's samples for the chart, which animate from one day's to the
    /// next sample by sample.
    struct Samples: VectorArithmetic {
        var values: [Double]

        static var zero: Self {
            Self(values: [])
        }

        var magnitudeSquared: Double {
            values.reduce(0) { $0 + $1 * $1 }
        }

        static func + (lhs: Self, rhs: Self) -> Self {
            lhs.combined(with: rhs, by: +)
        }

        static func - (lhs: Self, rhs: Self) -> Self {
            lhs.combined(with: rhs, by: -)
        }

        mutating func scale(by rhs: Double) {
            values = values.map { $0 * rhs }
        }

        /// Sample by sample, with zero for any the other lacks, as `zero` has
        /// none.
        private func combined(with other: Self, by operation: (Double, Double) -> Double) -> Self {
            Self(values: (0..<max(values.count, other.values.count)).map { index in
                operation(
                    values.indices.contains(index) ? values[index] : 0,
                    other.values.indices.contains(index) ? other.values[index] : 0
                )
            })
        }
    }
}

extension DayLineChart.Samples {
    /// `hourly`'s values, by the start of each hour, as a smooth line sampled
    /// evenly from `day`, a midnight in `calendar`, to the next, or nil unless
    /// the hours cover the day.
    init?(hourly: [Date: Double], day: Date, calendar: Calendar) {
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        let dayHours = dayEnd.timeIntervalSince(day) / 3600
        // Hours past each end too, for the line to carry on as it would.
        let margin = SmoothLine.reach + 1
        let points = hourly
            .map { (x: $0.key.timeIntervalSince(day) / 3600, y: $0.value) }
            .filter { $0.x > -margin && $0.x < dayHours + margin }
            .sorted { $0.x < $1.x }
        // Within an hour, as hours start off a half-hour city's midnight.
        guard let first = points.first, let last = points.last, first.x <= 1, last.x >= dayHours - 1 else {
            return nil
        }
        self.init(values: SmoothLine(points: points).values(
            from: 0,
            every: dayHours / Double(DayLineChart.sampleCount),
            count: DayLineChart.sampleCount + 1
        ))
    }
}

/// Hourly values as a smooth line that never strays above or below them.
/// UV indexes, whole numbers, rise and fall in steps, which a curve through
/// each one would show; rather, they're joined straight, and each moment
/// takes the line around it, weighted by a bell curve an hour wide either
/// side.
private struct SmoothLine {
    /// How far either side of a moment it takes the line from, in hours: past
    /// three times the bell curve's width, it weighs next to nothing.
    static let reach = 3.0

    /// In order along x, in hours.
    let points: [(x: Double, y: Double)]

    /// `count` moments' values from `start`, `step` hours apart.
    func values(from start: Double, every step: Double, count: Int) -> [Double] {
        let stepsAnHour = 1 / step
        let reachSteps = Int((Self.reach * stepsAnHour).rounded(.up))
        let weights = (-reachSteps...reachSteps).map { offset in
            exp(-pow(Double(offset) / stepsAnHour, 2) / 2)
        }
        let totalWeight = weights.reduce(0, +)
        let straight = (-reachSteps..<(count + reachSteps)).map { offset in
            straightValue(at: start + Double(offset) * step)
        }
        return (0..<count).map { index in
            zip(weights, straight[index...]).reduce(0) { $0 + $1.0 * $1.1 } / totalWeight
        }
    }

    /// Joined straight from point to point, and level beyond the first and last.
    private func straightValue(at x: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        guard x > first.x else { return first.y }
        guard let next = points.firstIndex(where: { $0.x >= x }) else { return last.y }
        let previous = points[next - 1]
        return previous.y + (points[next].y - previous.y) * (x - previous.x) / (points[next].x - previous.x)
    }
}
