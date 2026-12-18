//
//  CountdownItem.swift
//  touchtime
//
//  The countdown model, shared with the widget extension so the Countdown
//  widget can decode the app's saved countdowns from the App Group, and
//  with the Apple Watch app, which rolls repeating countdowns forward the
//  same way.
//

import Foundation

/// A countdown towards a future date, shown in the countdown grid.
struct CountdownItem: Identifiable, Codable, Equatable {
    /// How the countdown rolls forward once its target date has passed.
    ///
    /// The presets are the Repeat menu's standard choices; `custom` covers
    /// every other cadence ("every 2 weeks", "every 18 months"). Build
    /// custom values through `every(_:_:)`, which folds an interval of 1
    /// back into the matching preset so each cadence has one representation.
    enum RepeatFrequency: RawRepresentable, Hashable, Codable {
        /// The calendar unit a custom interval is counted in.
        enum Unit: String, CaseIterable {
            case week
            case month
            case year

            var component: Calendar.Component {
                switch self {
                case .week: .weekOfYear
                case .month: .month
                case .year: .year
                }
            }

            /// The preset that repeats every single one of this unit.
            var preset: RepeatFrequency {
                switch self {
                case .week: .weekly
                case .month: .monthly
                case .year: .annually
                }
            }
        }

        case never
        case weekly
        case monthly
        case annually
        case custom(interval: Int, unit: Unit)

        /// The choices listed directly in the Repeat menu, ahead of Custom.
        static let presets: [RepeatFrequency] = [.never, .weekly, .monthly, .annually]

        /// Repeats every `interval` units, normalised so that "every 1 week"
        /// is `.weekly` rather than a custom value.
        static func every(_ interval: Int, _ unit: Unit) -> RepeatFrequency {
            interval > 1 ? .custom(interval: interval, unit: unit) : unit.preset
        }

        /// How far apart occurrences are; nil when the countdown never repeats.
        var period: (count: Int, unit: Unit)? {
            switch self {
            case .never: nil
            case .weekly: (1, .week)
            case .monthly: (1, .month)
            case .annually: (1, .year)
            case .custom(let interval, let unit): (interval, unit)
            }
        }

        var isCustom: Bool {
            if case .custom = self { return true }
            return false
        }

        var displayName: String {
            switch self {
            case .never: String(localized: "Never")
            case .weekly: String(localized: "Weekly")
            case .monthly: String(localized: "Monthly")
            case .annually: String(localized: "Annually")
            case .custom(let interval, let unit):
                switch unit {
                case .week: String(format: String(localized: "Every %d Weeks"), interval)
                case .month: String(format: String(localized: "Every %d Months"), interval)
                case .year: String(format: String(localized: "Every %d Years"), interval)
                }
            }
        }

        // MARK: Persistence

        // Stored as a string: the presets keep their original raw values so
        // existing saves still decode, and custom values ("custom:2:week")
        // read as .never in app versions that predate them (see the
        // CountdownItem decoder) instead of breaking the whole store.

        init?(rawValue: String) {
            switch rawValue {
            case "never": self = .never
            case "weekly": self = .weekly
            case "monthly": self = .monthly
            case "annually": self = .annually
            default:
                let parts = rawValue.split(separator: ":")
                guard parts.count == 3, parts[0] == "custom",
                      let interval = Int(parts[1]), interval >= 1,
                      let unit = Unit(rawValue: String(parts[2])) else { return nil }
                self = .every(interval, unit)
            }
        }

        var rawValue: String {
            switch self {
            case .never: "never"
            case .weekly: "weekly"
            case .monthly: "monthly"
            case .annually: "annually"
            case .custom(let interval, let unit): "custom:\(interval):\(unit.rawValue)"
            }
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let rawValue = try container.decode(String.self)
            guard let frequency = RepeatFrequency(rawValue: rawValue) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown repeat frequency \(rawValue)")
            }
            self = frequency
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    /// How a reminder is delivered: as a local notification, or as an
    /// alarm scheduled with AlarmKit like the ones in the Alarms sheet.
    enum ReminderKind: String, Codable, CaseIterable {
        case notification
        case alarm

