//
//  WatchStopwatchRecord.swift
//  touchtime
//
//  A stopwatch session finished on the Apple Watch, which it sends to the
//  iPhone app over WatchConnectivity for its Stopwatch records.
//

import Foundation

/// The time on the watch's stopwatch and its laps when it was reset there,
/// for the iPhone's Stopwatch records, as a reset on the iPhone files its
/// own.
struct WatchStopwatchRecord: Codable, Identifiable, Hashable {
    /// Made on the watch, so a session delivered twice is kept once.
    let id: UUID
    /// When the stopwatch was reset on the watch, ending the session, which
    /// can be a while before the iPhone hears of it.
    let recordedAt: Date
    /// The time on the stopwatch then.
    let totalSeconds: TimeInterval
    /// Each lap's time, in the order they were recorded.
    let laps: [TimeInterval]
}
