//
//  MoonPhaseView.swift
//  touchtime
//
//  Created on 25/01/2026.
//

import SwiftUI

// MARK: - Global Moon Phase Cache using NSCache

/// Per-day moon data: asset name, phase name, plus whether the day contains the exact full/new/quarter moon instant.
final class MoonPhaseDayInfo {
    let imageName: String
    let isFullMoonDay: Bool
    let isNewMoonDay: Bool
    let isFirstQuarterDay: Bool
    let isLastQuarterDay: Bool
    let phase: MoonPhase
    
    init(imageName: String, isFullMoonDay: Bool, isNewMoonDay: Bool, isFirstQuarterDay: Bool, isLastQuarterDay: Bool, phase: MoonPhase) {
        self.imageName = imageName
        self.isFullMoonDay = isFullMoonDay
        self.isNewMoonDay = isNewMoonDay
        self.isFirstQuarterDay = isFirstQuarterDay
        self.isLastQuarterDay = isLastQuarterDay
        self.phase = phase
    }
}

final class MoonPhaseCache {
    static let shared = MoonPhaseCache()
    
    private let cache = NSCache<NSString, MoonPhaseDayInfo>()
    
    private init() {
        cache.countLimit = 1500  // Cache up to ~4 years of daily data
    }
    
    private func key(for date: Date, calendar: Calendar) -> NSString {
        // The timezone is part of the key: the same instant belongs to
        // different local days in different cities, so day flags computed
        // for one city must never be reused for another.
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(calendar.timeZone.identifier)_\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)" as NSString
    }
    
    /// Cache-only lookup, cheap enough for view bodies. Returns nil until prefetched.
    func dayInfo(for date: Date, calendar: Calendar) -> MoonPhaseDayInfo? {
        cache.object(forKey: key(for: date, calendar: calendar))
    }
    
    /// Computes moon ages for all given dates and stores asset names (moon_age_00...moon_age_29)
    /// along with the day-level phase and flags (MoonDay).
    /// The age alone is location independent and just a handful of trig calls
    /// (MoonAstronomy.snapshot), so months of days cost well under a millisecond
    /// and callers can run this synchronously and have the data ready for their first frame.
    func prefetch(dates: [Date], calendar: Calendar) {
        // Day-start ages memoized so consecutive days share their boundary computation
        var agesByDay: [NSString: Double] = [:]
        
        func moonAge(atStartOf date: Date) -> Double {
            let ageKey = key(for: date, calendar: calendar)
            if let age = agesByDay[ageKey] { return age }
            
            let age = MoonAstronomy.snapshot(for: date).ageDays
            agesByDay[ageKey] = age
            return age
        }
        
        for date in dates {
            let cacheKey = key(for: date, calendar: calendar)
            if cache.object(forKey: cacheKey) != nil { continue }
            
            let nextDayStart = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
            let day = MoonDay(
                ageDaysAtStart: moonAge(atStartOf: date),
                ageDaysAtEnd: moonAge(atStartOf: nextDayStart)
            )
            
            // Age wraps at the end of the synodic cycle (~29.5 days) back to new moon
            let imageIndex = Int(day.ageDaysAtStart.rounded()) % 30
            
            cache.setObject(
                MoonPhaseDayInfo(
                    imageName: String(format: "moon_age_%02d", imageIndex),
                    isFullMoonDay: day.isFullMoonDay,
                    isNewMoonDay: day.isNewMoonDay,
                    isFirstQuarterDay: day.isFirstQuarterDay,
                    isLastQuarterDay: day.isLastQuarterDay,
                    phase: day.phase
                ),
                forKey: cacheKey
            )
        }
    }
}

// MARK: - Moon Phase View

/// Identifiable wrapper so tapping a day can drive a details sheet.
private struct MoonDetailsSelection: Identifiable {
    let id = UUID()
    /// Exact instant the details view should open with.
    let date: Date
    /// The calendar's now at the tap. Held rather than read live: the day
    /// rolling over with the compass open would take away its button.
    let calendarNow: Date
}

