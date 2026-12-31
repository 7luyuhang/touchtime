//
//  AnalogueDial.swift
//  touchtime
//
//  The Apple Watch app's Analogue face: its measurements and its hands.
//  Shared with the iPhone app's DST sheet, whose clocks are drawn like it.
//

import SwiftUI

/// The face's measurements, in proportion to its diameter like a watch face's.
/// The timer's ring keeps to them too, to count round it as the face does.
struct AnalogueDialLayout {
    let diameter: CGFloat

    var radius: CGFloat { diameter / 2 }
    var center: CGPoint { CGPoint(x: radius, y: radius) }
    /// The glass ring the hours are on.
    var ringWidth: CGFloat { diameter * 0.177 }
    /// Inside the ring, where the day and Additional Time show.
    var innerRadius: CGFloat { radius - ringWidth }
    /// The day's and the Additional Time's, clear of the ring at their heights.
    var textWidth: CGFloat { innerRadius * 1.5 }
    /// How far above and below the middle they are.
    var textOffset: CGFloat { innerRadius * 0.47 }
    /// Through the middle of the ring.
    var hourRadius: CGFloat { radius - ringWidth / 2 }
    var hourFontSize: CGFloat { ringWidth * 0.62 }
    /// The seconds' size, as the hours shrunk rather than set smaller, so
    /// that the numbers roll from one to the other in the same font.
    var secondNumberScale: CGFloat { 0.36 / 0.62 }
    /// A second's tick reaching in from just inside the ring's outer edge,
    /// every fifth one longer, as wide as the hands' lines.
    var tickOuterRadius: CGFloat { radius - ringWidth * 0.07 }
    var tickLength: CGFloat { ringWidth * 0.16 }
    var majorTickLength: CGFloat { ringWidth * 0.26 }
    var tickWidth: CGFloat { neckWidth }
    /// Halfway between the ring's inner edge and the longer ticks.
    var secondNumberRadius: CGFloat { (innerRadius + tickOuterRadius - majorTickLength) / 2 }

    /// From the middle to the hour and minute hands' bars.
    var neckLength: CGFloat { radius * 0.13 }
    var neckWidth: CGFloat { max(1, radius * 0.018) }
    var hourHandLength: CGFloat { radius * 0.545 }
    /// Over the hours on the ring.
    var minuteHandLength: CGFloat { radius * 0.925 }
    var handWidth: CGFloat { radius * 0.074 }
    /// The white around the bars' material, as wide as their necks.
    var handEdgeWidth: CGFloat { neckWidth }
    /// Almost to the dial's edge.
    var secondHandLength: CGFloat { radius * 0.98 }
    /// Back past the middle.
    var secondHandTail: CGFloat { radius * 0.142 }
    var secondHandWidth: CGFloat { max(1.5, radius * 0.011) }
    /// Where the hour and minute hands turn, under the second hand's.
    var capDiameter: CGFloat { radius * 0.074 }
    var secondCapDiameter: CGFloat { radius * 0.054 }
    var pinDiameter: CGFloat { radius * 0.019 }

    /// The glass ring, in a frame as wide as the dial.
    var ring: some Shape {
        Circle()
            .inset(by: ringWidth / 2)
            .stroke(style: StrokeStyle(lineWidth: ringWidth))
    }

    /// An hour or minute hand's bar, out from its neck to `length`.
    func handBar(length: CGFloat) -> RadialBar {
        RadialBar(start: neckLength, end: length, width: handWidth)
    }

    /// `radius` from the middle, `hour` hours clockwise from 12 at the top.
    func point(atHour hour: Int, radius: CGFloat) -> CGPoint {
        let angle = Double(hour) / 12 * 2 * .pi
        return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }

    /// `currentHour` at full brightness, each hour after it round the dial a
    /// step dimmer, down to a quarter for the hour before it.
    static func opacity(ofHour hour: Int, currentHour: Int) -> Double {
        let hoursAfter = (hour - currentHour + 12) % 12
        return 1 - 0.75 * Double(hoursAfter) / 11
    }
}

/// The hands, sweeping round with the time now, or the hour hand stopped at
/// the time the Digital Crown shows. From one to the other, and from hour to
/// hour as the Digital Crown turns, the hour hand goes round through the hours
/// between. The minute and second hands only ever show now, blurring out away
/// from it.
struct AnalogueHands: View, Animatable {
    /// The second hand's: `.red` (#FF4245) as plain RGB, as the system color
    /// blends with what it passes over on an iPhone sheet's glass.
    private static let secondHandColor = Color(red: 1, green: 66 / 255, blue: 69 / 255)

