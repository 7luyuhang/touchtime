//
//  ClimbGesture.swift
//  touchtime
//
//  A finger that pulls the sky down over the water, or brings that back from under the
//  clouds.
//

import SwiftUI
import UIKit

struct ClimbGesture: UIGestureRecognizerRepresentable {
    let climb: Climb

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(climb: climb)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let coordinator = context.coordinator
        switch pan.state {
        case .began, .changed:
            guard coordinator.takesHold(with: pan), let screen = pan.view?.window?.bounds.size else { return }
            climb.pull(by: pan.translation(in: pan.view).y, on: screen)
        case .ended, .cancelled, .failed:
            guard coordinator.hasHold else { return }
            coordinator.hasHold = false
            climb.letGo(at: pan.state == .ended ? pan.velocity(in: pan.view).y : 0)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private let climb: Climb
        /// Whether the finger has taken hold of the sky since it came down.
        var hasHold = false
        /// When it was where its way is counted from.
        private var start = Date.distantPast

        /// How fast it has to go down the water to take hold of the sky, in points a second, and
        /// for how long. Drawn any slower through that, it only leaves a wake.
        private static let swipe = (speed: 300.0, time: 0.1)

        init(climb: Climb) {
            self.climb = climb
        }

        /// Only up or down the screen, and where there's somewhere to go that way. One that
        /// has taken up what floats on the water is there to carry that.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.y) >= abs(speed.x) && climb.turns(by: speed.y) && !climb.lens.isItemHeld
        }

        /// Has the finger take hold of the sky, at once unless it's on the water. Tells whether
        /// it has that by now.
        func takesHold(with pan: UIPanGestureRecognizer) -> Bool {
            if hasHold { return true }
            let way = pan.translation(in: pan.view), seconds = Date().timeIntervalSince(start)
            if isOnWater(pan), way.y < max(abs(way.x), Self.swipe.speed * max(seconds, Self.swipe.time)) {
                if seconds > Self.swipe.time {
                    start = Date()
                    pan.setTranslation(.zero, in: pan.view)
                }
                return false
            }
            hasHold = true
            climb.take()
            return true
        }

        /// Whether the finger is on the water, and that can be touched.
        private func isOnWater(_ pan: UIPanGestureRecognizer) -> Bool {
            guard let window = pan.view?.window, !climb.lens.isMoving, !climb.lens.isAway else { return false }
            return pan.location(in: window).y > window.bounds.midY
        }

        /// What else there is to do to the water goes on.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
