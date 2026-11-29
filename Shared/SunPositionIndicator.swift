//
//  SunPositionIndicator.swift
//  touchtime
//
//  Created on 13/12/2025.
//

import SwiftUI

struct SunPositionIndicator: View {
    let date: Date
    let timeZone: TimeZone
    /// What the city's place is looked up by: `timeZone`'s identifier,
    /// unless the city is another one in that zone.
    let cityIdentifier: String
    let size: CGFloat
    let useMaterialBackground: Bool
    let showBackground: Bool
    
    // Cache daily sun times per timezone to avoid repeated calculations
    private struct SunTimes {
        let sunrise: Date?
        let sunset: Date?
        let solarNoon: Date?
    }
    
    // Wrapper class for NSCache (NSCache requires reference types)
    private class SunTimesWrapper {
        let times: SunTimes
        init(_ times: SunTimes) { self.times = times }
    }
    
    // Thread-safe, lock-free cache using NSCache
    private static let sunTimesCache: NSCache<NSString, SunTimesWrapper> = {
        let cache = NSCache<NSString, SunTimesWrapper>()
        cache.countLimit = 60 // Keep last 60 entries
        return cache
    }()
    
    init(date: Date, timeZone: TimeZone, size: CGFloat, useMaterialBackground: Bool = false, showBackground: Bool = true, cityIdentifier: String? = nil) {
        self.date = date
        self.timeZone = timeZone
        self.cityIdentifier = cityIdentifier ?? timeZone.identifier
        self.size = size
        self.useMaterialBackground = useMaterialBackground
        self.showBackground = showBackground
    }
    
    // Calculate sun position using real sunrise/sunset/solar noon for the city
    private var sunPosition: SunPositionInfo {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        
        let startOfDay = calendar.startOfDay(for: date)
        let dayInSeconds: Double = 24 * 60 * 60
        
        // Fetch cached sun times for this day/timezone
        let sunTimes = cachedSunTimes(for: date)
        
        // Fallback to a simple approximation if we cannot get solar noon
        guard let solarNoon = sunTimes.solarNoon else {
            let secondsFromNoon = date.timeIntervalSince(startOfDay.addingTimeInterval(12 * 3600))
            let progress = secondsFromNoon / dayInSeconds
            let verticalPosition = CGFloat(cos(2 * .pi * progress))
            return SunPositionInfo(verticalPosition: verticalPosition, progress: progress + 0.5)
        }
        
        let sunrise = sunTimes.sunrise
        let sunset = sunTimes.sunset
        
        // Use real daylight duration; fall back to 12h to avoid division by zero
        let daylightDuration: TimeInterval
        if let sunrise = sunrise, let sunset = sunset, sunset > sunrise {
            daylightDuration = max(60, sunset.timeIntervalSince(sunrise))
        } else {
            daylightDuration = 12 * 3600
        }
        let halfDayDuration = daylightDuration / 2.0
        
        // Let the sun cross the horizon (0) exactly at sunrise/sunset, peak at solar noon
        let secondsFromNoon = date.timeIntervalSince(solarNoon)
        let angle = (secondsFromNoon / halfDayDuration) * (Double.pi / 2)
        // Clamp extreme nights to avoid oscillation when far from the day window
        let clampedAngle = max(-Double.pi, min(Double.pi, angle))
        let verticalPosition = CGFloat(cos(clampedAngle))
        
        // Progress through the daylight window (0 = sunrise, 1 = sunset), fallback to 24h
        let progress: Double
        if let sunrise = sunrise, let sunset = sunset, sunset > sunrise {
            progress = max(0, min(1, date.timeIntervalSince(sunrise) / (sunset.timeIntervalSince(sunrise))))
        } else {
            progress = max(0, min(1, date.timeIntervalSince(startOfDay) / dayInSeconds))
        }
        
        return SunPositionInfo(verticalPosition: verticalPosition, progress: progress)
    }
    
    // Get (or compute) sun times for the given day and timezone with caching
    private func cachedSunTimes(for date: Date) -> SunTimes {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let cacheKey = "\(cityIdentifier)_\(components.year ?? 0)_\(components.month ?? 0)_\(components.day ?? 0)" as NSString
        
        // Lock-free read from NSCache (thread-safe without blocking)
        if let cached = SunPositionIndicator.sunTimesCache.object(forKey: cacheKey) {
            return cached.times
        }
        
        let times: SunTimes
        if let coords = TimeZoneCoordinates.getCoordinate(for: cityIdentifier) {
            let events = SolarCalculator.events(latitude: coords.latitude, longitude: coords.longitude, date: date, timeZone: timeZone)
            times = SunTimes(sunrise: events.sunrise, sunset: events.sunset, solarNoon: events.solarNoon)
        } else {
            // Fallback approximation when coordinates are unavailable
            times = SunTimes(
                sunrise: calendar.date(byAdding: .hour, value: 6, to: calendar.startOfDay(for: date)),
                sunset: calendar.date(byAdding: .hour, value: 18, to: calendar.startOfDay(for: date)),
                solarNoon: calendar.date(byAdding: .hour, value: 12, to: calendar.startOfDay(for: date))
            )
        }
        
        // Store in cache (NSCache handles size limits automatically)
        SunPositionIndicator.sunTimesCache.setObject(SunTimesWrapper(times), forKey: cacheKey)
        
        return times
    }
    
    var body: some View {
        let position = sunPosition
        let sunRadius: CGFloat = size * 0.08
        let trackHeight = size * 0.75
        let sunYOffset = position.verticalPosition * (trackHeight / 2 - sunRadius)
        let sunSize = sunRadius * 2.5
        let sunCenterOffset = -sunYOffset
        
        ZStack {
            if showBackground {
                if useMaterialBackground {
                    Circle()
                        .fill(.black.opacity(0.05))
                        .blendMode(.plusDarker)
                } else {
                    Circle()
                        .fill(.clear)
                        .background(
                            Circle()
                                .fill(Color.black.opacity(0.10))
                                .glassEffect(.clear)
                        )
                }
            }
            
            // Horizontal Line
            Capsule()
                .fill(.white.opacity(0.10))
                .frame(width: size, height: 1)
                .blendMode(.plusLighter)
            
            // Sun Indicator
            ZStack {
                // Filled portion
                Circle()
                    .fill(.white)
                    .frame(width: sunSize + 1.5, height: sunSize + 1.5)
                    .offset(y: sunCenterOffset)
                    .mask {
                        // Keep the fill only in the upper half of the indicator frame
                        Rectangle()
                            .frame(width: size * 2, height: size / 2)
                            .offset(y: -size / 4)
                    }
                    .blendMode(.plusLighter)
                
                // Stroke portion
                Circle()
                    .stroke(lineWidth: 1.5)
                    .frame(width: sunSize, height: sunSize)
                    .offset(y: sunCenterOffset)
                    .mask {
                        Rectangle()
                            .frame(width: size * 2, height: size / 2)
                            .offset(y: size / 4)
                    }
                    .opacity(0.5)
                    .blendMode(.plusLighter)
            }
        }
        .frame(width: size, height: size)
    }
}

// Helper struct to hold sun position information
private struct SunPositionInfo: Equatable {
    let verticalPosition: CGFloat
    let progress: Double
}

#Preview {
    ZStack {
        Color.black
            .ignoresSafeArea()
        
        HStack(spacing: 40) {
            SunPositionIndicator(
                date: Date(),
                timeZone: .current,
                size: 100
            )
            
            AnalogClockView(
                date: Date(),
                size: 100,
                timeZone: .current
            )
        }
    }
}

