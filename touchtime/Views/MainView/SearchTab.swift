//
//  SearchTabView.swift
//  touchtime
//
//  Created on 26/09/2025.
//

import SwiftUI
import UIKit
import Combine

struct SearchTabView: View {
    @Binding var worldClocks: [WorldClock]
    @State private var isShowingPicker = false
    
    var body: some View {
        // Directly embed TimeZonePickerView for the search tab
        TimeZonePickerViewWrapper(worldClocks: $worldClocks)
    }
}

// Precomputed data for a city in the list
struct TimeZoneData: Identifiable {
    let id: String // identifier
    let cityName: String
    let region: String
    /// The city identifier: a time zone's, for the city the zone is named
    /// after, or a `WorldCities` city's.
    let identifier: String
    /// The time zone the city keeps.
    let timeZoneIdentifier: String
    let localizedCityName: String
    let localizedRegion: String
    let groupKey: String
    /// What the search matches besides the city and the country: a time
    /// zone's identifier and its city's other names, or a `WorldCities`
    /// city's part of the world and its other names, and not the zone it's
    /// in.
    let searchTerms: [String]
}

struct CollectionMenuItem: Identifiable {
    let id: UUID
    let name: String
    let isIncluded: Bool
}

// Wrapper to adapt TimeZonePickerView for tab usage
struct TimeZonePickerViewWrapper: View {
    @Binding var worldClocks: [WorldClock]
    @State private var searchText = ""
    @State private var currentDate = Date()
    @State private var collections: [CityCollection] = []
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showWhatsNewLongpressCity") private var showWhatsNewLongpressCity = true
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    // The window's shape, not the tab's: on iPhone Duo the keyboard shortens
    // the tab itself, past what ignoring the safe area gives back
    @Environment(\.isWindowLandscape) private var isLandscape
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    // Precomputed timezone data
    @State private var precomputedTimeZones: [TimeZoneData] = []
    @State private var groupedTimeZones: [String: [TimeZoneData]] = [:]
    @State private var sortedKeys: [String] = []
    
    // Check if current language is Chinese
    private var isChineseLanguage: Bool {
        let languageCode = Locale.current.language.languageCode?.identifier ?? ""
        return languageCode.hasPrefix("zh")
    }
    
