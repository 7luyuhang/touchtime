//
//  WatchSyncManager.swift
//  touchtime
//
//  Sends the saved cities and collections, the date style, the first day of
//  the week, the temperature, wind speed and pressure units, the countdowns
//  and the unit they count in, and the recent timers to the Apple Watch app,
//  and puts the timers started there in Recents, and takes those removed
//  there out, and files the stopwatch sessions reset there with the
//  Stopwatch records.
//

import Foundation
import UIKit
import WatchConnectivity

/// Keeps the Apple Watch app's cities, countdowns and recent timers in step
/// with the iPhone's. The latest of them travel as the WatchConnectivity
/// application context, which the watch receives even when its app isn't
/// running. The timers started on the watch, and the stopwatch sessions
/// reset there, come back as user info, each queued there until it's
/// delivered.
final class WatchSyncManager: NSObject, WCSessionDelegate {
    static let shared = WatchSyncManager()

    /// How many pixels the thumbnail behind a countdown's row keeps of its
    /// cover photo, on the longer side. Blurred over the row, those few
    /// pixels look just like the whole photo, and they keep the application
    /// context small.
    private static let photoThumbnailSide: CGFloat = 24
    /// How many pixels across the cover photo is for a countdown's details,
    /// and its JPEG quality, from the sharpest: as many pixels as the square
    /// a tap grows it into takes on the largest watch. To send less of it,
    /// the quality drops first, which costs it less detail than as much
    /// smaller a photo would, until the JPEG's blocks would start to show.
    private static let coverPhotoSteps: [(side: CGFloat, quality: CGFloat)] = [
        (360, 0.7), (360, 0.55), (360, 0.4), (288, 0.4), (224, 0.4), (176, 0.4), (128, 0.4), (96, 0.4)
    ]

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    /// Sends `clocks`, or the saved cities when nil, the saved collections
    /// and countdowns, and the recent timers.
    func sync(clocks: [WorldClock]? = nil) {
        guard let session,
              session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else { return }

        let cities = (clocks ?? Self.savedClocks()).map { WatchCity($0) }
        let collections = CollectionsStore.load().map {
            WatchCollection(id: $0.id, name: $0.name, cities: $0.cities.map { WatchCity($0) })
        }
        let recentTimers = RecentTimerStore.load().map {
            WatchRecentTimer(id: $0.id, name: $0.name, durationSeconds: $0.durationSeconds)
        }
        guard let citiesData = try? JSONEncoder().encode(cities),
              let collectionsData = try? JSONEncoder().encode(collections),
              let recentTimersData = try? JSONEncoder().encode(recentTimers) else { return }
        let countdowns = CountdownSortOrder.saved.sorted(Self.savedCountdowns())

        var context: [String: Any] = [
            WatchSyncKeys.cities: citiesData,
            WatchSyncKeys.collections: collectionsData,
            WatchSyncKeys.dateStyle: UserDefaults.standard.string(forKey: "dateStyle") ?? "Relative",
            WatchSyncKeys.firstWeekday: UserDefaults.standard.object(forKey: SharedWidgetStore.firstWeekdayKey) as? Int
                ?? SharedWidgetStore.defaultFirstWeekday,
            WatchSyncKeys.useCelsius: UserDefaults.standard.object(forKey: "useCelsius") as? Bool ?? true,
            WatchSyncKeys.windSpeedUnit: UserDefaults.standard.string(forKey: WindSpeedUnit.storageKey)
                ?? WindSpeedUnit.kilometersPerHour.rawValue,
            WatchSyncKeys.pressureUnit: UserDefaults.standard.string(forKey: PressureUnit.storageKey)
                ?? PressureUnit.millibars.rawValue,
            WatchSyncKeys.countdownUnit: CountdownUnit(
                showYears: UserDefaults.standard.bool(forKey: "countdownShowYears"),
                showMonths: UserDefaults.standard.bool(forKey: "countdownShowMonths")
            ).rawValue,
            WatchSyncKeys.recentTimers: recentTimersData
        ]
        // The photos are most of it. The covers share what the rest leaves of
        // the 256 KB WatchConnectivity takes, with 2.5 KB set aside for each
        // countdown's thumbnail and text. If it's still too much, they get
        // half of that, then go, then the thumbnails too, so the countdowns
        // and everything else still get to the watch.
        let coversSize = 250_000 - citiesData.count - collectionsData.count - recentTimersData.count
            - countdowns.count * 2_500
        for photos in [PhotoDetail.covers(size: coversSize), .covers(size: coversSize / 2), .thumbnails, .none] {
            context[WatchSyncKeys.countdowns] = Self.encoded(countdowns, photos: photos)
            do {
                try session.updateApplicationContext(context)
                return
            } catch WCError.payloadTooLarge {
                continue
            } catch {
                return
            }
        }
    }