    /// Now, to the frame.
    let now: DialTime
    /// The time the Digital Crown shows.
    var shown: DialTime
    /// From 0, now, to 1, the time the Digital Crown shows.
    var adjustment: Double
    let showsMinuteHand: Bool
    let showsSecondHand: Bool
    let layout: AnalogueDialLayout
    /// Rather than the hands, everywhere but inside the hour and minute hands'
    /// bars, for the dial under them to be masked to so the sky shows in them.
    var isCutout = false

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { AnimatablePair(AnimatablePair(shown.hours, shown.minutes), adjustment) }
        set {
            shown = DialTime(hours: newValue.first.first, minutes: newValue.first.second)
            adjustment = newValue.second
        }
    }

    var body: some View {
        let time = now.moved(toward: shown, by: adjustment)

        if isCutout {
            cutout {
                layout.handBar(length: layout.hourHandLength)
                    .fill(.white)
                    .rotationEffect(time.hourAngle)
                minuteBar
            }
        } else {
            hands(at: time)
        }
    }

    /// The minute hand's bar, blurring in and out with the minute hand, so
    /// that what's cut out under it goes with it.
    @ViewBuilder
    private var minuteBar: some View {
        if showsMinuteHand {
            layout.handBar(length: layout.minuteHandLength)
                .fill(.white)
                .rotationEffect(now.minuteAngle)
                .transition(.blurReplace)
        }
    }

    private func hands(at time: DialTime) -> some View {
        ZStack {
            AnalogueHand(length: layout.hourHandLength, layout: layout)
                .rotationEffect(time.hourAngle)
                // Under the minute hand's bar, as the dial is.
                .mask { cutout { minuteBar } }
            if showsMinuteHand {
                AnalogueHand(length: layout.minuteHandLength, layout: layout)
                    .rotationEffect(now.minuteAngle)
                    .transition(.blurReplace)
            }
            Circle()
                .fill(.white)
                .frame(width: layout.capDiameter, height: layout.capDiameter)

            if showsSecondHand {
                ZStack {
                    RadialBar(start: -layout.secondHandTail, end: layout.secondHandLength, width: layout.secondHandWidth)
                        .fill(Self.secondHandColor)
                    Circle()
                        .fill(Self.secondHandColor)
                        .frame(width: layout.secondCapDiameter, height: layout.secondCapDiameter)
                }
                .rotationEffect(now.secondAngle)
                .transition(.blurReplace)
            }

            // Open to the sky, as the bars are.
            Circle()
                .fill(.white)
                .frame(width: layout.pinDiameter, height: layout.pinDiameter)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: layout.diameter, height: layout.diameter)
    }

    /// Everywhere but inside `bars`, out past the frame so as not to cut off
    /// the glass's edge. White rather than the foreground style, here and in
    /// the bars, which on an iPhone sheet's glass is drawn without the blend
    /// mode, and would show rather than cut.
    private func cutout(@ViewBuilder _ bars: () -> some View) -> some View {
        ZStack {
            Rectangle()
                .fill(.white)
                .padding(-layout.radius)
            bars()
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

extension AnalogueHands {
    /// Every hand at `time`, which no Digital Crown moves.
    init(time: DialTime, layout: AnalogueDialLayout, isCutout: Bool = false) {
        self.init(
            now: time,
            shown: time,
            adjustment: 0,
            showsMinuteHand: true,
            showsSecondHand: true,
            layout: layout,
            isCutout: isCutout
        )
    }
}

/// A time on the city's clock as the whole hour nearest it, counted from the
/// reference date, and the minutes either side of that hour. Moved toward
/// another time, each moves on its own: whole hours apart, only the hour hand
/// turns, and the minute hand never goes more than half way round.
struct DialTime {
    var hours: Double
    var minutes: Double

    /// Within a turn, as a CGFloat on 32-bit watches can't hold a count of
    /// every turn since the reference date.
    var hourAngle: Angle {
        .degrees((hours.truncatingRemainder(dividingBy: 12) + minutes / 60) * 30)
    }

    var minuteAngle: Angle {
        .degrees(minutes * 6)
    }

    var secondAngle: Angle {
        .degrees((minutes * 60).truncatingRemainder(dividingBy: 60) * 6)
    }

    /// The whole turns of the hour hand from `other` round to this time, to
    /// the nearest turn.
    func turns(from other: DialTime) -> Double {
        ((hours - other.hours + (minutes - other.minutes) / 60) / 12).rounded()
    }

    /// The same place on the dial, `turns` whole turns of the hour hand on.
    func turned(by turns: Double) -> DialTime {
        DialTime(hours: hours + turns * 12, minutes: minutes)
    }

    /// `amount` of the way from this time to `other`.
    func moved(toward other: DialTime, by amount: Double) -> DialTime {
        DialTime(
            hours: hours + (other.hours - hours) * amount,
            minutes: minutes + (other.minutes - minutes) * amount
        )
    }
}

extension DialTime {
    init(_ date: Date, in timeZone: TimeZone) {
        self.init(date, secondsFromGMT: timeZone.secondsFromGMT(for: date))
    }

    /// On a clock `secondsFromGMT` ahead of UTC, whatever its city's is then.
    init(_ date: Date, secondsFromGMT: Int) {
        let seconds = date.timeIntervalSinceReferenceDate + Double(secondsFromGMT)
        hours = (seconds / 3600).rounded()
        minutes = (seconds - hours * 3600) / 60
    }
}

/// An hour or minute hand pointing up from the dial's middle: a white neck out
/// to a wider bar edged in white, empty inside for the sky to show in.
private struct AnalogueHand: View {
    let length: CGFloat
    let layout: AnalogueDialLayout

    var body: some View {
        let edge = layout.handEdgeWidth

        ZStack {
            // Into the bar's edge, leaving no seam, but short of its middle.
            RadialBar(start: 0, end: layout.neckLength + edge, width: layout.neckWidth)
                .fill(.white)
            layout.handBar(length: length)
                .strokeBorder(.white, lineWidth: edge)
        }
    }
}

/// A bar with round ends on the line up from the middle of its frame, from
/// `start` to `end` along it. Below the middle where `start` is negative.
struct RadialBar: InsettableShape {
    var start: CGFloat
    var end: CGFloat
    let width: CGFloat
    var insetAmount: CGFloat = 0

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(start, end) }
        set { (start, end) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        Capsule(style: .circular).path(in: CGRect(
            x: rect.midX - width / 2,
            y: rect.midY - end,
            width: width,
            height: end - start
        ).insetBy(dx: insetAmount, dy: insetAmount))
    }

    func inset(by amount: CGFloat) -> RadialBar {
        var bar = self
        bar.insetAmount += amount
        return bar
    }
}