    // Get pinyin first letter for Chinese text
    private func getPinyinFirstLetter(_ text: String) -> String {
        // Convert Chinese to pinyin
        if let pinyin = text.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) {
            let firstChar = pinyin.prefix(1).uppercased()
            // Ensure it's a letter, otherwise categorize as "#"
            if firstChar.rangeOfCharacter(from: .letters) != nil {
                return firstChar
            }
        }
        return "#"
    }
    
    // Precompute the data of every city: the ones time zones are named
    // after, then the `WorldCities` that share those zones
    private func precomputeTimeZones() {
        let isChinese = isChineseLanguage
        // A time zone's city the list has stopped offering stays for whoever
        // has it added, to be found and removed like any other
        let addedIdentifiers = Set(worldClocks.map(\.cityIdentifier))
        let timeZoneIdentifiers = TimeZone.knownTimeZoneIdentifiers.filter {
            !WorldCities.unlistedTimeZoneIdentifiers.contains($0) || addedIdentifiers.contains($0)
        }
        let cityIdentifiers = timeZoneIdentifiers + WorldCities.all.map(\.identifier)
        
        let timeZones = cityIdentifiers.compactMap { identifier -> TimeZoneData? in
            // Extract city name from the identifier
            let components = identifier.split(separator: "/")
            guard let firstComponent = components.first, let lastComponent = components.last else { return nil }
            let worldCity = WorldCities.city(for: identifier)
            
            // Replace underscore with space for readability
            let cityName = worldCity?.name ?? lastComponent.replacingOccurrences(of: "_", with: " ")
            
            // English region for search matching, localized region for display
            let (region, localizedRegion) = regionNames(for: identifier)
            
            // Get localized city name
            let localizedCityName = String(localized: String.LocalizationValue(cityName))
            
            // Calculate group key
            let groupKey: String
            if isChinese {
                groupKey = getPinyinFirstLetter(localizedCityName)
            } else {
                let firstChar = cityName.prefix(1).uppercased()
                if firstChar.rangeOfCharacter(from: .letters) != nil {
                    groupKey = firstChar
                } else {
                    groupKey = "#"
                }
            }
            
            return TimeZoneData(
                id: identifier,
                cityName: cityName,
                region: region,
                identifier: identifier,
                timeZoneIdentifier: worldCity?.timeZoneIdentifier ?? identifier,
                localizedCityName: localizedCityName,
                localizedRegion: localizedRegion,
                groupKey: groupKey,
                searchTerms: worldCity.map { [String(firstComponent)] + $0.aliases }
                    ?? [identifier] + WorldCities.otherNames(forTimeZone: identifier)
            )
        }
        .sorted { $0.cityName < $1.cityName }
        
        // Group by key
        let grouped = Dictionary(grouping: timeZones) { $0.groupKey }
        
        // Sort keys
        let sorted = Self.sortedGroupKeys(grouped.keys)
        
        precomputedTimeZones = timeZones
        groupedTimeZones = grouped
        sortedKeys = sorted
    }
    
    // English locale for search matching regardless of device language
    private static let englishLocale = Locale(identifier: "en_US")
    
    // Get country name for timezone: English (for search) + localized (for display).
    // Country codes come from the IANA table; display names from CLDR via Locale,
    // so every zone gets a real country name in every language for free.
    private func regionNames(for identifier: String) -> (english: String, localized: String) {
        guard let code = TimeZoneCountryCodes.countryCode(for: identifier) else {
            // Zones without a country (UTC, GMT)
            return ("Standard Time", String(localized: "Standard Time"))
        }
        
        let english = Self.englishLocale.localizedString(forRegionCode: code) ?? code
        let localized = Locale.current.localizedString(forRegionCode: code) ?? english
        return (english, localized)
    }
    
    // Filter search results using precomputed data
    private var filteredGroupedTimeZones: [String: [TimeZoneData]] {
        if searchText.isEmpty {
            return groupedTimeZones
        } else {
            let filtered = precomputedTimeZones.filter {
                $0.cityName.localizedCaseInsensitiveContains(searchText) ||
                $0.region.localizedCaseInsensitiveContains(searchText) ||
                $0.localizedCityName.localizedCaseInsensitiveContains(searchText) ||
                $0.localizedRegion.localizedCaseInsensitiveContains(searchText) ||
                $0.searchTerms.contains { $0.localizedCaseInsensitiveContains(searchText) }
            }
            return Dictionary(grouping: filtered) { $0.groupKey }
        }
    }
    
    // Sort group keys alphabetically, with "#" last
    private static func sortedGroupKeys(_ keys: some Sequence<String>) -> [String] {
        keys.sorted { key1, key2 in
            if key1 == "#" { return false }
            if key2 == "#" { return true }
            return key1 < key2
        }
    }
    
    /// The widest iPhone's width, for the list column on wider screens.
    private static let maximumColumnWidth: CGFloat = 440

    /// On the open iPhone Duo in landscape the dot map and the city list sit
    /// side by side, instead of the map heading the list. Only at regular
    /// width: the keyboard can leave the folded iPhone Duo's window wider
    /// than it is tall, and switching layouts rebuilds the search field,
    /// which drops the keyboard.
    private var usesSplitLayout: Bool {
        guard #available(iOS 27.1, *), horizontalSizeClass == .regular else { return false }
        return isLandscape
    }

    /// On a wide screen that isn't split (the unfolded iPhone Duo in
    /// portrait) the list keeps to a phone-wide column.
    private var usesPhoneColumn: Bool {
        horizontalSizeClass == .regular && !usesSplitLayout
    }

    /// Every added city highlighted, with the solar terminator curve.
    private var worldMap: some View {
        DotsWorldMapView(
            timeZoneIdentifiers: worldClocks.map(\.cityIdentifier),
            date: currentDate
        )
    }

    /// The split layout's left pane: the map in the middle of the screen,
    /// which a double tap turns into a dotted globe centred on the spot
    /// tapped.
    private var worldMapPane: some View {
        DotsWorldMapGlobeView(
            timeZoneIdentifiers: worldClocks.map(\.cityIdentifier),
            date: currentDate
        )
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .vertical)
    }
    
    var body: some View {
        // Compute filtered data once per body evaluation:
        // the filter walks all timezones, so it must not run per section
        let displayedGroups = filteredGroupedTimeZones
        let displayedKeys = searchText.isEmpty ? sortedKeys : Self.sortedGroupKeys(displayedGroups.keys)
        let selectedIdentifiers = Set(worldClocks.map(\.cityIdentifier))
        
        NavigationStack {
            List {
                // Dots world map, hidden while searching (beside the
                // list instead in the split layout)
                if searchText.isEmpty && !usesSplitLayout {
                    Section {
                        worldMap
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    }
                }
                
                // What's New Section, not shown under the no-results message
                if showWhatsNewLongpressCity && !displayedGroups.isEmpty {
                    Section {
                        HStack(spacing: 16) {
                            Image(systemName: "hand.tap.fill")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .blendMode(.plusLighter)
                                .frame(width: 24, height: 24)
                            
                            Text(String(localized: "Press and hold to view more about the city"))
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                            
                            Spacer()
                            
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 24, height: 24)
                        }
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(Color.black.opacity(0.10))
                                .glassEffect(.regular.interactive(),
                                             in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring()) {
                                showWhatsNewLongpressCity = false
                            }
                            if hapticEnabled {
                                let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
                                impactFeedback.impactOccurred()
                            }
                        }
                    }
                }
                
                ForEach(displayedKeys, id: \.self) { key in
                    Section(header: Text(key)) {
                        ForEach(displayedGroups[key] ?? [], id: \.id) { timeZoneData in
                            TimeZoneCellView(
                                timeZoneData: timeZoneData,
                                isSelected: selectedIdentifiers.contains(timeZoneData.identifier),
                                currentDate: currentDate,
                                use24HourFormat: use24HourFormat,
                                collectionMenuItems: collectionMenuItems(for: timeZoneData.identifier),
                                onToggle: {
                                    toggleClock(cityName: timeZoneData.cityName, identifier: timeZoneData.identifier)
                                },
                                onToggleCollectionMembership: { collectionId in
                                    toggleCityInCollection(
                                        cityName: timeZoneData.cityName,
                                        identifier: timeZoneData.identifier,
                                        collectionId: collectionId
                                    )
                                }
                            )
                        }
                    }
                    .sectionIndexLabel(searchText.isEmpty ? key : nil)
                }
                
                // Earth image at the bottom (only show when not searching)
                if searchText.isEmpty {
                    Section {
                        HStack {
                            Spacer()
                            VStack(spacing: 16) {
                                EarthImageView()
                                Text(String(format: String(localized: "Total %d Cities"), precomputedTimeZones.count))
                                    .font(.system(.caption, design: .monospaced).weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .textCase(.uppercase)
                            }
                            Spacer()
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0))
                    }
                }
            }
