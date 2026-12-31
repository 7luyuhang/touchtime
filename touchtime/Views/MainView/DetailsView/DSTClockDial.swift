//
//  DSTClockDial.swift
//  touchtime
//
//  Created on 17/10/2026.
//

import SwiftUI

/// A clock drawn like the Apple Watch app's Analogue face: the hours on a glass
/// ring, fading from the clock's own, and hollow hands the sheet shows in, with
/// the time in digits where the watch has its date. Given an `hourHandShift`,
/// it also sweeps the range the hour hand jumped over, drawn like the timer's
/// set range.
struct DSTClockDial: View {
    let date: Date
    /// The clock's offset from UTC, in seconds
    let secondsFromGMT: Int
    let use24HourFormat: Bool
    /// How far the clock was moved, in seconds: negative when it went back
    var hourHandShift: Int = 0

    /// Seconds since midnight on this clock
    private var secondsIntoDay: Double {
        let seconds = (date.timeIntervalSince1970 + Double(secondsFromGMT)).truncatingRemainder(dividingBy: 86_400)
        return seconds < 0 ? seconds + 86_400 : seconds
    }

    private var hour: Int { Int(secondsIntoDay / 3_600) }

    /// The hour on the dial, 1 to 12
    private var dialHour: Int { hour % 12 == 0 ? 12 : hour % 12 }

    /// e.g. "13:38", or "1:38" on a 12-hour clock
    private var timeText: String {
        let minute = Int(secondsIntoDay / 60) % 60
        guard !use24HourFormat else { return String(format: "%02d:%02d", hour, minute) }
        return String(format: "%d:%02d", dialHour, minute)
    }

    var body: some View {
        GeometryReader { proxy in
            dial(layout: AnalogueDialLayout(diameter: min(proxy.size.width, proxy.size.height)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(timeText)
    }

    private func dial(layout: AnalogueDialLayout) -> some View {
        let time = DialTime(date, secondsFromGMT: secondsFromGMT)

        return ZStack {
            ZStack {
                DialFace(layout: layout, currentHour: dialHour)

                if hourHandShift != 0 {
                    let hourAngle = time.hourAngle.degrees
                    let angleBeforeShift = hourAngle - Double(hourHandShift) / 120
                    HourHandSweep(
                        startAngle: min(angleBeforeShift, hourAngle),
                        endAngle: max(angleBeforeShift, hourAngle),
                        size: layout.diameter
                    )
                }
            }
            // Cut out inside the hands' bars, which the sheet shows in
            .mask { AnalogueHands(time: time, layout: layout, isCutout: true) }

            // Not cut out, unlike the watch's date: a hand passing over it would
            // hide a whole digit
            Text(timeText)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .animation(.spring(), value: timeText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                // Any larger and it runs into the hands' middle
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: layout.textWidth)
                .offset(y: layout.textOffset)

            AnalogueHands(time: time, layout: layout)
        }
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// The hours upright around the glass ring, which change only with the hour,
/// not as the hands sweep.
private struct DialFace: View {
    let layout: AnalogueDialLayout
    /// 1 to 12, the brightest
    let currentHour: Int

    var body: some View {
        ZStack {
            layout.ring
                .fill(Color.black.opacity(0.10))
                .glassEffect(.clear, in: layout.ring)

            ForEach(1...12, id: \.self) { hour in
                Text(verbatim: String(hour))
                    .font(.system(size: layout.hourFontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(AnalogueDialLayout.opacity(ofHour: hour, currentHour: currentHour)))
                    .blendMode(.plusLighter)
                    .position(layout.point(atHour: hour, radius: layout.hourRadius))
            }
        }
        // The brightness moves along to the next hour
        .animation(.smooth, value: currentHour)
        .frame(width: layout.diameter, height: layout.diameter)
    }
}

/// A range on the dial: the sector fading out from the center, the arc along
/// the rim and the two edge lines.
private struct HourHandSweep: View {
    // Degrees clockwise from 12; `endAngle` is the larger
    let startAngle: Double
    let endAngle: Double
    let size: CGFloat

    private var center: CGPoint { CGPoint(x: size / 2, y: size / 2) }
    private var radius: CGFloat { size / 2 }

    private func addRimArc(to path: inout Path) {
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(startAngle - 90),
            endAngle: .degrees(endAngle - 90),
            clockwise: false
        )
    }

    var body: some View {
        ZStack {
            Path { path in
                path.move(to: center)
                addRimArc(to: &path)
                path.closeSubpath()
            }
            .fill(
                RadialGradient(
                    colors: [.white.opacity(0.10), .white.opacity(0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: radius
                )
            )
            .blendMode(.plusLighter)

            Path { path in
                addRimArc(to: &path)
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))

            edgeLine(at: startAngle)
            edgeLine(at: endAngle)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }

    private func edgeLine(at angle: Double) -> some View {
        let length = radius * 0.7
        let radians = (angle - 90) * .pi / 180
        let end = UnitPoint(
            x: 0.5 + (length / size) * CGFloat(cos(radians)),
            y: 0.5 + (length / size) * CGFloat(sin(radians))
        )

        return Path { path in
            path.move(to: center)
            path.addLine(to: CGPoint(x: end.x * size, y: end.y * size))
        }
        .stroke(
            LinearGradient(
                colors: [.white.opacity(0.25), .white.opacity(0)],
                startPoint: .center,
                endPoint: end
            ),
            style: StrokeStyle(lineWidth: 1.25, lineCap: .round)
        )
        .blendMode(.plusLighter)
    }
}

#Preview {
    HStack(spacing: 24) {
        DSTClockDial(date: .now, secondsFromGMT: 3_600, use24HourFormat: true)
        DSTClockDial(date: .now, secondsFromGMT: 0, use24HourFormat: true, hourHandShift: -3_600)
    }
    .frame(height: 160)
    .padding()
    .preferredColorScheme(.dark)
}
