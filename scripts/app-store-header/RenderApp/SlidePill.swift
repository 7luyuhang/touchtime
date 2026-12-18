//
//  SlidePill.swift
//  App Store product page header
//
//  The app's Slide to Adjust control as it looks mid-slide: the tick tape
//  between its two chevrons, on Liquid Glass, without the idle label.
//  Mirrors `ScrollTimeView.mainContent` and `ScrollTimeDotsIndicator` in
//  touchtime/Views/MainView/ScrollTime.swift, which can't be compiled on
//  their own; keep the two in step.
//

import SwiftUI

struct SlidePill: View {
    /// How far the tick tape has slid, in the app's points; positive is to
    /// the right.
    var tapeOffset: CGFloat

    /// How many times its size in the app the control is drawn at, every
    /// part of it alike. At 1.2 it's 384 points wide, with a little room to
    /// spare in the 410 across the middle of the canvas that App Store
    /// Connect wants a header's subject kept within (the art safe area: 1646
    /// of the header's 3840 pixels). Past 1.28, its ends could be cut off
    /// on some screens.
    private static let scale: CGFloat = 1.2

    /// The app's control is as wide as the screen. Here it only has to hold
    /// the tape and its chevrons.
    private static let width: CGFloat = 320
    private static let height: CGFloat = 52
    private static let padding: CGFloat = 16
    /// The size of `.subheadline`, which the app sets the chevrons in.
    private static let fontSize: CGFloat = 15

    var body: some View {
        ZStack {
            TickTape(scrollOffset: tapeOffset, scale: Self.scale)

            HStack {
                Image(systemName: "chevron.left")
                Spacer()
                Image(systemName: "chevron.right")
            }
            .fontWeight(.semibold)
            .foregroundStyle(.primary)
        }
        .padding(.horizontal, Self.padding * Self.scale)
        .font(.system(size: Self.fontSize * Self.scale))
        .frame(width: Self.width * Self.scale, height: Self.height * Self.scale)
        .glassEffect(.regular.interactive())
    }
}

/// Ruler-style tick tape: 2pt ticks every 10pt, every fifth one taller,
/// fading out from the center, wrapping as it slides. Those are the app's
/// points, and so is `scrollOffset`: the tape is drawn `scale` times as large.
private struct TickTape: View {
    var scrollOffset: CGFloat
    var scale: CGFloat

    private static let width: CGFloat = 232
    private static let tickSpacing: CGFloat = 10
    private static let tickWidth: CGFloat = 2
    private static let minorHeight: CGFloat = 8
    private static let majorHeight: CGFloat = 12
    private static let majorInterval = 5

    var body: some View {
        Canvas { context, _ in
            // From here on, in the app's points
            context.scaleBy(x: scale, y: scale)
            let halfWidth = Self.width / 2
            let midY = Self.majorHeight / 2

            let firstIndex = Int(floor((-Self.tickWidth - scrollOffset) / Self.tickSpacing))
            let lastIndex = Int(ceil((Self.width + Self.tickWidth - scrollOffset) / Self.tickSpacing))

            for index in firstIndex...lastIndex {
                let x = CGFloat(index) * Self.tickSpacing + scrollOffset
                let opacity = max(0, 1 - abs(x - halfWidth) / halfWidth)
                guard opacity > 0 else { continue }

                let height = index.isMultiple(of: Self.majorInterval)
                    ? Self.majorHeight
                    : Self.minorHeight
                let rect = CGRect(
                    x: x - Self.tickWidth / 2,
                    y: midY - height / 2,
                    width: Self.tickWidth,
                    height: height
                )
                context.fill(
                    Capsule().path(in: rect),
                    with: .color(.primary.opacity(opacity))
                )
            }
        }
        .frame(width: Self.width * scale, height: Self.majorHeight * scale)
    }
}