struct MoonPhaseView: View {
    let cityName: String
    let timeZoneIdentifier: String
    /// What the city's place is looked up by, for the moon compass:
    /// `timeZoneIdentifier`, unless the city is another one in that zone.
    var cityIdentifier: String? = nil
    let timeOffset: TimeInterval
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("firstWeekday") private var firstWeekday = 2 // Set in Calendar settings; 1 = Sunday, 2 = Monday, ...
    @State private var currentDate: Date = Date()
    @State private var selectedMonthIndex: Int = 1
    
    // Day whose phase name is shown in the title; nil means today
    @State private var selectedDate: Date? = nil
    
    // Whether the reset button shows, which follows `isNonTodaySelected`
    // without animation, though the reset changes the day in one: removed
    // animated from the iPhone Duo's vertical bar, the button leaves its
    // glass behind, empty, at the bottom of the sheet
    @State private var showsResetButton = false
    
    // Set when the user taps a day; presents the moon details sheet
    @State private var detailsSelection: MoonDetailsSelection? = nil
    
    // Cached month data (lightweight, computed synchronously)
    @State private var cachedMonths: [Date] = []
    @State private var cachedDays: [[Date?]] = []
    
    // Bumped after each prefetch, forcing grids to re-read the cache even when
    // none of their other inputs changed (e.g. a refill after an NSCache purge)
    @State private var phaseCacheVersion: Int = 0
    
