//
//  CoveredMainScreen.swift
//  touchtime
//

import Combine
import SwiftUI

extension View {
    /// For a full-screen cover: from when it first turns until it closes, the
    /// main screen under it is out of the window.
    ///
    /// The system keeps the main screen there, though nothing shows of it, and
    /// whenever the iPhone is turned, folded or opened flat it's laid out again
    /// along with the cover. On the open iPhone Duo, where it has two panes, that
    /// can take longer than the system waits for an app. It then turns the last
    /// picture of the cover instead, stretched and squashed into the new shape.
    func turnsWithoutMainScreen() -> some View {
        background {
            CoveredMainScreen()
        }
    }
}

private struct CoveredMainScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        /// Whether the main screen can do without the window: not yet while the
        /// cover comes in, and no longer once it closes.
        private var isCovering = false
        /// What's out of the window, and what it was in.
        private var takenOut: [(screen: UIView, parent: UIView)] = []
        private var quickActions: AnyCancellable?

        override func viewDidLoad() {
            super.viewDidLoad()
            // What they open comes from the main screen, in place of the cover.
            // Out of the window, it wouldn't come until the next turn
            quickActions = QuickActionsManager.shared.$pendingAction.sink { [weak self] action in
                if action != nil {
                    self?.putBack()
                }
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            isCovering = true
        }

        override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            guard isCovering, takenOut.isEmpty, presentingViewController != nil else { return }
            // To the main screen it's as if another tab had been selected. What
            // can be in between stays, Earth and a city's details: that's laid
            // out quickly, and would come back with the time it left at
            for child in view.window?.rootViewController?.children ?? [] {
                guard let screen = child.viewIfLoaded, let parent = screen.superview else { continue }
                screen.removeFromSuperview()
                takenOut.append((screen, parent))
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            putBack()
        }

        private func putBack() {
            isCovering = false
            for (screen, parent) in takenOut {
                parent.addSubview(screen)
                // It may have left in another shape, and shows from here on
                parent.layoutIfNeeded()
            }
            takenOut = []
        }
    }
}
