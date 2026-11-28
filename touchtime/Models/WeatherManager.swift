//
//  WeatherManager.swift
//  touchtime
//
//  Created on 01/11/2025.
//

import Foundation
import WeatherKit
import CoreLocation
import Combine

@MainActor
class WeatherManager: ObservableObject {
    // One instance app-wide: a second manager keeps its own cache and fetches
    // at its own times, so its screens could show different weather.
    static let shared = WeatherManager()
    private init() {
        // A sky drawn in a city's weather goes by what that weather's report
        // measured: its cloud cover and visibility, not the condition alone
        SkyColorGradient.measurementsLookup = { [unowned self] timeZoneIdentifier, condition in
            guard let weather = self.weatherData[timeZoneIdentifier], weather.condition == condition else {
                return nil
            }
            return SkyColorGradient.Measurements(weather)
        }
    }

    private let weatherService = WeatherService.shared
    
    @Published var weatherData: [String: CurrentWeather] = [:]
    @Published var dailyWeatherData: [String: DayWeather] = [:]
    @Published var weeklyWeatherData: [String: [DayWeather]] = [:]
    @Published var hourlyWeatherData: [String: [HourWeather]] = [:]
    @Published var recentPressureTrendsData: [String: [PressureTrend]] = [:]
    @Published var currentWeather: CurrentWeather?
    @Published var isLoading = false
    @Published var weatherError: Error?
    
    // Cache for weather data
    private var weatherCache: [String: (weather: CurrentWeather, daily: DayWeather?, weekly: [DayWeather], hourly: [HourWeather], timestamp: Date)] = [:]
    private let cacheExpiration: TimeInterval = 3600 // 1 hour
    
    private var currentHourStart: Date {
        Date(timeIntervalSinceReferenceDate: (Date().timeIntervalSinceReferenceDate / 3600).rounded(.down) * 3600)
    }

    // Next 24 hours of forecast starting from the current hour, enough to
    // cover the rest of the day in any city
    private func upcomingHours(from forecast: Forecast<HourWeather>) -> [HourWeather] {
        let currentHourStart = currentHourStart
        return Array(forecast.filter { $0.date >= currentHourStart }.prefix(24))
    }
    
    // Track in-flight fetches to avoid duplicate network requests
    private var inFlightFetches: Set<String> = []
    private var inFlightPressureTrendFetches: Set<String> = []
    // The hour each city's recent pressure trends lead up to
    private var recentPressureTrendsHour: [String: Date] = [:]
    
    // Get weather for a specific timezone/city
    func getWeather(for timeZoneIdentifier: String) async {
        // Get coordinates for the timezone
        guard let location = getLocation(for: timeZoneIdentifier) else {
            return
        }
        
        // Check cache first
        let cacheKey = timeZoneIdentifier
        if let cached = weatherCache[cacheKey], 
           Date().timeIntervalSince(cached.timestamp) < cacheExpiration {
            // Only update @Published if the data is actually different
            if self.weatherData[timeZoneIdentifier] == nil {
                self.weatherData[timeZoneIdentifier] = cached.weather
            }
            if let daily = cached.daily, self.dailyWeatherData[timeZoneIdentifier] == nil {
                self.dailyWeatherData[timeZoneIdentifier] = daily
            }
            if self.weeklyWeatherData[timeZoneIdentifier] == nil {
                self.weeklyWeatherData[timeZoneIdentifier] = cached.weekly
            }
            if self.hourlyWeatherData[timeZoneIdentifier] == nil {
                self.hourlyWeatherData[timeZoneIdentifier] = cached.hourly
            }
            if timeZoneIdentifier == TimeZone.current.identifier && self.currentWeather == nil {
                self.currentWeather = cached.weather
            }
            return
        }
        
        // Skip if already fetching this city
        guard !inFlightFetches.contains(timeZoneIdentifier) else { return }
        inFlightFetches.insert(timeZoneIdentifier)
        defer { inFlightFetches.remove(timeZoneIdentifier) }
        
        isLoading = true
        weatherError = nil
        
        do {
            let weather = try await weatherService.weather(for: location)
            self.weatherData[timeZoneIdentifier] = weather.currentWeather
            
            // Get today's daily weather
            if let todayWeather = weather.dailyForecast.first {
                self.dailyWeatherData[timeZoneIdentifier] = todayWeather
            }
            
            // Get weekly forecast (up to 10 days)
            let weeklyForecast = Array(weather.dailyForecast.prefix(10))
            self.weeklyWeatherData[timeZoneIdentifier] = weeklyForecast
            
            // Get hourly forecast (next 24 hours)
            let hourlyForecast = upcomingHours(from: weather.hourlyForecast)
            self.hourlyWeatherData[timeZoneIdentifier] = hourlyForecast
            
            // Also set currentWeather if it's the system timezone
            if timeZoneIdentifier == TimeZone.current.identifier {
                self.currentWeather = weather.currentWeather
            }
            
            // Update cache
            let dailyWeather = weather.dailyForecast.first
            weatherCache[cacheKey] = (weather.currentWeather, dailyWeather, weeklyForecast, hourlyForecast, Date())
            syncConditionsToWidget()
            
        } catch {
            self.weatherError = error
            print("Failed to fetch weather for \(timeZoneIdentifier): \(error)")
        }
        
        isLoading = false
    }

