//
//  CaptureLayout.swift
//  App Store product page header
//
//  Where things are on the render app's screen, in points from its top left
//  corner, for the app to draw them there and the encoder to find them
//  again in a screenshot.
//

import CoreGraphics

enum CaptureLayout {
    /// The header's canvas, across the top of the screen. On an iPhone Pro
    /// Max in landscape, 956 x 440 points at 3x, it's 2868 x 1230 pixels:
    /// the header's 3840 x 1646 at 1 / 1.339, to within a pixel. A point of
    /// the canvas comes out as four pixels of the header.
    static let canvasSize = CGSize(width: 956, height: 410)

    /// The frame's number, under the canvas: in binary, as a row of white (1)
    /// and black (0) squares `numberCell` wide, the lowest bit first, after
    /// one white and one black square that show where the row starts.
    static let numberOrigin = CGPoint(x: 24, y: 418)
    static let numberCell: CGFloat = 12
    static let numberBitCount = 16
}
