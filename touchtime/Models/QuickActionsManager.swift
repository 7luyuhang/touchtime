//
//  QuickActionsManager.swift
//  touchtime
//
//  Created by yuhang on 10/08/2026.
//

import SwiftUI
import Combine
import UIKit

/// Quick-action destinations, reached from the Home Screen icon menu,
/// the Spotlight App Shortcuts (see AppShortcuts.swift), or the Camera
/// Control (see OpenCameraIntent.swift).
enum QuickAction: String {
    case setAlarm = "com.time.touchtime.setAlarm"
    case setTimer = "com.time.touchtime.setTimer"
    case countdown = "com.time.touchtime.countdown"
    case camera = "com.time.touchtime.camera"

    init?(shortcutItem: UIApplicationShortcutItem) {
        self.init(rawValue: shortcutItem.type)
    }
}

extension Notification.Name {
    /// Posted by ContentView after routing a quick action; HomeView opens the matching sheet.
    static let quickActionSetAlarm = Notification.Name("QuickActionSetAlarm")
    static let quickActionSetTimer = Notification.Name("QuickActionSetTimer")
    static let quickActionCountdown = Notification.Name("QuickActionCountdown")
}

/// Bridges Home Screen quick actions from UIKit into the SwiftUI hierarchy.
final class QuickActionsManager: ObservableObject {
    static let shared = QuickActionsManager()

    /// Set when the app is launched or resumed via a quick action,
    /// consumed by ContentView once the tab bar is on screen.
    @Published var pendingAction: QuickAction?

    private init() {}
}

/// Captures the quick action when the app is cold-launched from the icon menu,
/// and installs the scene delegate that receives them while running.
final class QuickActionsAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let shortcutItem = options.shortcutItem,
           let action = QuickAction(shortcutItem: shortcutItem) {
            QuickActionsManager.shared.pendingAction = action
        }

        let configuration = UISceneConfiguration(
            name: connectingSceneSession.configuration.name,
            sessionRole: connectingSceneSession.role
        )
        configuration.delegateClass = QuickActionsSceneDelegate.self
        return configuration
    }

    /// Before iOS 27 it's the app delegate that's asked, not the scene's.
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        QuickActionsSceneDelegate.supportedInterfaceOrientations
    }
}

/// Receives the quick action when the app is already running in the background,
/// and says which ways up the window can be.
final class QuickActionsSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Whether the window turns to landscape with the iPhone, or stays in
    /// portrait. On the iPhone Duo's inner display it turns either way.
    static var turnsToLandscape = false {
        didSet {
            guard turnsToLandscape != oldValue else { return }
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }

    static var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        turnsToLandscape ? .allButUpsideDown : .portrait
    }

    @available(iOS 27.0, *)
    func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask {
        Self.supportedInterfaceOrientations
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard let action = QuickAction(shortcutItem: shortcutItem) else {
            completionHandler(false)
            return
        }
        QuickActionsManager.shared.pendingAction = action
        completionHandler(true)
    }
}