    // The month pages' left and right edges on screen, which their days fade toward
    @State private var pagerEdges: ClosedRange<CGFloat>? = nil
    
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? TimeZone.current
        cal.firstWeekday = firstWeekday
        return cal
    }
    
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        switch Locale.current.language.languageCode?.identifier {
        case "ja", "ko":
            // Japanese and Korean put the year first, e.g. "2026年11月" and "2026년 11월"
            formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        default:
            formatter.dateFormat = "MMMM yyyy"
        }
        return formatter
    }()
    
    private func monthYearString(for date: Date) -> String {
        dateFormatter.timeZone = TimeZone(identifier: timeZoneIdentifier)
        return dateFormatter.string(from: date)
    }
    
    private var currentDisplayedMonth: Date {
        guard selectedMonthIndex >= 0 && selectedMonthIndex < cachedMonths.count else {
            return currentDate.addingTimeInterval(timeOffset)
        }
        return cachedMonths[selectedMonthIndex]
    }
    
    private func isToday(_ date: Date) -> Bool {
        let adjustedToday = currentDate.addingTimeInterval(timeOffset)
        return calendar.isDate(date, inSameDayAs: adjustedToday)
    }
    
    // Show the reset button when the user picked a day other than today
    private var isNonTodaySelected: Bool {
        guard let selectedDate else { return false }
        return !isToday(selectedDate)
    }
    
    // Instant the details view opens with: the adjusted "now" for today,
    // and the same current time of day carried onto any other tapped day,
    // so the details sheet always opens showing the current clock time.
    private func detailInstant(for dayStart: Date) -> Date {
        let adjustedNow = currentDate.addingTimeInterval(timeOffset)
        if isToday(dayStart) {
            return adjustedNow
        }
        let cal = calendar
        let time = cal.dateComponents([.hour, .minute, .second], from: adjustedNow)
        return cal.date(
            bySettingHour: time.hour ?? 12,
            minute: time.minute ?? 0,
            second: time.second ?? 0,
            of: dayStart
        ) ?? dayStart
    }
    
    // Scrub window for the details view: the same previous/current/next
    // months this calendar shows, from the first month's start to the last
    // second of the last month.
    private var detailsDateRange: ClosedRange<Date> {
        let cal = calendar
        if let firstMonth = cachedMonths.first,
           let lastMonth = cachedMonths.last,
           let end = cal.date(byAdding: .month, value: 1, to: lastMonth) {
            return firstMonth...end.addingTimeInterval(-1)
        }
        
        // Fallback before the calendar data exists, same window derived from now
        let adjustedNow = currentDate.addingTimeInterval(timeOffset)
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: adjustedNow)) ?? adjustedNow
        let lower = cal.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        let upper = (cal.date(byAdding: .month, value: 2, to: monthStart) ?? monthStart).addingTimeInterval(-1)
        return lower...max(lower, upper)
    }
    
    // Mirrors MonthGridView's selection: today is the default selection
    // until the user picks another day.
    private func isSelectedDay(_ date: Date) -> Bool {
        if let selectedDate {
            return calendar.isDate(date, inSameDayAs: selectedDate)
        }
        return isToday(date)
    }
    
    // Phase name of the selected day (today by default): prefer the shared
    // cache so the title always matches the grid, fall back to the same
    // day-level computation while the cache warms up.
    private var selectedDayPhaseName: String {
        let date = selectedDate ?? currentDate.addingTimeInterval(timeOffset)
        let phase = MoonPhaseCache.shared.dayInfo(for: date, calendar: calendar)?.phase
            ?? MoonDay(containing: date, calendar: calendar).phase
        return phase.localizedName
    }
    
    // Synchronously prepare month and day data (fast, no moon calculation)
    private func prepareCalendarData() {
        let cal = calendar
        let baseDate = currentDate.addingTimeInterval(timeOffset)
        let currentMonth = cal.date(from: cal.dateComponents([.year, .month], from: baseDate))!
        
        // Generate months array (1 past + current + 1 future = 3 months)
        var months: [Date] = []
        for i in -1...1 {
            if let month = cal.date(byAdding: .month, value: i, to: currentMonth) {
                months.append(month)
            }
        }
        
        // Generate days for each month
        var allDays: [[Date?]] = []
        for monthDate in months {
            let range = cal.range(of: .day, in: .month, for: monthDate)!
            let firstDayOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: monthDate))!
            
            let leadingBlankCount = (cal.component(.weekday, from: firstDayOfMonth) - cal.firstWeekday + 7) % 7
            var days: [Date?] = Array(repeating: nil, count: leadingBlankCount)
            
            for day in range {
                if let date = cal.date(byAdding: .day, value: day - 1, to: firstDayOfMonth) {
                    days.append(date)
                }
            }
            
            while days.count % 7 != 0 {
                days.append(nil)
            }
            
            allDays.append(days)
        }
        
        cachedMonths = months
        cachedDays = allDays
    }
    
    // Prefetch moon phases for visible and adjacent months, then bump the cache
    // version so the grids re-read the cache. The age math is cheap enough to run
    // synchronously, so the calendar is fully populated on its very first frame —
    // the old background pass left placeholder circles during the sheet's open
    // animation and its completion re-rendered every cell mid-flight.
    private func prefetchMoonPhases(around index: Int) {
        let indicesToPrefetch = [index, index - 1, index + 1].filter { $0 >= 0 && $0 < cachedDays.count }
        let dates = indicesToPrefetch.flatMap { cachedDays[$0].compactMap { $0 } }
        
        MoonPhaseCache.shared.prefetch(dates: dates, calendar: calendar)
        phaseCacheVersion += 1
    }
    
    // In Calendar weekday order (index 0 = Sunday), matching `firstWeekday`
    private static let weekdayKeys = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    
    // Header keys starting from the first day of the week chosen in settings
    private var orderedWeekdayKeys: [String] {
        let firstIndex = firstWeekday - 1
        return Array(Self.weekdayKeys[firstIndex...] + Self.weekdayKeys[..<firstIndex])
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                
                // Weekday Headers
                HStack(spacing: 0) {
                    ForEach(orderedWeekdayKeys, id: \.self) { key in
                        Text(LocalizedStringKey(key))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top)
                .padding(.horizontal)
                
                // Swipeable month pages
                TabView(selection: $selectedMonthIndex) {
                    ForEach(Array(cachedMonths.enumerated()), id: \.offset) { index, monthDate in
                        MonthGridView(
                            days: cachedDays.indices.contains(index) ? cachedDays[index] : [],
                            calendar: calendar,
                            currentDate: currentDate,
                            timeOffset: timeOffset,
                            cacheVersion: phaseCacheVersion,
                            selectedDate: selectedDate,
                            onSelect: { date in
                                if hapticEnabled {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                                if isSelectedDay(date) {
                                    // Second tap on the already-selected day opens the details
                                    detailsSelection = MoonDetailsSelection(
                                        date: detailInstant(for: date),
                                        calendarNow: currentDate.addingTimeInterval(timeOffset)
                                    )
                                } else {
                                    selectedDate = date
                                }
                            }
                        )
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                .onGeometryChange(for: ClosedRange<CGFloat>.self) { proxy in
                    let frame = proxy.frame(in: .global)
                    return frame.minX...frame.maxX
                } action: { edges in
                    pagerEdges = edges
                }
                .environment(\.monthPagerEdges, pagerEdges)
            }
            .onChange(of: isNonTodaySelected) { _, isNonTodaySelected in
                var update = Transaction()
                update.disablesAnimations = true
                withTransaction(update) {
                    showsResetButton = isNonTodaySelected
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if hapticEnabled {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
                
                ToolbarItem(placement: .title) {
                    let phaseName = selectedDayPhaseName
                    Text(phaseName)
                        .font(.headline)
                        .contentTransition(.numericText())
                        .animation(.spring(), value: phaseName)
                }
                
                ToolbarItem(placement: .subtitle) {
                    Text(monthYearString(for: currentDisplayedMonth))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(.spring(), value: selectedMonthIndex)
                }
                
                // Back to today
                if showsResetButton {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            if hapticEnabled {
                                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            }
                            withAnimation(.spring()) {
                                selectedDate = nil
                                selectedMonthIndex = 1
                            }
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .fontWeight(.semibold)
                                .foregroundStyle(.black)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .accessibilityLabel("Reset")
                    }
                }
            }
            .presentationDetents([.height(600)]) // Sheet Height
            .sheet(item: $detailsSelection) { selection in
                MoonPhaseDetailsView(
                    timeZoneIdentifier: timeZoneIdentifier,
                    initialDate: selection.date,
                    dateRange: detailsDateRange,
                    calendarNow: selection.calendarNow,
                    coordinate: TimeZoneCoordinates.getCoordinate(for: cityIdentifier ?? timeZoneIdentifier)
                )
            }
        }
        .onAppear {
            prepareCalendarData()
            prefetchMoonPhases(around: selectedMonthIndex)
            // Prime the details sheet's formatters off the main thread so this
            // sheet's first frame doesn't pay for their ICU setup either.
            DispatchQueue.global(qos: .utility).async {
                MoonPhaseDetailsView.warmupFormatters()
            }
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .light).prepare()
            }
        }
        .onChange(of: selectedMonthIndex) { _, newIndex in
            prefetchMoonPhases(around: newIndex)
        }
        .onChange(of: scenePhase) { _, newPhase in
            // iOS purges the NSCache-backed moon data while the app is
            // backgrounded. The sheet stays presented, so onAppear never
            // re-fires and the grid would be stuck on empty placeholders.
            // Re-prefetch (already-cached days are skipped) and refresh
            // "today" in case the date rolled over while suspended.
            guard newPhase == .active else { return }
            currentDate = Date()
            prepareCalendarData()
            prefetchMoonPhases(around: selectedMonthIndex)
        }
    }
}

