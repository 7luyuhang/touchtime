//
//  WatchTimerRun.swift
//  touchtimeWatch
//
//  The timer's run, kept in the App Group the app shares with its widget
//  extension, so the Smart Stack's button can pause and resume it as the
//  app's own buttons do, and the notification at its end, which both
//  replace.
//

import Foundation
import UserNotifications
import WidgetKit

/// The timer's run: counting down to an end, or paused with time left, out
/// of the time it was set to.
nonisolated struct WatchTimerRun: Codable, Equatable, Sendable {
    /// How long a run stays done once it's run down, unless dismissed sooner.
    static let doneDuration: TimeInterval = 60

    /// The time the timer was set to, in seconds.
    let duration: Int
    /// The end it counts down to; nil while paused.
    let endDate: Date?
    /// The time left while paused.
    let pausedRemaining: TimeInterval

    var isPaused: Bool { endDate == nil }

    /// When a run without pauses to the same end would have started, for the
    /// countdown's progress.
    var startDate: Date? {
        endDate?.addingTimeInterval(-TimeInterval(max(duration, 1)))
    }

    /// Paused at `date` while it counts down, resumed while paused, or over
    /// once it has run down, as the Smart Stack's button has it.
    func toggled(at date: Date) -> WatchTimerRun? {
        guard let endDate else {
            return WatchTimerRun(duration: duration, endDate: date.addingTimeInterval(pausedRemaining), pausedRemaining: 0)
        }
        guard endDate > date else { return nil }
        return WatchTimerRun(duration: duration, endDate: nil, pausedRemaining: endDate.timeIntervalSince(date))
    }
}

// MARK: - Storage

extension WatchTimerRun {
    /// The Smart Stack timer widget's kind, whose relevance follows the run.
    static let widgetKind = "TimerSmartStackWidget"

    private static let key = "timerRun"

    /// The run as the app or the Smart Stack's button last left it; nil
    /// while the timer isn't running or paused.
    static var saved: WatchTimerRun? {
        WatchWidgetStore.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WatchTimerRun.self, from: $0) }
    }

    /// Keeps `run`, or its absence, and has the Smart Stack show it while it
    /// runs or is paused, as it shows the system Timer's.
    static func save(_ run: WatchTimerRun?) {
        guard run != saved else { return }
        WatchWidgetStore.defaults.set(run.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
        WidgetCenter.shared.invalidateRelevance(ofKind: widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }
}

// MARK: - Notification

/// The notification at the timer's end, where the iPhone rings an alarm, as
/// AlarmKit isn't on the watch.
enum WatchTimerNotification {
    nonisolated static let identifier = "timer"

    /// Replaces the notification with one at `run`'s end, or none while it's
    /// paused or over. Asks for permission first, when `requesting`, as the
    /// iPhone asks for its alarm's on starting or resuming the timer, then
    /// leaves it be unless the run `isCurrent` still.
    static func replace(
        with run: WatchTimerRun?,
        requestingAuthorization requesting: Bool,
        isCurrent: () -> Bool = { true }
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let run, let endDate = run.endDate, endDate > .now,
              await isAuthorized(in: center, requesting: requesting),
              isCurrent() else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Timer")
        content.body = Duration.seconds(run.duration).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            // The interval must be positive, and the end can be only just ahead.
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(endDate.timeIntervalSinceNow, 1), repeats: false)
        )
        try? await center.add(request)
    }

    private static func isAuthorized(in center: UNUserNotificationCenter, requesting: Bool) async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined:
            guard requesting else { return false }
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .authorized, .provisional:
            return true
        case .denied:
            return false
        @unknown default:
            return false
        }
    }
}