    // Pressure trends 9, 6 and 3 hours before the current hour, oldest first:
    // three-hour steps, as consecutive hours mostly share one trend.
    // Past hours need their own request, so only the details sheet asks for
    // them, at most once an hour per city.
    func getRecentPressureTrends(for timeZoneIdentifier: String) async {
        guard let location = getLocation(for: timeZoneIdentifier) else { return }

        let currentHourStart = currentHourStart
        guard recentPressureTrendsHour[timeZoneIdentifier] != currentHourStart,
              !inFlightPressureTrendFetches.contains(timeZoneIdentifier) else { return }
        inFlightPressureTrendFetches.insert(timeZoneIdentifier)
        defer { inFlightPressureTrendFetches.remove(timeZoneIdentifier) }

        let sampleDates = [9, 6, 3].map { currentHourStart.addingTimeInterval(-Double($0) * 3600) }
        do {
            let hours = try await weatherService.weather(
                for: location,
                including: .hourly(startDate: sampleDates[0], endDate: currentHourStart)
            )
            recentPressureTrendsData[timeZoneIdentifier] = sampleDates.compactMap { date in
                hours.first { $0.date == date }?.pressureTrend
            }
            recentPressureTrendsHour[timeZoneIdentifier] = currentHourStart
        } catch {
            print("Failed to fetch recent pressure trends for \(timeZoneIdentifier): \(error)")
        }
    }
    