// MARK: - Month Grid View
private struct MonthGridView: View {
    let days: [Date?]
    let calendar: Calendar
    let currentDate: Date
    let timeOffset: TimeInterval
    let cacheVersion: Int
    let selectedDate: Date?
    let onSelect: (Date) -> Void
    
    private static let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    
    private func isToday(_ date: Date) -> Bool {
        let adjustedToday = currentDate.addingTimeInterval(timeOffset)
        return calendar.isDate(date, inSameDayAs: adjustedToday)
    }
    
    // Today acts as the default selection until the user picks another day
    private func isSelected(_ date: Date) -> Bool {
        if let selectedDate {
            return calendar.isDate(date, inSameDayAs: selectedDate)
        }
        return isToday(date)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Calendar grid
            LazyVGrid(columns: Self.gridColumns, spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, date in
                    if let date = date {
                        let dayInfo = MoonPhaseCache.shared.dayInfo(for: date, calendar: calendar)
                        DayCellView(
                            date: date,
                            dayNumber: calendar.component(.day, from: date),
                            moonPhaseIcon: dayInfo?.imageName,
                            isFullMoonDay: dayInfo?.isFullMoonDay ?? false,
                            isNewMoonDay: dayInfo?.isNewMoonDay ?? false,
                            isFirstQuarterDay: dayInfo?.isFirstQuarterDay ?? false,
                            isLastQuarterDay: dayInfo?.isLastQuarterDay ?? false,
                            isToday: isToday(date),
                            isSelected: isSelected(date)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .onTapGesture {
                            onSelect(date)
                        }
                    } else {
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                }
            }
            .padding(.horizontal)
            
            Spacer()
        }
        .coordinateSpace(.named(MonthPageEdgeFade.pageSpace))
    }
}

