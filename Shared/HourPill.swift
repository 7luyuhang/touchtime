//
//  HourPill.swift
//  touchtime
//
//  Shared between the Apple Watch app's rings and gauges and the iPhone
//  app's UV index and pressure sheets, which are drawn like them.
//

import SwiftUI

/// A pill bent along a circle through its middle, centered below it, or
/// above it once turned over across the ring's bottom.
struct HourPill: Shape {
    let radius: CGFloat
    let length: CGFloat
    let thickness: CGFloat
    let isTurnedOver: Bool

    func path(in rect: CGRect) -> Path {
        let side: CGFloat = isTurnedOver ? -1 : 1
        let center = CGPoint(x: rect.midX, y: rect.midY + side * radius)
        // The round ends reach half the thickness past each end of the arc.
        let sweep = (length - thickness) / radius
        var arc = Path()
        arc.addRelativeArc(
            center: center,
            radius: radius,
            startAngle: .radians(-side * .pi / 2 - sweep / 2),
            delta: .radians(sweep)
        )
        return arc.strokedPath(StrokeStyle(lineWidth: thickness, lineCap: .round))
    }
}