//            .listStyle(.plain)
            .listSectionIndexVisibility(searchText.isEmpty ? .visible : .hidden)
            .safeAreaPadding(.bottom, searchText.isEmpty ? 0 : 48)
            // Keeps a margin beside the vertical bar in the split layout
            .verticalBarListMargin(usesSplitLayout ? 20 : 0)
            // In regular width the list drops its side margins; the
            // phone-wide column keeps a phone's, and in the split
            // layout the side at the fold matches the vertical bar's
            .safeAreaPadding(.horizontal, usesPhoneColumn ? 20 : 0)
            .safeAreaPadding(.leading, usesSplitLayout ? 20 : 0)
            .tint(.primary) // A-Z Colour
            // Empty state when no search results. Over the list, not instead
            // of it: swapping the list out rebuilds the search field, which
            // dismisses the keyboard
            .overlay {
                if displayedGroups.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .citySearchField(text: $searchText)
            .besideWorldMap(
                worldMapPane,
                isSplit: usesSplitLayout,
                columnWidth: usesPhoneColumn ? Self.maximumColumnWidth : nil
            )
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Cities")
                            .font(.headline)
                        
                        if !worldClocks.isEmpty {
                            Text(String(format: String(localized: "%d added"), worldClocks.count))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                        }
                    }
                }
            }
        }
        .onAppear {
            currentDate = Date()
            if precomputedTimeZones.isEmpty {
                precomputeTimeZones()
            }
            loadCollections()
        }
        // The names and their groups were worked out in the old language
        .onChange(of: AppLanguage.current) {
            precomputeTimeZones()
        }
        .onReceive(timer) { now in
            let calendar = Calendar.current
            if !calendar.isDate(now, equalTo: currentDate, toGranularity: .minute) {
                currentDate = now
            }
        }
    }
    
    // UserDefaults key for storing world clocks
    private let worldClocksKey = "savedWorldClocks"
    
    private func loadCollections() {
        collections = CollectionsStore.load()
    }
    
    private func collectionMenuItems(for identifier: String) -> [CollectionMenuItem] {
        collections.map { collection in
            CollectionMenuItem(
                id: collection.id,
                name: collection.name,
                isIncluded: collection.cities.contains(where: { $0.cityIdentifier == identifier })
            )
        }
    }
    
    private func ensureClockExists(cityName: String, identifier: String) -> WorldClock {
        if let existing = worldClocks.first(where: { $0.cityIdentifier == identifier }) {
            return existing
        }
        
        let newClock = WorldClock(cityName: cityName, cityIdentifier: identifier)
        worldClocks.append(newClock)
        saveWorldClocks()
        return newClock
    }
    
    private func toggleCityInCollection(cityName: String, identifier: String, collectionId: UUID) {
        var allCollections = CollectionsStore.load()
        
        guard let collectionIndex = allCollections.firstIndex(where: { $0.id == collectionId }) else { return }
        
        if let cityIndex = allCollections[collectionIndex].cities.firstIndex(where: { $0.cityIdentifier == identifier }) {
            allCollections[collectionIndex].cities.remove(at: cityIndex)
        } else {
            let clock = ensureClockExists(cityName: cityName, identifier: identifier)
            allCollections[collectionIndex].cities.append(clock)
        }
        
        CollectionsStore.save(allCollections)
        collections = allCollections
        
        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
    }
    
    // Toggle clock selection
    func toggleClock(cityName: String, identifier: String) {
        // Provide haptic feedback if enabled
        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
        
        withAnimation(.spring(duration: 0.25)) {
            // Check if the same city already exists
            if let index = worldClocks.firstIndex(where: { $0.cityIdentifier == identifier }) {
                // If exists, remove it
                let removedClock = worldClocks.remove(at: index)
                CollectionsStore.removeCity(withId: removedClock.id)
                saveWorldClocks()
                loadCollections()
            } else {
                // If doesn't exist, add it
                let newClock = WorldClock(cityName: cityName, cityIdentifier: identifier)
                worldClocks.append(newClock)
                saveWorldClocks()
            }
        }
    }
    
    // Save world clocks to UserDefaults
    func saveWorldClocks() {
        if let encoded = try? JSONEncoder().encode(worldClocks) {
            UserDefaults.standard.set(encoded, forKey: worldClocksKey)
        }
    }
}

