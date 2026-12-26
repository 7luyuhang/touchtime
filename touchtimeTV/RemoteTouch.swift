//
//  RemoteTouch.swift
//  touchtimeTV
//
//  The Siri Remote in Focus Time. Its clickpad stands for the water: a finger
//  on it touches the water where it would on an iPhone. A press in the middle of
//  it brings up the controls.
//

import Combine
import GameController
import SwiftUI

/// What a touch on the water comes in as. SwiftUI's own is for screens that are
/// touched, and tvOS goes without it.
nonisolated struct SpatialEventCollection: Sequence {
    struct Event: Identifiable {
        typealias ID = Int

        enum Phase {
            case active
            case ended
            case cancelled
        }

        let id: ID
        let phase: Phase
        let location: CGPoint
    }

    let events: [Event]

    func makeIterator() -> IndexingIterator<[Event]> {
        events.makeIterator()
    }
}

/// The finger on the remote's clickpad.
final class RemoteTouch {
    static let shared = RemoteTouch()

    /// Where the finger is, as shares of the pad's size, across and down. Nil
    /// once it's lifted.
    let place = PassthroughSubject<CGPoint?, Never>()
    /// Whether it's the water's to have, rather than what's up over that.
    var isOnWater = true {
        didSet {
            if !isOnWater { lift() }
        }
    }

    private var isDown = false
    private var observer: (any NSObjectProtocol)?

    private init() {
        GCController.controllers().forEach(connect)
        observer = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect, object: nil, queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            MainActor.assumeIsolated { self?.connect(controller) }
        }
    }

    private func connect(_ controller: GCController) {
        // A game controller has a pad like that as well, but it isn't touched
        guard controller.extendedGamepad == nil, let remote = controller.microGamepad else { return }
        // Where the finger is on the pad, not how far it has gone on it
        remote.reportsAbsoluteDpadValues = true
        remote.dpad.valueChangedHandler = { [weak self] _, x, y in
            MainActor.assumeIsolated { self?.move(toX: x, y: y) }
        }
    }

    /// The pad goes from -1 to 1 either way, and up. It's at exactly 0 both ways
    /// with no finger on it.
    private func move(toX x: Float, y: Float) {
        guard isOnWater, x != 0 || y != 0 else { return lift() }
        touch(at: CGPoint(x: Double(1 + x) / 2, y: Double(1 - y) / 2))
    }

    func touch(at point: CGPoint) {
        isDown = true
        place.send(point)
    }

    func lift() {
        guard isDown else { return }
        isDown = false
        place.send(nil)
    }
}

/// Takes a press on the clickpad while nothing else is up to have the focus. The
/// remote's other buttons go on to the views around it.
struct RemotePresses: UIViewRepresentable {
    /// Whether it has the focus, and keeps it.
    let isActive: Bool
    /// What VoiceOver reads out for it.
    let label: () -> String
    let onSelect: () -> Void

    func makeUIView(context: Context) -> PressView {
        PressView(presses: self)
    }

    func updateUIView(_ view: PressView, context: Context) {
        let wasActive = view.presses.isActive
        view.presses = self
        if wasActive != isActive {
            view.setNeedsFocusUpdate()
        }
    }

    final class PressView: UIView {
        var presses: RemotePresses

        init(presses: RemotePresses) {
            self.presses = presses
            super.init(frame: .zero)
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var canBecomeFocused: Bool { presses.isActive }

        override var isAccessibilityElement: Bool {
            get { presses.isActive }
            set { }
        }

        override var accessibilityLabel: String? {
            get { presses.label() }
            set { }
        }

        /// A swipe is for the water. It would take the focus off to a button
        /// otherwise. An alert can still have it: nothing's swiped for that.
        override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
            let isSwipe = !context.focusHeading.isEmpty
            return !(presses.isActive && isSwipe && context.previouslyFocusedView === self)
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let others = presses.filter { $0.type != .select }
            if others.count < presses.count {
                self.presses.onSelect()
            }
            if !others.isEmpty {
                super.pressesBegan(others, with: event)
            }
        }
    }
}