        var displayName: String {
            switch self {
            case .notification: String(localized: "Notification")
            case .alarm: String(localized: "Alarm")
            }
        }
    }

    /// The one contact linked to a countdown: a snapshot of what the
    /// system contact picker handed over, so showing it again later needs
    /// no Contacts permission either.
    struct LinkedContact: Codable, Hashable {
        /// `CNContact.identifier`, the contact's stable id in the address book.
        let identifier: String
        /// The name as Contacts shows it (the company for a business card);
        /// empty when the contact has neither.
        var name: String
        /// Monogram for the avatar when the contact has no photo.
        var initials: String
        /// The number the Message and Call buttons use: the mobile one when
        /// the contact has it, otherwise the first. Nil without a number.
        var phoneNumber: String?
        /// The contact's photo as a small thumbnail, when there is one.
        var thumbnailImageData: Data?
    }

    let id: UUID
    var title: String
    var targetDate: Date
    let createdAt: Date
    var isPinned: Bool
    var repeatFrequency: RepeatFrequency
    /// Cover emoji; every countdown created in the editor has one.
    var emoji: String?
    /// Downsampled JPEG shown in the centre badge, with a blurred version
    /// as the card background. Shown instead of `emoji` when set; the
    /// emoji stays stored so removing the photo brings it back.
    var photoData: Data?
    /// How the photo is framed in the badge (see `PhotoCrop`); nil shows
    /// it centred. The photo itself stays as picked so the framing can be
    /// changed again.
    var photoCrop: PhotoCrop?
    /// Reminder on the day of the event at this time of day; only the
    /// hour and minute are meaningful, read in
    /// `reminderStorageTimeZone(for: reminderCity)`. Nil when the
    /// reminder is off.
    var reminderTime: Date?
    /// The city whose clock the reminder time is set on, picked from
    /// Home's cities (a friend abroad, say); nil for local time. The
    /// reminder then goes off at that time there, on the reminder day's
    /// date, which can be the day before or after here.
    var reminderCity: WorldClock?
    /// How many days before the event day the reminder fires; 0 means on
    /// the day of the event.
    var reminderLeadDays: Int
    /// Whether the reminder arrives as a notification or as an alarm.
    var reminderKind: ReminderKind
    /// The single contact linked to this countdown, for texting or calling
    /// them from the editor. Nil when none is linked.
    var contact: LinkedContact?
    /// Message written ahead of time for the linked contact; the editor's
    /// Message button opens Messages with it already typed. Nil when none
    /// is written (or no contact is linked).
    var scheduledMessage: String?
    /// When counting was paused: a countdown that has happened stops
    /// counting up and keeps the day count it had on that day. Nil while
    /// it counts. Only a one-off countdown already past that day can be
    /// paused; the editor drops a pause that no longer holds when it saves.
    var pausedAt: Date?

    init(id: UUID, title: String, targetDate: Date, createdAt: Date, isPinned: Bool = false, repeatFrequency: RepeatFrequency = .never, emoji: String? = nil, photoData: Data? = nil, photoCrop: PhotoCrop? = nil, reminderTime: Date? = nil, reminderCity: WorldClock? = nil, reminderLeadDays: Int = 0, reminderKind: ReminderKind = .notification, contact: LinkedContact? = nil, scheduledMessage: String? = nil, pausedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.targetDate = targetDate
        self.createdAt = createdAt
        self.isPinned = isPinned
        self.repeatFrequency = repeatFrequency
        self.emoji = emoji
        self.photoData = photoData
        self.photoCrop = photoCrop
        self.reminderTime = reminderTime
        self.reminderCity = reminderCity
        self.reminderLeadDays = reminderLeadDays
        self.reminderKind = reminderKind
        self.contact = contact
        self.scheduledMessage = scheduledMessage
        self.pausedAt = pausedAt
    }