// MARK: - Day Cell View
private struct DayCellView: View {
    let date: Date
    let dayNumber: Int
    let moonPhaseIcon: String?
    let isFullMoonDay: Bool
    let isNewMoonDay: Bool
    let isFirstQuarterDay: Bool
    let isLastQuarterDay: Bool
    let isToday: Bool
    let isSelected: Bool
    
    // The moon disc only spans ~86% of the source photo (626px of 730px),
    // the rest is black margin. Scaling inside the circular clip crops the
    // margin away, matching MoonPhaseWidget.
    private static let discCropScale: CGFloat = 1.18
    
    var body: some View {
        VStack(spacing: 8) {
            // The day number and (on key phase days) the small phase dot are
            // laid out as one group, so the pair centers in the cell together
            // instead of the number staying centered with the dot hanging off
            // its trailing edge.
            HStack(spacing: 4) {
                Text("\(dayNumber)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isToday || isSelected ? .primary : .secondary)
                    .monthPageEdgeFade(.opacity)

                // Filled dot marks a full moon day, outlined dot a new moon day,
                // half-filled dot a first/last quarter day
                if isFullMoonDay || isNewMoonDay || isFirstQuarterDay || isLastQuarterDay {
                    Group {
                        if isFullMoonDay {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 6, height: 6)
                        } else if isNewMoonDay {
                            // Negative inset draws the 1.5pt line entirely outside the 6pt circle
                            Circle()
                                .inset(by: -0.75)
                                .stroke(Color.white, lineWidth: 1.5)
                                .frame(width: 5, height: 5)
                        } else {
                            // Outlined dot with the lit half filled: right half while
                            // waxing (first quarter), left half while waning (last quarter)
                            ZStack {
                                Circle()
                                    .trim(from: 0, to: 0.5)
                                    .rotation(.degrees(isFirstQuarterDay ? -90 : 90))
                                    .fill(Color.white)
                                    .frame(width: 6, height: 6)
                                Circle()
                                    .inset(by: -0.75)
                                    .stroke(Color.white, lineWidth: 1.5)
                                    .frame(width: 5, height: 5)
                            }
                        }
                    }
                    .monthPageEdgeFade(.opacity)
                }
            }
            
            Group {
                if let moonPhaseIcon, let moonImage = CalendarMoonImage.named(moonPhaseIcon) {
                    Image(uiImage: moonImage)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(Self.discCropScale)
                        .transition(.opacity)
                } else {
                    // Placeholder while the moon age is computed in the background
                    Circle()
                        .fill(.white.opacity(0.06))
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(Circle())
            .grayscale(1)
            // Before the blend, so it's the faded moon that lightens the sheet
            .monthPageEdgeFade()
            .blendMode(.plusLighter)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background {
            // Selected day (today by default) is filled; today keeps an
            // outline when another day is selected.
            Group {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.15))
                } else if isToday {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.15), lineWidth: 1.5)
                }
            }
            .monthPageEdgeFade()
        }
    }
}