    /// How much of the countdowns' cover photos goes to the watch.
    private enum PhotoDetail: Equatable {
        /// The covers for the details, sharing this many bytes, and the
        /// thumbnails behind the rows.
        case covers(size: Int)
        /// Only the thumbnails.
        case thumbnails
        /// Neither.
        case none
    }

    /// The saved cities, or the defaults the app starts with before it has
    /// saved any.
    private static func savedClocks() -> [WorldClock] {
        guard let data = UserDefaults.standard.data(forKey: SharedWidgetStore.worldClocksKey),
              let clocks = try? JSONDecoder().decode([WorldClock].self, from: data) else {
            return WorldClockData.defaultClocks
        }
        return clocks
    }

    /// The saved countdowns, or none before the app has saved any.
    private static func savedCountdowns() -> [CountdownItem] {
        guard let data = UserDefaults.standard.data(forKey: SharedWidgetStore.countdownsKey),
              let countdowns = try? JSONDecoder().decode([CountdownItem].self, from: data) else {
            return []
        }
        return countdowns
    }

    /// `countdowns` as the watch shows them, JSON-encoded, with as much of
    /// their cover photos as `photos` allows. Without any, those with a
    /// cover photo go without a background.
    private static func encoded(_ countdowns: [CountdownItem], photos: PhotoDetail) -> Data? {
        var sizeLeft = 0
        if case .covers(let size) = photos {
            // They take a third more in JSON, as base64
            sizeLeft = size * 3 / 4
        }
        var coversLeft = countdowns.count { $0.photoData != nil }

        let watchCountdowns = countdowns.map { item in
            var coverPhoto: Data?
            if item.photoData != nil {
                // An even share each, and what one doesn't need of its own
                // goes to those after it
                coverPhoto = Self.coverPhoto(of: item, within: sizeLeft / coversLeft)
                sizeLeft -= coverPhoto?.count ?? 0
                coversLeft -= 1
            }
            return WatchCountdown(
                id: item.id,
                title: item.title,
                targetDate: item.targetDate,
                repeatFrequency: item.repeatFrequency,
                pausedAt: item.pausedAt,
                emoji: item.emoji,
                coverPhoto: coverPhoto,
                background: background(of: item, withPhoto: photos != .none)
            )
        }
        return try? JSONEncoder().encode(watchCountdowns)
    }

    /// `item`'s cover photo as framed in its badge, as the sharpest JPEG
    /// that fits in `size` bytes, or nil without one. A photo that isn't
    /// framed is cut to the square in its middle, which is all the watch
    /// shows of it.
    private static func coverPhoto(of item: CountdownItem, within size: Int) -> Data? {
        guard size > 0,
              let photoData = item.photoData,
              let photo = CountdownPreviewCard.cachedImage(from: photoData, crop: item.photoCrop) else { return nil }
        // Shrunk from the whole photo only once, which takes much longer
        // than encoding it
        let side = min(coverPhotoSteps[0].side, photo.size.width, photo.size.height)
        let square = shrunk(photo, toFill: CGSize(width: side, height: side))
        for step in coverPhotoSteps {
            let cover = step.side < side
                ? shrunk(square, toFill: CGSize(width: step.side, height: step.side))
                : square
            if let data = cover.jpegData(compressionQuality: step.quality), data.count <= size {
                return data
            }
        }
        return nil
    }

