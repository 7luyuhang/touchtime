//
//  DateFormatting.swift
//  touchtime
//
//  Created on 02/11/2025.
//

import Foundation

// MARK: - DateFormatter Cache for Date Formatting
private enum DateFormatterCache {
    static let cache: NSCache<NSString, DateFormatter> = {
        let c = NSCache<NSString, DateFormatter>()
        c.countLimit = 30
        return c
    }()
    
    static func dateFormatter(for timeZone: TimeZone, includesWeekday: Bool) -> DateFormatter {
        let locale = Locale.current
        let languageCode = locale.language.languageCode?.identifier ?? ""
        // By locale, not just its language: Simplified and Traditional
        // Chinese share the format but not the weekday names
        let key = "\(timeZone.identifier)_\(locale.identifier)_\(includesWeekday)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        switch languageCode {
        case "zh":
            formatter.dateFormat = includesWeekday ? "MMMd日 E" : "MMMd日"
        case "ja":
            formatter.dateFormat = includesWeekday ? "MMMd日(E)" : "MMMd日"
        case "ko":
            formatter.dateFormat = includesWeekday ? "MMM d일 (E)" : "MMM d일"
        default:
            formatter.dateFormat = includesWeekday ? "E, d MMM" : "d MMM"
        }
        cache.setObject(formatter, forKey: key)
        return formatter
    }
}

extension Date {
    /// Format the date with relative, weekday date, or date-only style.
    /// - Parameters:
    ///   - dateStyle: "Relative", "With Weekday", or "Date Only" style preference
    ///   - timeZone: TimeZone to use for formatting (defaults to current)
    ///   - referenceDate: The reference date to compare against (defaults to Date())
    ///   - allowsWeekday: Whether the style's weekday may show, rather than just the day and month (defaults to true)
    /// - Returns: Formatted date string
    func formattedDate(
        style dateStyle: String,
        timeZone: TimeZone = TimeZone.current,
        relativeTo referenceDate: Date = Date(),
        allowsWeekday: Bool = true
    ) -> String {
        // If Relative date style is selected, use Today/Yesterday/Tomorrow
        if dateStyle == "Relative" {
            // Use local timezone calendar for reference date
            var localCalendar = Calendar.current
            localCalendar.timeZone = TimeZone.current
            
            // Use target timezone calendar for the date to display
            var targetCalendar = Calendar.current
            targetCalendar.timeZone = timeZone
            
            // Get reference date components in local timezone
            let referenceDateComponents = localCalendar.dateComponents([.year, .month, .day], from: referenceDate)
            
            // Get current date components in target timezone
            let currentDateComponents = targetCalendar.dateComponents([.year, .month, .day], from: self)
            
            // Check if it's today
            if currentDateComponents.year == referenceDateComponents.year &&
               currentDateComponents.month == referenceDateComponents.month &&
               currentDateComponents.day == referenceDateComponents.day {
                return String(localized: "Today")
            }
            
            // Check if it's tomorrow (add 1 day to reference date in local timezone)
            if let tomorrow = localCalendar.date(byAdding: .day, value: 1, to: referenceDate) {
                let tomorrowComponents = localCalendar.dateComponents([.year, .month, .day], from: tomorrow)
                if currentDateComponents.year == tomorrowComponents.year &&
                   currentDateComponents.month == tomorrowComponents.month &&
                   currentDateComponents.day == tomorrowComponents.day {
                    return String(localized: "Tomorrow")
                }
            }
            
            // Check if it's yesterday (subtract 1 day from reference date in local timezone)
            if let yesterday = localCalendar.date(byAdding: .day, value: -1, to: referenceDate) {
                let yesterdayComponents = localCalendar.dateComponents([.year, .month, .day], from: yesterday)
                if currentDateComponents.year == yesterdayComponents.year &&
                   currentDateComponents.month == yesterdayComponents.month &&
                   currentDateComponents.day == yesterdayComponents.day {
                    return String(localized: "Yesterday")
                }
            }
        }
        
        // Keep supporting the old persisted "Absolute" value as "With Weekday".
        let includesWeekday = allowsWeekday && dateStyle != "Date Only"
        let formatter = DateFormatterCache.dateFormatter(for: timeZone, includesWeekday: includesWeekday)
        return formatter.string(from: self)
    }
    
    /// Convenience method for formatting date with time offset
    /// - Parameters:
    ///   - dateStyle: "Relative", "With Weekday", or "Date Only" style preference
    ///   - timeZoneIdentifier: TimeZone identifier string
    ///   - timeOffset: Optional time offset to add to the date
    /// - Returns: Formatted date string
    func formattedDate(
        style dateStyle: String,
        timeZoneIdentifier: String,
        timeOffset: TimeInterval = 0
    ) -> String {
        let adjustedDate = self.addingTimeInterval(timeOffset)
        let timeZone = TimeZone(identifier: timeZoneIdentifier) ?? TimeZone.current
        return adjustedDate.formattedDate(style: dateStyle, timeZone: timeZone, relativeTo: Date())
    }
}