    // Items saved before pinning/repeat/emoji/photo existed are missing
    // those keys.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        targetDate = try container.decode(Date.self, forKey: .targetDate)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        // Decoded via the raw string so an unknown value from a newer app
        // version degrades to .never instead of dropping the whole store.
        if let rawFrequency = try container.decodeIfPresent(String.self, forKey: .repeatFrequency),
           let frequency = RepeatFrequency(rawValue: rawFrequency) {
            repeatFrequency = frequency
        } else {
            repeatFrequency = .never
        }
        emoji = try container.decodeIfPresent(String.self, forKey: .emoji)
        photoData = try container.decodeIfPresent(Data.self, forKey: .photoData)
        // A framing that doesn't decode falls back to centred rather than
        // dropping the whole store.
        photoCrop = (try? container.decodeIfPresent(PhotoCrop.self, forKey: .photoCrop)) ?? nil
        reminderTime = try container.decodeIfPresent(Date.self, forKey: .reminderTime)
        // Saves that predate reminder cities have no key; a city that
        // doesn't decode falls back to local time, not an empty store.
        reminderCity = (try? container.decodeIfPresent(WorldClock.self, forKey: .reminderCity)) ?? nil
        reminderLeadDays = try container.decodeIfPresent(Int.self, forKey: .reminderLeadDays) ?? 0
        // Saves that predate the choice, or a kind from a newer app version,
        // fall back to a notification rather than dropping the whole store.
        if let rawKind = try container.decodeIfPresent(String.self, forKey: .reminderKind),
           let kind = ReminderKind(rawValue: rawKind) {
            reminderKind = kind
        } else {
            reminderKind = .notification
        }
        // Saves that predate linked contacts have no key; a contact that
        // doesn't decode drops just the link, not the whole store.
        contact = (try? container.decodeIfPresent(LinkedContact.self, forKey: .contact)) ?? nil
        scheduledMessage = try container.decodeIfPresent(String.self, forKey: .scheduledMessage)
        pausedAt = try container.decodeIfPresent(Date.self, forKey: .pausedAt)
    }

    /// The stored date for one-off countdowns; for repeating ones, the
    /// next occurrence on or after `now`'s calendar day.
    func effectiveTargetDate(at now: Date) -> Date {
        Self.nextOccurrence(of: targetDate, frequency: repeatFrequency, after: now)
    }

    /// Rolls `targetDate` forward by whole repeat periods until it lands
    /// on or after `now`'s calendar day (so a repeating event still reads
    /// "Today" for the rest of its day). Every addition anchors on the
    /// original date so month-end dates don't drift (Jan 31 → Feb 28 →
    /// Mar 31, not Mar 28).
    static func nextOccurrence(of targetDate: Date, frequency: RepeatFrequency, after now: Date) -> Date {
        guard let period = frequency.period else { return targetDate }
        let component = period.unit.component
        let stride = max(period.count, 1)

        let calendar = Calendar.current
        let nowDay = calendar.startOfDay(for: now)
        guard calendar.startOfDay(for: targetDate) < nowDay else { return targetDate }

        // Jump close in one step, rounded down to whole periods so the
        // result stays on the repeat grid, then settle on the first
        // occurrence whose day is not in the past.
        let elapsed = max(calendar.dateComponents([component], from: targetDate, to: now).value(for: component) ?? 0, 0)
        var count = elapsed - elapsed % stride
        var next = calendar.date(byAdding: component, value: count, to: targetDate) ?? targetDate
        while calendar.startOfDay(for: next) < nowDay {
            count += stride
            next = calendar.date(byAdding: component, value: count, to: targetDate) ?? targetDate
        }
        return next
    }