private extension View {
    /// Beside `map` in iPhone Duo landscape, otherwise in a column no wider
    /// than `columnWidth`.
    @ViewBuilder
    func besideWorldMap(_ map: some View, isSplit: Bool, columnWidth: CGFloat?) -> some View {
        if #available(iOS 27.1, *), isSplit {
            ArrangementView {
                map
            } secondary: {
                self
            }
            .arrangementViewStyle(.split.axes(.horizontal))
        } else {
            frame(maxWidth: columnWidth)
                .frame(maxWidth: .infinity)
        }
    }

    /// The city search field, at the bottom of the screen. A search tab
    /// (iOS 26) turns the tab bar into it, but next to the prominent "+" tab
    /// (iOS 27) `searchable` would put it at the top, so it sits above the
    /// tab bar instead.
    @ViewBuilder
    func citySearchField(text: Binding<String>) -> some View {
        let prompt = String(localized: "Cities & Countries")
        if #available(iOS 27.0, *) {
            safeAreaBar(edge: .bottom) {
                BottomSearchField(text: text, prompt: prompt)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
            .scrollDismissesKeyboard(.immediately)
        } else {
            searchable(text: text, prompt: prompt)
                .searchPresentationToolbarBehavior(.avoidHidingContent)
        }
    }
}

