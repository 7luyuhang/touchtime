//
//  StopwatchRecordStore.swift
//  touchtime
//
//  Storage for finished stopwatch sessions.
//

import Foundation

/// A finished stopwatch session: the time on the stopwatch and its laps at
/// the moment it was reset, here or on the Apple Watch. Listed in the
/// Stopwatch sheet.
struct StopwatchRecord: Identifiable, Codable, Equatable {
    let id: UUID
    /// When the stopwatch was reset, ending the session.
    let recordedAt: Date
    /// Total time on the stopwatch when it was reset.
    let totalSeconds: TimeInterval
    /// Duration of each completed lap, in recorded order.
    let laps: [TimeInterval]
}

/// Persists finished stopwatch sessions in UserDefaults, newest first.
enum StopwatchRecordStore {
    private static let storageKey = "stopwatchRecords"
    private static let maxCount = 100

    static func load() -> [StopwatchRecord] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let records = try? JSONDecoder().decode([StopwatchRecord].self, from: data) else {
            return []
        }
        return records.sorted { $0.recordedAt > $1.recordedAt }
    }

    static func save(_ records: [StopwatchRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    /// Keeps the session that is being reset at the front of the list,
    /// capping the history size. A stopwatch that never ran leaves nothing
    /// behind. Returns the updated list.
    @discardableResult
    static func remember(totalSeconds: TimeInterval, laps: [TimeInterval], at date: Date = Date()) -> [StopwatchRecord] {
        remember(StopwatchRecord(id: UUID(), recordedAt: date, totalSeconds: totalSeconds, laps: laps))
    }

    /// Files `record` among the others by when it was reset, which for one
    /// from the Apple Watch can be a while before it gets here, capping the
    /// history size with the oldest going first. A stopwatch that never ran
    /// leaves nothing behind, and a session delivered twice is kept once.
    /// Returns the updated list.
    @discardableResult
    static func remember(_ record: StopwatchRecord) -> [StopwatchRecord] {
        var records = load()
        guard record.totalSeconds > 0 || !record.laps.isEmpty,
              !records.contains(where: { $0.id == record.id }) else { return records }

        records.append(record)
        records.sort { $0.recordedAt > $1.recordedAt }
        if records.count > maxCount {
            records = Array(records.prefix(maxCount))
        }
        save(records)
        return records
    }
}

extension StopwatchRecord {
    /// A session reset on the Apple Watch, as it sent it.
    init(_ record: WatchStopwatchRecord) {
        self.init(id: record.id, recordedAt: record.recordedAt, totalSeconds: record.totalSeconds, laps: record.laps)
    }
}

extension Notification.Name {
    /// Posted when a session reset on the Apple Watch joins the records, so
    /// an open Stopwatch sheet shows it, and doesn't save over it.
    static let stopwatchRecordsDidChange = Notification.Name("StopwatchRecordsDidChange")
}