    /// The clock a reminder time is on: `city`'s time zone, or the
    /// device's current one for local time.
    static func reminderTimeZone(for city: WorldClock?) -> TimeZone {
        city.flatMap { TimeZone(identifier: $0.timeZoneIdentifier) } ?? .current
    }

    /// The time zone `reminderTime`'s hour and minute are read in:
    /// `city`'s, or UTC for local time. Local time is the same hour and
    /// minute on whatever clock the phone is on, so it is kept on one
    /// that never changes; read on the device's clock, it would move when
    /// the phone is taken to another time zone.
    static func reminderStorageTimeZone(for city: WorldClock?) -> TimeZone {
        city == nil ? .gmt : reminderTimeZone(for: city)
    }

    /// The `reminderTime` for `hour`:`minute` on `city`'s clock, or in
    /// local time: that time on 1 January 2001, a day no time zone
    /// changed its clocks, in the storage time zone.
    static func storedReminderTime(hour: Int, minute: Int, in city: WorldClock?) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = reminderStorageTimeZone(for: city)
        return calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour, minute: minute))
    }

    /// This countdown with a local reminder time saved before local times
    /// were kept in UTC, as the time of day it reads on the device's clock
    /// now. Those were a moment, which read another hour once the phone
    /// was in another time zone. Local times saved since are all on
    /// 1 January 2001 in UTC, which no earlier one is.
    func withLocalReminderTimeOfDay() -> CountdownItem {
        guard reminderCity == nil, let reminderTime,
              !(0..<86_400).contains(reminderTime.timeIntervalSinceReferenceDate) else { return self }
        let time = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        var item = self
        item.reminderTime = Self.storedReminderTime(hour: time.hour ?? 9, minute: time.minute ?? 0, in: nil)
        return item
    }

    /// When a reminder at `hour`:`minute` on `city`'s clock goes off on
    /// `day`. The date is `day`'s on the device's calendar, so a friend
    /// abroad is reminded on the event's date where they are.
    static func reminderDate(on day: Date, hour: Int, minute: Int, in city: WorldClock?) -> Date? {
        var components = Calendar.current.dateComponents([.era, .year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        var calendar = Calendar.current
        calendar.timeZone = reminderTimeZone(for: city)
        return calendar.date(from: components)
    }

    /// When the reminder (notification or alarm) should next fire:
    /// `reminderLeadDays` before an occurrence day, at the reminder's time
    /// of day on the reminder city's clock, whichever such moment comes
    /// first after `now`.
    /// Nil without a reminder, or when the time has already passed on a
    /// countdown that never repeats.
    func nextReminderFireDate(after now: Date) -> Date? {
        guard let reminderTime else { return nil }
        let calendar = Calendar.current
        var reminderCalendar = calendar
        reminderCalendar.timeZone = Self.reminderStorageTimeZone(for: reminderCity)
        let time = reminderCalendar.dateComponents([.hour, .minute], from: reminderTime)

        // Starts two days back: a time on a clock behind this one can go
        // off a day or two after its occurrence here, once that occurrence
        // has rolled on. A repeating countdown whose reminder already rang
        // today still reads "Today" all day, so step past that occurrence
        // to the next.
        var searchFrom = calendar.date(byAdding: .day, value: -2, to: now) ?? now
        for _ in 0..<4 {
            let occurrence = Self.nextOccurrence(of: targetDate, frequency: repeatFrequency, after: searchFrom)
            let reminderDay = calendar.date(byAdding: .day, value: -reminderLeadDays, to: occurrence) ?? occurrence
            if let fireDate = Self.reminderDate(on: reminderDay, hour: time.hour ?? 9, minute: time.minute ?? 0, in: reminderCity),
               fireDate > now {
                return fireDate
            }
            guard repeatFrequency != .never,
                  let nextSearchFrom = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: occurrence)) else {
                return nil
            }
            searchFrom = nextSearchFrom
        }
        return nil
    }
}
