//
//  SharePhotoFramingGesture.swift
//  touchtime
//
//  Created on 21/12/2026.
//

import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Frames a share card's photo with the fingers on it: the photo moves
/// with the middle of the fingers and zooms as they spread, however many
/// there are and whenever each of them lands or lifts.
///
/// SwiftUI's drag and pinch don't add up to that. A drag is one finger and
/// a pinch two that land together: two fingers moving side by side are
/// neither, a pinch says nothing of where its fingers went, and a second
/// finger joining a drag drags the photo itself instead of zooming it.
struct SharePhotoFramingGesture: UIGestureRecognizerRepresentable {
    /// Off while there is no photo to frame.
    var isEnabled = true
    /// What the fingers did since the call before, and where their middle
    /// is now, in the space of the view the gesture is on.
    let onChanged: (_ change: SharePhotoFramingRecognizer.Change, _ location: CGPoint) -> Void
    /// Whether the fingers are zooming, told with every change and as soon
    /// as they stop.
    let onZooming: (_ isZooming: Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> SharePhotoFramingRecognizer {
        SharePhotoFramingRecognizer()
    }

    func updateUIGestureRecognizer(_ recognizer: SharePhotoFramingRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: SharePhotoFramingRecognizer, context: Context) {
        if let change = recognizer.takeChange() {
            onChanged(change, context.converter.localLocation)
        }
        onZooming(recognizer.isZooming)
    }
}

/// Follows every finger on its view as one gesture, and reports how far
/// their middle goes and how much they spread. It begins with the first
/// movement, so the photo is under the finger from the start, and lasts
/// until the last finger lifts.
final class SharePhotoFramingRecognizer: UIGestureRecognizer {
    /// What the fingers did between two readings.
    struct Change {
        /// How far the middle of the fingers went.
        var translation = CGSize.zero
        /// How much further apart the fingers are, as a factor.
        var magnification: CGFloat = 1
    }

    /// Where the fingers are: their middle, and how far from it they are
    /// on average, which is what spreading them changes.
    private struct Grip {
        let middle: CGPoint
        let spread: CGFloat
    }

    /// How much the spread has to change before the fingers zoom. Fingers
    /// moving the photo together drift a little apart and back, and would
    /// zoom it with every drift.
    private static let zoomSlop: CGFloat = 5

    private var fingers: Set<UITouch> = []
    /// As of the last movement, which the next one is measured from.
    private var grip: Grip?
    /// The spread of the fingers as they are held now, which the slop
    /// counts from; nil once they are past it and zooming.
    private var restingSpread: CGFloat?
    /// Whether the fingers are zooming: from getting past the slop until
    /// fewer than two of them are left. A third one landing or lifting on
    /// the way starts the slop over, but doesn't end the zooming.
    private(set) var isZooming = false
    private var change: Change?

    /// What the fingers did since this was last asked, nil if nothing.
    func takeChange() -> Change? {
        defer { change = nil }
        return change
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        fingers.formUnion(touches)
        hold()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let before = grip, let now = measure() else { return }
        grip = now

        // Added to what is not read yet, should two movements come before
        // the action is sent.
        var change = change ?? Change()
        change.translation.width += now.middle.x - before.middle.x
        change.translation.height += now.middle.y - before.middle.y
        if let restingSpread, abs(now.spread - restingSpread) > Self.zoomSlop {
            self.restingSpread = nil
            isZooming = true
        }
        // From here on rather than from where the fingers rested, so the
        // zoom sets off without a jump.
        if restingSpread == nil, before.spread > 0 {
            change.magnification *= now.spread / before.spread
        }
        self.change = change

        state = state == .possible ? .began : .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        lift(touches)
    }

    override func reset() {
        super.reset()
        fingers = []
        grip = nil
        restingSpread = nil
        isZooming = false
        change = nil
    }

    /// Takes the fingers as they are now as what the next movement is
    /// measured from. A finger landing or lifting shifts their middle and
    /// their spread without any of them moving, which must not move the
    /// photo.
    private func hold() {
        grip = measure()
        restingSpread = grip?.spread
    }

    private func lift(_ touches: Set<UITouch>) {
        fingers.subtract(touches)
        let stopsZooming = isZooming && fingers.count < 2
        if stopsZooming {
            isZooming = false
        }
        if fingers.isEmpty {
            state = state == .possible ? .failed : .ended
        } else {
            hold()
            // Sends the action for it now: the finger left may stay where
            // it is, and its next movement never come.
            if stopsZooming {
                state = .changed
            }
        }
    }

    private func measure() -> Grip? {
        guard !fingers.isEmpty else { return nil }
        let points = fingers.map { $0.location(in: view) }
        let count = CGFloat(points.count)
        let middle = CGPoint(
            x: points.reduce(0) { $0 + $1.x } / count,
            y: points.reduce(0) { $0 + $1.y } / count
        )
        let spread = points.reduce(0) { $0 + hypot($1.x - middle.x, $1.y - middle.y) } / count
        return Grip(middle: middle, spread: spread)
    }
}
