//
//  CompassDial.swift
//  touchtime
//
//  The dial of the moon and sun compasses, drawn like the watch's Sun
//  Position (touchtimeWatch/Views/CompassDial.swift): north up on the moon
//  details sheet, and turning against the iPhone's heading in the sun compass.
//

import SwiftUI

// MARK: - Layout

/// A compass dial's measurements, all scaled from its diameter.
struct CompassDialLayout {
    static let lineWidth: CGFloat = 1

    let diameter: CGFloat
    /// How far the sun compass's moon track has opened inside its sun track:
    /// from 0, not at all, as on the other dials, to 1, the two as wide as
    /// each other.
    var moonTrackProgress: CGFloat = 0

    var center: CGPoint { CGPoint(x: diameter / 2, y: diameter / 2) }
    /// The dial's edge, inset to keep its line inside.
    var edgeRadius: CGFloat { (diameter - Self.lineWidth) / 2 }
    /// The outer band N, E, S, W and the degrees sit in.
    var labelBandWidth: CGFloat { diameter * 0.074 }
    /// Through the middle of the labels' band.
    var labelRadius: CGFloat { diameter / 2 - labelBandWidth / 2 }
    var labelFontSize: CGFloat { diameter * 0.037 }
    /// The disc N is cut out of, just clear of the lines either side of the
    /// labels, the outer one inset into the band.
    var northDiscDiameter: CGFloat { max(labelBandWidth - 4, 0) }
    /// The track the moon or the sun travels in, inside the labels' band.
    var trackWidth: CGFloat { diameter * 0.145 }
    var trackOuterRadius: CGFloat { diameter / 2 - labelBandWidth }
    var trackInnerRadius: CGFloat { trackOuterRadius - trackWidth }
    /// Through the middle of the track, where the moon's or the sun's center runs.
    var trackRadius: CGFloat { trackOuterRadius - trackWidth / 2 }

    /// The sun compass's sun, with room between it and the track's rings.
    var sunDiameter: CGFloat { trackWidth * 0.6 }
    /// The sun compass's sun track: the track, narrowing as the moon track
    /// opens inside it.
    var sunTrack: CompassTrack {
        CompassTrack(
            outerRadius: trackOuterRadius,
            width: trackWidth + (splitTrackWidth - trackWidth) * moonTrackProgress
        )
    }
    /// The sun compass's moon track, opening inside the sun track.
    var moonTrack: CompassTrack {
        CompassTrack(outerRadius: sunTrack.innerRadius, width: splitTrackWidth * moonTrackProgress)
    }
    /// Each of the sun compass's tracks with the moon's open: the sun just
    /// inside its lines.
    private var splitTrackWidth: CGFloat { sunDiameter + Self.lineWidth }

    /// `radius` from the center, `degrees` clockwise from the top.
    func point(atDegrees degrees: Double, radius: CGFloat) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }
}

/// A track round the dial, which the sun or the moon travels in.
struct CompassTrack {
    let outerRadius: CGFloat
    let width: CGFloat

    var innerRadius: CGFloat { outerRadius - width }
    /// Through its middle, where the sun's or the moon's center runs.
    var radius: CGFloat { outerRadius - width / 2 }
}

// MARK: - Dial

/// The dial's rings: N, E, S and W and the degrees between them around the
/// outside, the N cut out of a disc, two small ticks between each two, and
/// inside them the track, or the sun compass's sun and moon tracks.
struct CompassDial: View, Animatable {
    private static let labelDegrees = Array(stride(from: 0, to: 360, by: 30))
    /// Every 10° between the labels.
    private static let tickDegrees = stride(from: 0, to: 360, by: 10).filter { !$0.isMultiple(of: 30) }
    private static let tickSize = CGSize(width: 1.5, height: 6)
    /// The rings' and the ticks', lightening what's behind them.
    private static let lineColor = Color.white.opacity(0.12)
    private static let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    let layout: CompassDialLayout
    /// How far the dial is turned counterclockwise, in degrees: 0 with north up.
    var heading: Double = 0
    /// The labels turned over to read left to right across the bottom.
    var flippedLabels = CompassDial.flippedLabels(atHeading: 0)

