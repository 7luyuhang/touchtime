//
//  SharePhoto.swift
//  touchtime
//
//  Created on 21/12/2026.
//

import ImageIO
import Observation
import SwiftUI
import UIKit

/// How a photo is framed behind a share card.
///
/// Neither value depends on the frame: the zoom counts from the photo just
/// covering whichever frame it is in, and the centre is a point of the
/// photo. A photo framed in one ratio therefore keeps its subject in the
/// middle of the others.
struct SharePhotoFraming: Equatable {
    /// 1 is the photo just covering the frame.
    var zoom: CGFloat = 1
    /// The point of the photo at the middle of the frame.
    var center = UnitPoint.center
}

/// A photo from the library that a share card sits on in place of its own
/// backdrop, how it is framed there, and the camera filter it is seen
/// through.
///
/// Observed rather than passed around as a value, so that moving the photo
/// redraws little more than the photo: the share screen and the card hand
/// it on without reading its framing, and only `SharePhotoBackdrop` and the
/// screen's title do.
@Observable
final class SharePhoto {
    let image: UIImage
    var framing = SharePhotoFraming()
    var filter: CameraPreviewFilter = .standard
    /// True while the fingers are zooming the photo; only then does the
    /// share screen's title read the zoom and its crosshair show.
    var isZooming = false

    init(image: UIImage) {
        self.image = image
    }

    /// Most pixels kept of a picked photo. A share image is 1080 pixels
    /// wide and up to 1920 tall, so this leaves room to zoom in before the
    /// photo softens, without a 48 MP original held decoded for as long as
    /// the share screen is up.
    private nonisolated static let maxPixelCount: Double = 8_000_000

    /// Decodes a picked photo the way it was taken, upright, and no larger
    /// than `maxPixelCount`. The limit is on the area rather than on the
    /// longer side, which would leave a panorama too short to cover a
    /// portrait frame sharply.
    nonisolated static func image(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else { return nil }

        let shrink = min(1, (maxPixelCount / (width * height)).squareRoot())
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: (max(width, height) * shrink).rounded(.up),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image)
    }
}

/// A photo laid out in one frame of a share card: how large it is drawn
/// and where, and the bounds that keep it covering the frame.
struct SharePhotoLayout {
    /// The frame to cover, in the card's points.
    let frame: CGSize
    /// The photo's own size; only its proportions count.
    let photoSize: CGSize

    /// From the photo just covering the frame to five times that.
    static let zoomRange: ClosedRange<CGFloat> = 1...5

    /// The photo's size in the frame at a zoom.
    func size(at zoom: CGFloat) -> CGSize {
        guard photoSize.width > 0, photoSize.height > 0 else { return frame }
        let cover = max(frame.width / photoSize.width, frame.height / photoSize.height)
        return CGSize(width: photoSize.width * cover * zoom, height: photoSize.height * cover * zoom)
    }

    /// Where the middle of the photo goes in the frame.
    func position(for framing: SharePhotoFraming) -> CGPoint {
        let size = size(at: framing.zoom)
        return CGPoint(
            x: frame.width / 2 + (0.5 - framing.center.x) * size.width,
            y: frame.height / 2 + (0.5 - framing.center.y) * size.height
        )
    }

    /// The framing as this frame shows it: the zoom within its range, and
    /// the centre no nearer an edge of the photo than half the frame, so
    /// the photo never leaves a gap.
    func resolved(_ framing: SharePhotoFraming) -> SharePhotoFraming {
        let zoom = min(max(framing.zoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let size = size(at: zoom)
        let marginX = min(frame.width / 2 / size.width, 0.5)
        let marginY = min(frame.height / 2 / size.height, 0.5)
        return SharePhotoFraming(
            zoom: zoom,
            center: UnitPoint(
                x: min(max(framing.center.x, marginX), 1 - marginX),
                y: min(max(framing.center.y, marginY), 1 - marginY)
            )
        )
    }

    /// The framing with the photo moved by a distance in the frame.
    func panned(_ framing: SharePhotoFraming, by translation: CGSize) -> SharePhotoFraming {
        var framing = resolved(framing)
        let size = size(at: framing.zoom)
        framing.center.x -= translation.width / size.width
        framing.center.y -= translation.height / size.height
        return resolved(framing)
    }

    /// The framing zoomed by a factor around a point of the frame: what
    /// the photo shows under that point stays under it, unless that would
    /// leave a gap.
    func zoomed(_ framing: SharePhotoFraming, by factor: CGFloat, around anchor: CGPoint) -> SharePhotoFraming {
        var framing = resolved(framing)
        let oldSize = size(at: framing.zoom)
        framing.zoom = min(max(framing.zoom * factor, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let newSize = size(at: framing.zoom)
        let reach = CGSize(width: anchor.x - frame.width / 2, height: anchor.y - frame.height / 2)
        framing.center.x += reach.width / oldSize.width - reach.width / newSize.width
        framing.center.y += reach.height / oldSize.height - reach.height / newSize.height
        return resolved(framing)
    }
}

/// The photo behind a share card, filling the card's frame as framed and
/// seen through its filter, drawn as the camera draws it. Clipped to the
/// frame, so the filter works on no more of the photo than shows, however
/// far it is zoomed.
///
/// The crosshair for centring the photo lies on the photo itself, so the
/// card covers it.
struct SharePhotoBackdrop: View {
    @Environment(\.sharePhotoCrosshairLineWidth) private var crosshairLineWidth
    let photo: SharePhoto
    /// The card's frame, in its points.
    let frame: CGSize

    var body: some View {
        let layout = SharePhotoLayout(frame: frame, photoSize: photo.image.size)
        let framing = layout.resolved(photo.framing)
        let size = layout.size(at: framing.zoom)

        Image(uiImage: photo.image)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width, height: size.height)
            .position(layout.position(for: framing))
            .frame(width: frame.width, height: frame.height)
            .clipped()
            .saturation(photo.filter.saturation)
            .contrast(photo.filter.contrast)
            .overlay {
                if photo.filter == .blur {
                    Rectangle()
                        .fill(CameraPreviewFilter.blurMaterial)
                }
            }
            .overlay {
                if let crosshairLineWidth {
                    SharePhotoCrosshair(photo: photo, lineWidth: crosshairLineWidth)
                }
            }
    }
}

extension EnvironmentValues {
    /// Line width of the crosshair on a share card's photo, in the card's
    /// points. Nil, as in the saved image, leaves the crosshair out.
    @Entry var sharePhotoCrosshairLineWidth: CGFloat? = nil
}

/// Crosshair through the middle of the frame while the photo is pinched, as
/// a guide for centring it, like the one on the cover photo's Crop page.
private struct SharePhotoCrosshair: View {
    let photo: SharePhoto
    /// In the card's points, which the preview scales down.
    let lineWidth: CGFloat

    var body: some View {
        // The opacity sits inside the blend mode so the fade keeps
        // blending with the photo.
        Crosshair()
            .stroke(.white.opacity(0.20), lineWidth: lineWidth)
            .opacity(photo.isZooming ? 1 : 0)
            .animation(.spring(duration: 0.10), value: photo.isZooming)
            .blendMode(.plusLighter)
    }
}

/// Two lines through the middle of a rectangle, from edge to edge.
private struct Crosshair: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}