    // Batch fetch weather for multiple cities - reduces @Published update notifications
    func getWeatherForCities(_ identifiers: [String]) async {
        // Separate cached vs needs-fetch
        var cachedResults: [(id: String, weather: CurrentWeather, daily: DayWeather?, weekly: [DayWeather], hourly: [HourWeather])] = []
        var toFetch: [(id: String, location: CLLocation)] = []
        
        for id in identifiers {
            if let cached = weatherCache[id],
               Date().timeIntervalSince(cached.timestamp) < cacheExpiration {
                // Already have fresh data in @Published - skip entirely
                if weatherData[id] != nil { continue }
                cachedResults.append((id, cached.weather, cached.daily, cached.weekly, cached.hourly))
            } else if !inFlightFetches.contains(id),
                      let location = getLocation(for: id) {
                toFetch.append((id, location))
            }
        }
        
        // Apply cached results in a single synchronous block
        if !cachedResults.isEmpty {
            var newWeatherData = weatherData
            var newDailyData = dailyWeatherData
            var newWeeklyData = weeklyWeatherData
            var newHourlyData = hourlyWeatherData
            for item in cachedResults {
                newWeatherData[item.id] = item.weather
                if let daily = item.daily { newDailyData[item.id] = daily }
                newWeeklyData[item.id] = item.weekly
                newHourlyData[item.id] = item.hourly
            }
            weatherData = newWeatherData
            dailyWeatherData = newDailyData
            weeklyWeatherData = newWeeklyData
            hourlyWeatherData = newHourlyData
        }
        
        guard !toFetch.isEmpty else { return }
        
        // Mark all as in-flight
        for item in toFetch { inFlightFetches.insert(item.id) }
        defer { for item in toFetch { inFlightFetches.remove(item.id) } }
        
        isLoading = true
        
        // Fetch all in sequence, collect results, then apply at once
        var fetchedResults: [(id: String, current: CurrentWeather, daily: DayWeather?, weekly: [DayWeather], hourly: [HourWeather])] = []
        
        for item in toFetch {
            do {
                let weather = try await weatherService.weather(for: item.location)
                let daily = weather.dailyForecast.first
                let weekly = Array(weather.dailyForecast.prefix(10))
                let hourly = upcomingHours(from: weather.hourlyForecast)
                weatherCache[item.id] = (weather.currentWeather, daily, weekly, hourly, Date())
                fetchedResults.append((item.id, weather.currentWeather, daily, weekly, hourly))
            } catch {
                print("Failed to fetch weather for \(item.id): \(error)")
            }
        }
        
        // Apply all fetched results at once to minimize @Published notifications
        if !fetchedResults.isEmpty {
            var newWeatherData = weatherData
            var newDailyData = dailyWeatherData
            var newWeeklyData = weeklyWeatherData
            var newHourlyData = hourlyWeatherData
            for item in fetchedResults {
                newWeatherData[item.id] = item.current
                if let daily = item.daily { newDailyData[item.id] = daily }
                newWeeklyData[item.id] = item.weekly
                newHourlyData[item.id] = item.hourly
                if item.id == TimeZone.current.identifier {
                    currentWeather = item.current
                }
            }
            weatherData = newWeatherData
            dailyWeatherData = newDailyData
            weeklyWeatherData = newWeeklyData
            hourlyWeatherData = newHourlyData
            syncConditionsToWidget()
        }
        
        isLoading = false
    }

    // Re-fetch every city shown so far whose weather has outlived the cache
    func refreshExpiredWeather() async {
        let expiredIdentifiers = weatherCache
            .filter { Date().timeIntervalSince($0.value.timestamp) >= cacheExpiration }
            .map(\.key)
        await getWeatherForCities(expiredIdentifiers)
    }
    
    // Persist the latest conditions, and what the sky takes from their
    // reports, to the App Group so the widget can render its configured
    // city's weather in its sky.
    private func syncConditionsToWidget() {
        let conditions = weatherCache.mapValues { cached in
            SharedWidgetStore.StoredWeatherCondition(
                conditionRawValue: cached.weather.condition.rawValue,
                fetchedAt: cached.timestamp,
                skyMeasurements: SkyColorGradient.Measurements(cached.weather)
            )
        }
        SharedWidgetStore.saveWeatherConditions(conditions)
    }
    
    // Get location (CLLocation) from timezone identifier
    private func getLocation(for timeZoneIdentifier: String) -> CLLocation? {
        // Get coordinates from timezone
        if let coords = TimeZoneCoordinates.getCoordinate(for: timeZoneIdentifier) {
            return CLLocation(latitude: coords.0, longitude: coords.1)
        }
        
        // For current location, try to get from CoreLocation
        // For now, we'll just return nil if not found in our database
        return nil
    }
    
    // Format temperature for display
    func formatTemperature(_ temperature: Measurement<UnitTemperature>, celsius: Bool = false) -> String {
        let formatter = MeasurementFormatter()
        formatter.numberFormatter.maximumFractionDigits = 0
        
        if celsius {
            formatter.unitOptions = .providedUnit
            return formatter.string(from: temperature.converted(to: .celsius))
        } else {
            formatter.unitOptions = .providedUnit
            return formatter.string(from: temperature.converted(to: .fahrenheit))
        }
    }

    // Get wind direction in degrees clockwise from north for a timezone.
    func windDirectionDegrees(for timeZoneIdentifier: String) -> Double? {
        weatherData[timeZoneIdentifier]?.wind.direction.converted(to: .degrees).value
    }
}