// MARK: - Calendar Moon Image

/// The calendar's moon images, decoded once at about the size they're
/// drawn. The edge fade redraws the moons near the edges on every frame of
/// a swipe, and redrawing a full-size asset decodes its JPEG again each time.
private enum CalendarMoonImage {
    private static let cache = NSCache<NSString, UIImage>()
    // 32pt scaled up by the disc crop, at 3x
    private static let pixelSize = CGSize(width: 120, height: 120)

    static func named(_ name: String) -> UIImage? {
        if let image = cache.object(forKey: name as NSString) { return image }
        guard let image = UIImage(named: name)?.preparingThumbnail(of: pixelSize) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }
}

// MARK: - Month Page Edge Fade

private extension EnvironmentValues {
    /// The month pages' left and right edges, in global coordinates.
    @Entry var monthPagerEdges: ClosedRange<CGFloat>? = nil
}

/// A month swiped off the calendar's left or right edge fades out on its
/// way instead of being cut off there. The fade widens over the first
/// `maxWidth` points of the swipe, so a resting month is never dimmed.
///
/// Each of a day's views fades itself, rather than a mask over the pages
/// fading them all: a mask would draw the moons on their own, away from
/// the sheet they lighten.
private struct MonthPageEdgeFade: ViewModifier {
    enum Style {
        /// A gradient across the view.
        case gradient
        /// The whole view at once, by where its middle is: for views too
        /// small to show a gradient, and for vibrant text, which a
        /// gradient's color effect would draw away from the sheet its
        /// vibrancy comes from, where it disappears.
        case opacity
    }

    /// One month's page.
    nonisolated static let pageSpace = "MonthPage"
    private nonisolated static let maxWidth: CGFloat = 32

    let style: Style
    @Environment(\.monthPagerEdges) private var pager

    func body(content: Content) -> some View {
        switch style {
        case .gradient:
            content.visualEffect { [pager] content, proxy in
                let edges = Self.edges(of: pager, in: proxy)
                return content.colorEffect(
                    ShaderLibrary.horizontalEdgeFade(
                        .float(edges.leading),
                        .float(edges.trailing),
                        .float(edges.width)
                    ),
                    // Only where the fade reaches into the view
                    isEnabled: edges.width > 0
                        && (edges.leading + edges.width > 0 || edges.trailing - edges.width < proxy.size.width)
                )
            }
        case .opacity:
            content.visualEffect { [pager] content, proxy in
                let edges = Self.edges(of: pager, in: proxy)
                let middle = proxy.size.width / 2
                let distance = min(middle - edges.leading, edges.trailing - middle)
                let progress = edges.width > 0 ? min(max(distance / edges.width, 0), 1) : 1
                return content.opacity(progress * progress * (3 - 2 * progress))
            }
        }
    }

    /// The pages' edges in the view's own space, and how far in from them
    /// the fade reaches. Worked out globally: the pages are hosted apart
    /// from the pager, out of reach of any coordinate space it names.
    private nonisolated static func edges(
        of pager: ClosedRange<CGFloat>?,
        in proxy: GeometryProxy
    ) -> (leading: CGFloat, trailing: CGFloat, width: CGFloat) {
        guard let pager, let page = proxy.bounds(of: .named(pageSpace)) else { return (0, 0, 0) }
        let frame = proxy.frame(in: .global)
        // How far the view's page is from resting in the pager, either way
        let offset = abs(frame.minX + page.minX - pager.lowerBound)
        let pagerWidth = pager.upperBound - pager.lowerBound
        return (
            pager.lowerBound - frame.minX,
            pager.upperBound - frame.minX,
            min(offset, pagerWidth - offset, maxWidth)
        )
    }
}

private extension View {
    func monthPageEdgeFade(_ style: MonthPageEdgeFade.Style = .gradient) -> some View {
        modifier(MonthPageEdgeFade(style: style))
    }
}
