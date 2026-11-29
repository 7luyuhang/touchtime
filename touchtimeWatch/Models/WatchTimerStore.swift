//
//  WatchTimerStore.swift
//  touchtimeWatch
//
//  The timer, run as the iPhone app's is: for up to 59:59, counting down to
//  an end kept in the App Group, so it runs on with the app closed and the
//  Smart Stack's button can pause and resume it, and ending with a
//  notification where the iPhone rings an alarm, as AlarmKit isn't on the
//  watch.
//

import Foundation
import Observation
import UserNotifications

/// The time the timer is set to, and its run: counting down to an end,
/// paused with time left, or none.
@Observable
final class WatchTimerStore: NSObject, UNUserNotificationCenterDelegate {
    /// As on iPhone, the timer runs for at most 59:59.
    static let maxSeconds = 59 * 60 + 59
    /// How long the timer stays done once it's run down, unless dismissed
    /// sooner, before going back to the time it's set to by itself.
    nonisolated static let doneDuration = WatchTimerRun.doneDuration

    enum Phase: Equatable {
        /// Set, but not started, cancelled, or run down and dismissed.
        case idle
        case running(endDate: Date)
        case paused(remaining: TimeInterval)
        /// Run down to zero, until dismissed, or by itself after
        /// `doneDuration`.
        case done
    }

    private enum Key {
        static let duration = "timerDuration"
        /// Where a version from before the run was kept in the App Group
        /// kept it.
        static let legacyEndDate = "timerEndDate"
        static let legacyPausedRemaining = "timerPausedRemaining"
    }

    /// The time the timer is set to, in seconds, which the pickers show
    /// between runs.
    var duration: Int {
        didSet { UserDefaults.standard.set(duration, forKey: Key.duration) }
    }

    /// The last run, as it was left: one counting down still, once its end
    /// has passed, is over.
    private var phase: Phase {
        didSet { save() }
    }

    /// The notification's replacement under way, which the next one waits
    /// for, so a pause can't take it away before the run's is in.
    private var notificationRefresh: Task<Void, Never>?

    override init() {
        let defaults = UserDefaults.standard
        // Two minutes, as on iPhone until a timer is first set
        duration = min(max(defaults.object(forKey: Key.duration) as? Int ?? 2 * 60, 0), Self.maxSeconds)
        if let run = WatchTimerRun.saved {
            phase = Self.phase(of: run)
        } else if defaults.double(forKey: Key.legacyEndDate) > 0 {
            phase = .running(endDate: Date(timeIntervalSince1970: defaults.double(forKey: Key.legacyEndDate)))
        } else if defaults.double(forKey: Key.legacyPausedRemaining) > 0 {
            phase = .paused(remaining: defaults.double(forKey: Key.legacyPausedRemaining))
        } else {
            phase = .idle
        }
        super.init()

        // Moves a run a previous version kept over to the App Group
        save()
        UNUserNotificationCenter.current().delegate = self
        refreshNotification(requestingAuthorization: false)
    }

    /// The end of the last run, even once it's passed, while it counts down.
    var endDate: Date? {
        if case .running(let endDate) = phase { endDate } else { nil }
    }

    /// The run at `date`: done once its end has passed, for `doneDuration`,
    /// then idle.
    func phase(at date: Date) -> Phase {
        if case .running(let endDate) = phase, endDate <= date {
            return date < endDate.addingTimeInterval(Self.doneDuration) ? .done : .idle
        }
        return phase
    }

    /// Counted down to zero, and neither dismissed nor started again since.
    func isFinished(at date: Date) -> Bool {
        if case .running(let endDate) = phase { endDate <= date } else { false }
    }

    /// Whole seconds left at `date`, rounded up as on iPhone, so the last
    /// second shows as 00:01 rather than 00:00.
    func remainingSeconds(at date: Date) -> Int {
        Int(remaining(at: date).rounded(.up))
    }

    /// The time left at `date`, to the fraction of a second.
    func remaining(at date: Date) -> TimeInterval {
        switch phase(at: date) {
        case .idle, .done:
            0
        case .running(let endDate):
            endDate.timeIntervalSince(date)
        case .paused(let remaining):
            remaining
        }
    }

    func start() {
        guard duration > 0 else { return }
        phase = .running(endDate: .now.addingTimeInterval(TimeInterval(duration)))
        refreshNotification(requestingAuthorization: true)
    }

    /// Sets the timer to `seconds`, kept within its range as the iPhone
    /// keeps a recent timer's, and starts it.
    func start(seconds: Int) {
        duration = min(max(seconds, 1), Self.maxSeconds)
        start()
    }

    func pause() {
        let now = Date.now
        guard case .running(let endDate) = phase(at: now) else { return }
        phase = .paused(remaining: endDate.timeIntervalSince(now))
        refreshNotification(requestingAuthorization: false)
    }

    func resume() {
        guard case .paused(let remaining) = phase else { return }
        phase = .running(endDate: .now.addingTimeInterval(remaining))
        refreshNotification(requestingAuthorization: true)
    }

    /// Back to the time it's set to.
    func cancel() {
        phase = .idle
        refreshNotification(requestingAuthorization: false)
    }

    /// Takes up the run as the Smart Stack's button left it, paused, resumed
    /// or dismissed while the app was away.
    func reload() {
        // A closure, unlike the bare method, stays on the main actor
        let savedPhase = WatchTimerRun.saved.map { Self.phase(of: $0) } ?? .idle
        guard savedPhase != phase else { return }
        phase = savedPhase
        refreshNotification(requestingAuthorization: false)
    }

    private static func phase(of run: WatchTimerRun) -> Phase {
        if let endDate = run.endDate {
            .running(endDate: endDate)
        } else if run.pausedRemaining > 0 {
            .paused(remaining: run.pausedRemaining)
        } else {
            .idle
        }
    }

    /// `phase` as the App Group keeps it, nil while there's no run.
    private func run(of phase: Phase) -> WatchTimerRun? {
        switch phase {
        case .running(let endDate):
            WatchTimerRun(duration: duration, endDate: endDate, pausedRemaining: 0)
        case .paused(let remaining):
            WatchTimerRun(duration: duration, endDate: nil, pausedRemaining: remaining)
        case .idle, .done:
            nil
        }
    }

    /// Keeps the run in the App Group, for the Smart Stack, and drops the
    /// one a previous version kept in the app's own defaults.
    private func save() {
        WatchTimerRun.save(run(of: phase))
        UserDefaults.standard.removeObject(forKey: Key.legacyEndDate)
        UserDefaults.standard.removeObject(forKey: Key.legacyPausedRemaining)
    }

    /// Replaces the notification with one at the run's end, or none while
    /// it's paused or over. Asks for permission first, when `requesting`, as
    /// the iPhone asks for its alarm's on starting or resuming the timer.
    private func refreshNotification(requestingAuthorization: Bool) {
        let previousRefresh = notificationRefresh
        notificationRefresh = Task {
            await previousRefresh?.value

            let currentPhase = phase(at: .now)
            await WatchTimerNotification.replace(
                with: run(of: currentPhase),
                requestingAuthorization: requestingAuthorization,
                // Still the same run, after the wait for permission
                isCurrent: { phase(at: .now) == currentPhase }
            )
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// The timer's end shows with the app open too, as the iPhone's alarm
    /// rings over its app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        notification.request.identifier == WatchTimerNotification.identifier ? [.banner, .sound, .list] : []
    }
}
