//
//  ClockFaceGlass.swift
//  touchtime
//

import SwiftUI

/// The glass disc behind a clock face.
///
/// Resized by scaling: stretched by a resize the system animates itself, glass
/// takes its new corner radius at once and, until its frame catches up, shows
/// pinched into four points.
struct ClockFaceGlass: View {
    let diameter: CGFloat
    /// Whether the glass lights up under a touch
    var isInteractive = true

    var body: some View {
        ResizedByScaling(size: diameter) { _ in
            Circle()
                .fill(Color.black.opacity(0.25))
                .glassEffect(.clear.interactive(isInteractive))
        }
    }
}
