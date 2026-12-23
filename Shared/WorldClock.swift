//
//  WorldClock.swift
//  touchtime
//
//  Created on 23/09/2025.
//

import Foundation

struct WorldClock: Identifiable, Codable, Equatable {
    let id: UUID
    var cityName: String
    let timeZoneIdentifier: String
    /// The city's identifier when it's a `WorldCities` city, one that shares
    /// its time zone with the city the zone is named after:
    /// "America/Los_Angeles/San_Francisco", beside a `timeZoneIdentifier`
    /// of "America/Los_Angeles". Nil for the zone's own city, which is all
    /// there was before those cities, so clocks saved then still decode.
    private let worldCityIdentifier: String?
    
    init(cityName: String, timeZoneIdentifier: String) {
        self.id = UUID()
        self.cityName = cityName
        self.timeZoneIdentifier = timeZoneIdentifier
        self.worldCityIdentifier = nil
    }
    
    /// A clock for the city with this identifier: a time zone's, or a
    /// `WorldCities` city's.
    init(cityName: String, cityIdentifier: String) {
        let timeZoneIdentifier = WorldCities.timeZoneIdentifier(for: cityIdentifier)
        self.id = UUID()
        self.cityName = cityName
        self.timeZoneIdentifier = timeZoneIdentifier
        self.worldCityIdentifier = cityIdentifier == timeZoneIdentifier ? nil : cityIdentifier
    }
    
    /// What the city goes by wherever its place matters and not its clock:
    /// coordinates, country, weather, the maps, and telling it from another
    /// city in the same time zone. The time zone's identifier for the city
    /// the zone is named after.
    var cityIdentifier: String {
        worldCityIdentifier ?? timeZoneIdentifier
    }
    
    // Get original city name from the city identifier
    var originalCityName: String {
        let components = cityIdentifier.split(separator: "/")
        if components.count >= 2 {
            return components.last!.replacingOccurrences(of: "_", with: " ")
        } else {
            return String(components[0])
        }
    }
    
    // Get localized city name for display
    // If cityName matches the original name, return localized version
    // Otherwise, return the custom name as-is
    var localizedCityName: String {
        if cityName == originalCityName {
            return String(localized: String.LocalizationValue(originalCityName), bundle: WorldClock.cityNamesBundle)
        }
        
        // Check if the stored name matches the localized name in Chinese (Simplified)
        // This handles the case where default clocks were initialized with localized names
        if let zhBundle = WorldClock.zhHansBundle {
             let zhName = zhBundle.localizedString(forKey: originalCityName, value: nil, table: nil)
             if cityName == zhName && zhName != originalCityName {
                 return String(localized: String.LocalizationValue(originalCityName), bundle: WorldClock.cityNamesBundle)
             }
        }
        
        return cityName
    }
    