/// A search field in a glass capsule, for the bottom of the screen.
private struct BottomSearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.medium))

            TextField(prompt, text: $text)
                .focused($isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()

            if !text.isEmpty {
                Button(String(localized: "Clear"), systemImage: "xmark.circle.fill") {
                    text = ""
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .contentShape(.capsule)
        // Focuses from anywhere in the capsule, not only on the text
        .onTapGesture { isFocused = true }
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

// Individual cell view driven by the parent timestamp
struct TimeZoneCellView: View {
    let timeZoneData: TimeZoneData
    let isSelected: Bool
    let currentDate: Date
    let use24HourFormat: Bool
    let collectionMenuItems: [CollectionMenuItem]
    let onToggle: () -> Void
    let onToggleCollectionMembership: (UUID) -> Void
    @AppStorage("additionalTimeDisplay") private var additionalTimeDisplay = "None"
    @AppStorage("dateStyle") private var dateStyle = "Relative"
    @AppStorage("showSkyDot") private var showSkyDot = true
    private static let formatterCache: NSCache<NSString, DateFormatter> = {
        let cache = NSCache<NSString, DateFormatter>()
        cache.countLimit = 50
        return cache
    }()
    
    var body: some View {
        Button(action: onToggle) {
            HStack {
                HStack (spacing: 16) {
                    // Show checkmark if already added
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3.weight(.bold))
                            .frame(width: 24)
                            .transition(.identity)
                            .id("checkmark-\(timeZoneData.identifier)")
                    } else {
                        Image(systemName: "circle")
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24)
                            .transition(.identity)
                            .id("circle-\(timeZoneData.identifier)")
                    }
                    
                    VStack(alignment: .leading) {
                        Text(timeZoneData.localizedCityName)
                        
                        Text(timeZoneData.localizedRegion)
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    }
                }
                
                Spacer()
                
                // Show current time preview
                HStack(spacing: 8) {
                    if let tz = TimeZone(identifier: timeZoneData.timeZoneIdentifier) {
                        VStack(alignment: .trailing) {
                            Text(currentTime(for: tz))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            
                            if !listAdditionalText.isEmpty || additionalTimeDisplay == "UTC" {
                                Text(listAdditionalText)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .contextMenu {
            if isSelected {
                Button(role: .destructive, action: onToggle) {
                    Label(String(localized: "Delete"), systemImage: "xmark.circle")
                        .tint(.red)
                }
            } else {
                Button(action: onToggle) {
                    Label(String(localized: "Add"), systemImage: "plus.circle")
                }
            }
            
            if !collectionMenuItems.isEmpty {
                Divider()
                
                Menu {
                    ForEach(collectionMenuItems) { collection in
                        Button {
                            onToggleCollectionMembership(collection.id)
                        } label: {
                            if collection.isIncluded {
                                Label(collection.name, systemImage: "checkmark.circle.fill")
                            } else {
                                Text(collection.name)
                            }
                        }
                    }
                } label: {
                    Label(String(localized: "Add to Collection"), systemImage: "folder.badge.plus")
                }
            }
        } preview: {
            TimeZoneSectionPreviewCard(
                cityName: timeZoneData.localizedCityName,
                timeString: currentTime(for: TimeZone(identifier: timeZoneData.timeZoneIdentifier) ?? .current),
                dateString: previewDateString,
                additionalText: previewAdditionalText,
                showAdditionalText: additionalTimeDisplay != "None",
                showSkyDotBadge: showSkyDot && additionalTimeDisplay == "None",
                showSkyBackground: showSkyDot,
                timeZoneIdentifier: timeZoneData.identifier,
                currentDate: currentDate
            )
        }
    }

    private static func formatter(for timeZone: TimeZone, use24HourFormat: Bool) -> DateFormatter {
        let key = "\(timeZone.identifier)_\(use24HourFormat)" as NSString
        if let cached = formatterCache.object(forKey: key) {
            return cached
        }

        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if use24HourFormat {
            formatter.dateFormat = "HH:mm"
        } else {
            formatter.dateFormat = "h:mm a"
            formatter.amSymbol = "am"
            formatter.pmSymbol = "pm"
        }
        formatterCache.setObject(formatter, forKey: key)
        return formatter
    }
    
    // Get current time for timezone (for preview)
    private func currentTime(for timeZone: TimeZone) -> String {
        let formatter = Self.formatter(for: timeZone, use24HourFormat: use24HourFormat)
        return formatter.string(from: currentDate)
    }
    
    private var previewDateString: String {
        let timeZone = TimeZone(identifier: timeZoneData.timeZoneIdentifier) ?? .current
        return currentDate.formattedDate(
            style: dateStyle,
            timeZone: timeZone,
            relativeTo: currentDate
        )
    }
    
    private var listAdditionalText: String {
        let clock = WorldClock(cityName: timeZoneData.cityName, timeZoneIdentifier: timeZoneData.timeZoneIdentifier)
        return additionalText(for: clock)
    }
    
    private var previewAdditionalText: String {
        let previewClock = WorldClock(cityName: timeZoneData.cityName, timeZoneIdentifier: timeZoneData.timeZoneIdentifier)
        return additionalText(for: previewClock)
    }
    
    // AM/PM adds nothing here: the times come with am or pm already.
    private func additionalText(for clock: WorldClock) -> String {
        switch additionalTimeDisplay {
        case "Time Difference":
            return clock.timeDifference
        case "UTC":
            return clock.utcOffset
        default:
            return ""
        }
    }
}

private struct TimeZoneSectionPreviewCard: View {
    let cityName: String
    let timeString: String
    let dateString: String
    let additionalText: String
    let showAdditionalText: Bool
    let showSkyDotBadge: Bool
    let showSkyBackground: Bool
    let timeZoneIdentifier: String
    let currentDate: Date
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if showAdditionalText {
                    if !additionalText.isEmpty {
                        Text(additionalText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .blendMode(.plusLighter)
                    }
                } else if showSkyDotBadge {
                    SkyDotView(
                        date: currentDate,
                        timeZoneIdentifier: timeZoneIdentifier,
                        weatherCondition: nil
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.25), lineWidth: 0.5)
                            .blendMode(.plusLighter)
                    )
                }
                
                Spacer()
                
                Text(dateString)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
            }
            
            HStack(alignment: .lastTextBaseline) {
                Text(cityName)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                Spacer()
                
                Text(timeString)
                    .font(.system(size: 36))
                    .fontWeight(.light)
                    .fontDesign(.rounded)
                    .monospacedDigit()
            }
            .padding(.bottom, -4)
        }
        .frame(width: 320)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background {
            if showSkyBackground {
                SkyBackgroundView(
                    date: currentDate,
                    timeZoneIdentifier: timeZoneIdentifier,
                    weatherCondition: nil
                )
            } else {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(8)
    }
}
