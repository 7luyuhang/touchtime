//
//  CurvedText.swift
//  touchtime
//
//  Shared between the Apple Watch app's compass and barometer and the iPhone
//  app's wind and pressure sheets, which are drawn like them.
//

import SwiftUI

/// A line of text bent along a circle about the middle of its frame: across
/// the top reading clockwise, or across the bottom turned over to read left
/// to right, like the dial's labels there.
struct CurvedText: View {
    let text: String
    let font: Font
    let radius: CGFloat
    /// The most of the circle the text spans, shrinking to fit beyond it.
    let maxAngle: Angle
    let isAtBottom: Bool

    var body: some View {
        Canvas { context, size in
            let characters = text.map { character in
                context.resolve(
                    Text(verbatim: String(character))
                        .font(font)
                        .foregroundStyle(.white)
                )
            }
            let widths = characters.map { $0.measure(in: size).width }
            let length = widths.reduce(0, +)
            let scale = min(1, radius * maxAngle.radians / length)

            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            // Along the circle from the text's middle to the character's.
            var distance = -length * scale / 2
            for (character, width) in zip(characters, widths) {
                let angle = (distance + width * scale / 2) / radius
                distance += width * scale
                // Clockwise from north: left to right runs clockwise across
                // the top, and counterclockwise across the bottom.
                let position = isAtBottom ? .pi - angle : angle
                var glyph = context
                glyph.translateBy(x: center.x + radius * sin(position), y: center.y - radius * cos(position))
                glyph.rotate(by: .radians(isAtBottom ? -angle : angle))
                glyph.scaleBy(x: scale, y: scale)
                glyph.draw(character, at: .zero)
            }
        }
    }
}