    // Where the city names are translated: in the app. The widget extension
    // has no city names of its own, so it reads them from the app it's in.
    private static let cityNamesBundle: Bundle = {
        guard Bundle.main.bundleURL.pathExtension == "appex" else { return .main }
        // touchtime.app/PlugIns/touchtimeWidgetExtension.appex
        let appURL = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: appURL) ?? .main
    }()
    
    // Cache the Chinese bundle
    private static var zhHansBundle: Bundle? = {
        if let path = cityNamesBundle.path(forResource: "zh-Hans", ofType: "lproj") {
            return Bundle(path: path)
        }
        return nil
    }()
    
    func currentTime(use24Hour: Bool = false, offset: TimeInterval = 0) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: timeZoneIdentifier)
        formatter.locale = Locale(identifier: "en_US_POSIX") // 确保时间格式不受系统区域设置影响
        
        if use24Hour {
            formatter.dateFormat = "HH:mm"
        } else {
            formatter.dateFormat = "h:mm a"
            formatter.amSymbol = "am"
            formatter.pmSymbol = "pm"
        }
        
        let adjustedDate = Date().addingTimeInterval(offset)
        return formatter.string(from: adjustedDate)
    }
    
    var timeDifference: String {
        guard let targetTimeZone = TimeZone(identifier: timeZoneIdentifier) else {
            return ""
        }
        
        return Self.timeDifference(to: targetTimeZone)
    }
    
    // Whole hours a time zone is ahead of or behind the local one (e.g., "+8h", "-5h"), or "" when they're less than an hour apart
    static func timeDifference(to targetTimeZone: TimeZone, at date: Date = Date()) -> String {
        let difference = (targetTimeZone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)) / 3600
        
        if difference == 0 {
            return ""
        } else if difference > 0 {
            return String(format: String(localized: "+%d hours"), difference)
        } else {
            return String(format: String(localized: "%d hours"), difference)
        }
    }
    
    // Get UTC offset string (e.g., "UTC +8", "UTC -5")
    var utcOffset: String {
        guard let targetTimeZone = TimeZone(identifier: timeZoneIdentifier) else {
            return "UTC +0"
        }
        
        return Self.utcOffset(of: targetTimeZone)
    }
    
    // Whole hours a time zone is ahead of or behind UTC (e.g., "UTC +8", "UTC -5")
    static func utcOffset(of timeZone: TimeZone, at date: Date = Date()) -> String {
        let offsetHours = timeZone.secondsFromGMT(for: date) / 3600
        
        if offsetHours == 0 {
            return "UTC +0"
        } else if offsetHours > 0 {
            return "UTC +\(offsetHours)"
        } else {
            return "UTC \(offsetHours)"
        }
    }
    
    func currentDate(baseDate: Date = Date(), offset: TimeInterval = 0) -> String {
        guard let targetTimeZone = TimeZone(identifier: timeZoneIdentifier) else {
            return ""
        }
        
        // The adjusted time for the target timezone
        let adjustedTime = baseDate.addingTimeInterval(offset)
        
        // 创建用于本地时区的日历
        let localCalendar = Calendar.current
        
        // 创建用于目标时区的日历
        var targetCalendar = Calendar.current
        targetCalendar.timeZone = targetTimeZone
        
        // 获取本地时区的今天（基于原始 baseDate，不加 offset）
        let localToday = localCalendar.dateComponents([.year, .month, .day], from: baseDate)
        
        // 获取目标时区的日期（基于调整后的时间）
        let targetDate = targetCalendar.dateComponents([.year, .month, .day], from: adjustedTime)
        
        // 如果目标时区的日期与本地的今天相同，显示 "Today"
        if targetDate.year == localToday.year &&
           targetDate.month == localToday.month &&
           targetDate.day == localToday.day {
            return String(localized: "Today")
        } else {
            // 检查是否是明天（基于原始 baseDate 计算）
            if let tomorrow = localCalendar.date(byAdding: .day, value: 1, to: baseDate) {
                let localTomorrow = localCalendar.dateComponents([.year, .month, .day], from: tomorrow)
                if targetDate.year == localTomorrow.year &&
                   targetDate.month == localTomorrow.month &&
                   targetDate.day == localTomorrow.day {
                    return String(localized: "Tomorrow")
                }
            }
            
            // 检查是否是昨天（基于原始 baseDate 计算）
            if let yesterday = localCalendar.date(byAdding: .day, value: -1, to: baseDate) {
                let localYesterday = localCalendar.dateComponents([.year, .month, .day], from: yesterday)
                if targetDate.year == localYesterday.year &&
                   targetDate.month == localYesterday.month &&
                   targetDate.day == localYesterday.day {
                    return String(localized: "Yesterday")
                }
            }
            
            // 否则显示具体日期
            let formatter = DateFormatter()
            formatter.timeZone = targetTimeZone
            formatter.locale = Locale.current
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            
            return formatter.string(from: adjustedTime)
        }
    }
}

// Default world clocks data
struct WorldClockData {
    static let defaultClocks: [WorldClock] = [
        WorldClock(cityName: "London", timeZoneIdentifier: "Europe/London"),
        WorldClock(cityName: "Shanghai", timeZoneIdentifier: "Asia/Shanghai"),
        WorldClock(cityName: "Tokyo", timeZoneIdentifier: "Asia/Tokyo"),
        WorldClock(cityName: "Los Angeles", timeZoneIdentifier: "America/Los_Angeles"),
        WorldClock(cityName: "New York", timeZoneIdentifier: "America/New_York"),
        WorldClock(cityName: "Sydney", timeZoneIdentifier: "Australia/Sydney")
    ]
}