    var animatableData: Double {
        get { heading }
        set { heading = newValue }
    }

    /// The labels below the sides of the dial turned to `heading`. Updated
    /// from `current`, a label on a side keeps its way up until it's well
    /// past, so a wavering heading can't flip it back and forth.
    static func flippedLabels(atHeading heading: Double, from current: Set<Int>? = nil) -> Set<Int> {
        Set(labelDegrees.filter { degrees in
            // Around the screen, clockwise from the top.
            var angle = (Double(degrees) - heading).truncatingRemainder(dividingBy: 360)
            if angle < 0 {
                angle += 360
            }
            guard let current else {
                // E and W, on the sides with north up, read along the top half.
                return angle > 90 && angle < 270
            }
            let height = cos(angle * .pi / 180)
            return abs(height) > 0.25 ? height < 0 : current.contains(degrees)
        })
    }

    /// `degrees` clockwise from north, in whole degrees and on the compass,
    /// as "114°SE".
    static func bearing(_ degrees: Double) -> String {
        let degrees = (Int(degrees.rounded()) % 360 + 360) % 360
        return "\(degrees)°\(directions[(degrees + 22) / 45 % 8])"
    }

    var body: some View {
        ZStack {
            Path { path in
                var radii = [layout.edgeRadius, layout.trackOuterRadius, layout.sunTrack.innerRadius]
                if layout.moonTrack.width > 0 {
                    radii.append(layout.moonTrack.innerRadius)
                }
                for radius in radii {
                    path.addEllipse(in: CGRect(
                        x: layout.center.x - radius,
                        y: layout.center.y - radius,
                        width: radius * 2,
                        height: radius * 2
                    ))
                }
            }
            .stroke(Self.lineColor, lineWidth: CompassDialLayout.lineWidth)
            .blendMode(.plusLighter)

            ForEach(Self.tickDegrees, id: \.self) { degrees in
                Capsule()
                    .fill(Self.lineColor)
                    .blendMode(.plusLighter)
                    .frame(width: Self.tickSize.width, height: Self.tickSize.height)
                    .rotationEffect(.degrees(Double(degrees) - heading))
                    .position(layout.point(atDegrees: Double(degrees) - heading, radius: layout.labelRadius))
            }

            ForEach(Self.labelDegrees, id: \.self) { degrees in
                let label = Text(verbatim: degrees.isMultiple(of: 90) ? ["N", "E", "S", "W"][degrees / 90] : String(degrees))

                Group {
                    if degrees == 0 {
                        // With the N cut out of it, as on the watch. In a
                        // canvas: cut out under a compositing group instead,
                        // the moon details showed a plain disc.
                        Canvas { context, size in
                            context.fill(Circle().path(in: CGRect(origin: .zero, size: size)), with: .color(.white))
                            context.blendMode = .destinationOut
                            context.draw(
                                context.resolve(label.fontWeight(.bold)),
                                at: CGPoint(x: size.width / 2, y: size.height / 2)
                            )
                        }
                        .frame(width: layout.northDiscDiameter, height: layout.northDiscDiameter)
                    } else {
                        label.foregroundStyle(.white)
                    }
                }
                // Turned along the dial, and over across its bottom half
                // to read left to right, as on the watch.
                .scaleEffect(flippedLabels.contains(degrees) ? -1 : 1)
                .rotationEffect(.degrees(Double(degrees) - heading))
                .position(layout.point(atDegrees: Double(degrees) - heading, radius: layout.labelRadius))
            }
            .font(.system(size: layout.labelFontSize, weight: .semibold, design: .rounded))
        }
        .frame(width: layout.diameter, height: layout.diameter)
    }
}