    /// What fills `item`'s card, as on the iPhone: its photo blurred, or
    /// its emoji's colour without one.
    private static func background(of item: CountdownItem, withPhoto: Bool) -> WatchCountdown.Background? {
        if let photoData = item.photoData {
            guard withPhoto else { return nil }
            if let photo = CountdownPreviewCard.cachedImage(from: photoData, crop: item.photoCrop),
               let thumbnail = thumbnail(of: photo) {
                return .photo(thumbnail)
            }
        }
        guard let emoji = item.emoji, let color = EmojiDominantColor.cached(for: emoji) else { return nil }
        return .color(hue: color.hue, saturation: color.saturation, brightness: color.brightness)
    }

    /// All of `photo`, as the thumbnail behind its row.
    private static func thumbnail(of photo: UIImage) -> Data? {
        let scale = min(1, photoThumbnailSide / max(photo.size.width, photo.size.height))
        let size = CGSize(
            width: max(1, (photo.size.width * scale).rounded()),
            height: max(1, (photo.size.height * scale).rounded())
        )
        return shrunk(photo, toFill: size).jpegData(compressionQuality: 0.7)
    }

    /// As much of the middle of `photo` as fills `size`, in pixels.
    private static func shrunk(_ photo: UIImage, toFill size: CGSize) -> UIImage {
        let scale = max(size.width / photo.size.width, size.height / photo.size.height)
        let photoSize = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            photo.draw(in: CGRect(
                x: (size.width - photoSize.width) / 2,
                y: (size.height - photoSize.height) / 2,
                width: photoSize.width,
                height: photoSize.height
            ))
        }
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in
            self.sync()
        }
    }

    // The watch app was just installed, or the user paired another watch
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.sync()
        }
    }

    // A timer started on the watch from its pickers, or removed from Recents
    // there, one or all of them, or a stopwatch reset there. Remembering or
    // removing timers sends Recents back with the change.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let startedTimerData = userInfo[WatchSyncKeys.startedTimer] as? Data
        let removedTimerData = userInfo[WatchSyncKeys.removedTimer] as? Data
        let removedAllTimersData = userInfo[WatchSyncKeys.removedAllTimers] as? Data
        let finishedStopwatchData = userInfo[WatchSyncKeys.finishedStopwatch] as? Data
        Task { @MainActor in
            let decoder = JSONDecoder()
            if let record = finishedStopwatchData.flatMap({ try? decoder.decode(WatchStopwatchRecord.self, from: $0) }) {
                StopwatchRecordStore.remember(StopwatchRecord(record))
                NotificationCenter.default.post(name: .stopwatchRecordsDidChange, object: nil)
                return
            }
            if let timer = startedTimerData.flatMap({ try? decoder.decode(WatchRecentTimer.self, from: $0) }) {
                RecentTimerStore.remember(durationSeconds: timer.durationSeconds, name: timer.name)
            } else if let timer = removedTimerData.flatMap({ try? decoder.decode(WatchRecentTimer.self, from: $0) }) {
                RecentTimerStore.removeMatching([timer])
            } else if let timers = removedAllTimersData.flatMap({ try? decoder.decode([WatchRecentTimer].self, from: $0) }) {
                RecentTimerStore.removeMatching(timers)
            } else {
                return
            }
            NotificationCenter.default.post(name: .recentTimersDidChange, object: nil)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Switching to another watch deactivates the session; activating
        // again connects to the new one
        session.activate()
    }
}
