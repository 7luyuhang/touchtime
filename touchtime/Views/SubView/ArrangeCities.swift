//
//  ArrangeListView.swift
//  touchtime
//
//  Created on 28/10/2025.
//

import SwiftUI

struct ArrangeListView: View {
    @Binding var worldClocks: [WorldClock]
    @Binding var showSheet: Bool
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("showLocalTime") private var showLocalTimeInHome = true
    @AppStorage("customLocalName") private var customLocalName = ""
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showWhatsNewLongpressCollection") private var showWhatsNewLongpressCollection = true
    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    
    let currentDate: Date
    let timeOffset: TimeInterval
    
    // Pinned countdowns can be added to collections like cities; the
    // shared store is the source of truth, collections only keep their IDs.
    @Environment(CountdownStore.self) private var countdownStore
    
    // Collection management
    @State private var collections: [CityCollection] = []
    @State private var showAddCollectionAlert = false
    @State private var newCollectionName = ""
    @State private var showCopyToCitiesMenu: WorldClock?
    @State private var expandedCollections: Set<UUID> = []
    @State private var showRenameCollectionAlert = false
    @State private var collectionToRename: CityCollection?
    @State private var renameCollectionName = ""
    @State private var showLifetimeStore = false
    
    // UserDefaults key for storing world clocks
    private let worldClocksKey = "savedWorldClocks"
    private let collectionsKey = "savedCityCollections"
    
    // Free users can keep up to this many collections; more requires
    // lifetime access
    private static let freeCollectionLimit = 3
    
    var hasReachedFreeCollectionLimit: Bool {
        !hasLifetimeAccess && collections.count >= Self.freeCollectionLimit
    }
    
    // Get local city name from timezone
    var localCityName: String {
        let identifier = TimeZone.current.identifier
        let components = identifier.split(separator: "/")
        let cityName: String
        if components.count >= 2 {
            cityName = components.last!.replacingOccurrences(of: "_", with: " ")
        } else {
            cityName = identifier
        }
        // Return localized city name
        return String(localized: String.LocalizationValue(cityName))
    }
    
    // Format time for display
    func formatTime(for timeZone: TimeZone) -> String {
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
        
        let adjustedDate = currentDate.addingTimeInterval(timeOffset)
        return formatter.string(from: adjustedDate).lowercased()
    }
    
    // Save world clocks to UserDefaults
    func saveWorldClocks() {
        if let encoded = try? JSONEncoder().encode(worldClocks) {
            UserDefaults.standard.set(encoded, forKey: worldClocksKey)
        }
    }
    
    // Save collections to UserDefaults
    func saveCollections() {
        if let encoded = try? JSONEncoder().encode(collections) {
            UserDefaults.standard.set(encoded, forKey: collectionsKey)
        }
    }
    
    // Load collections from UserDefaults
    func loadCollections() {
        if let data = UserDefaults.standard.data(forKey: collectionsKey),
           let decoded = try? JSONDecoder().decode([CityCollection].self, from: data) {
            collections = decoded
        }
    }
    
    // Add new collection
    func addCollection() {
        guard !newCollectionName.isEmpty else { return }
        let newCollection = CityCollection(name: newCollectionName)
        collections.append(newCollection)
        saveCollections()
        newCollectionName = ""
        
        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
        }
    }
    
    // Check if city is in collection
    func isCityInCollection(city: WorldClock, collectionId: UUID) -> Bool {
        if let collection = collections.first(where: { $0.id == collectionId }) {
            return collection.cities.contains(where: { $0.cityName == city.cityName && $0.timeZoneIdentifier == city.timeZoneIdentifier })
        }
        return false
    }
    
    // Copy city to collection
    func copyCityToCollection(city: WorldClock, collectionId: UUID) {
        if let index = collections.firstIndex(where: { $0.id == collectionId }) {
            // Check if city already exists in collection
            if !collections[index].cities.contains(where: { $0.cityName == city.cityName && $0.timeZoneIdentifier == city.timeZoneIdentifier }) {
                collections[index].cities.append(city)
                saveCollections()
                
                if hapticEnabled {
                    let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                    impactFeedback.impactOccurred()
                }
            }
        }
    }
    
    // Remove city from collection
    func removeCityFromCollection(city: WorldClock, collectionId: UUID) {
        if let collectionIndex = collections.firstIndex(where: { $0.id == collectionId }),
           let cityIndex = collections[collectionIndex].cities.firstIndex(where: { $0.id == city.id }) {
            collections[collectionIndex].cities.remove(at: cityIndex)
            saveCollections()
            
            if hapticEnabled {
                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                impactFeedback.impactOccurred()
            }
        }
    }
    
    // Delete collection
    func deleteCollection(at offsets: IndexSet) {
        collections.remove(atOffsets: offsets)
        saveCollections()
        
        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
        }
    }
    
    // Delete single collection
    func deleteSingleCollection(collection: CityCollection) {
        if let index = collections.firstIndex(where: { $0.id == collection.id }) {
            collections.remove(at: index)
            saveCollections()
            
            if hapticEnabled {
                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                impactFeedback.impactOccurred()
            }
        }
    }
    
    // Rename collection
    func renameCollection() {
        guard let collection = collectionToRename,
              !renameCollectionName.isEmpty else { return }
        
        if let index = collections.firstIndex(where: { $0.id == collection.id }) {
            collections[index].name = renameCollectionName
            saveCollections()
            
            if hapticEnabled {
                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                impactFeedback.impactOccurred()
            }
        }
        
        renameCollectionName = ""
        collectionToRename = nil
    }
    
    // MARK: - Pinned Countdowns
    
    // Reference "now" (current time plus the Slide to Adjust offset), so the
    // dates shown here match the Home cards
    var adjustedNow: Date {
        currentDate.addingTimeInterval(timeOffset)
    }
    
    // Pinned countdowns in the order Home shows them, as dragged in the
    // Pinned Countdowns section
    var pinnedCountdowns: [CountdownItem] {
        countdownStore.pinnedCountdowns(at: adjustedNow)
    }
    
    // Pinned countdowns that were added to the collection
    func pinnedCountdowns(in collection: CityCollection) -> [CountdownItem] {
        pinnedCountdowns.filter { collection.contains(countdownId: $0.id) }
    }
    
    // Cities plus pinned countdowns, i.e. the rows the collection expands to
    func itemCount(in collection: CityCollection) -> Int {
        collection.cities.count + pinnedCountdowns(in: collection).count
    }
    
    // Check if countdown is in collection
    func isCountdownInCollection(countdown: CountdownItem, collectionId: UUID) -> Bool {
        if let collection = collections.first(where: { $0.id == collectionId }) {
            return collection.contains(countdownId: countdown.id)
        }
        return false
    }
    
    // Add countdown to collection
    func addCountdownToCollection(countdown: CountdownItem, collectionId: UUID) {
        if let index = collections.firstIndex(where: { $0.id == collectionId }) {
            // Check if countdown already exists in collection
            if !collections[index].contains(countdownId: countdown.id) {
                collections[index].countdownIds.append(countdown.id)
                saveCollections()
                
                if hapticEnabled {
                    let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                    impactFeedback.impactOccurred()
                }
            }
        }
    }
    
    // Remove countdown from collection
    func removeCountdownFromCollection(countdown: CountdownItem, collectionId: UUID) {
        if let collectionIndex = collections.firstIndex(where: { $0.id == collectionId }),
           let countdownIndex = collections[collectionIndex].countdownIds.firstIndex(of: countdown.id) {
            collections[collectionIndex].countdownIds.remove(at: countdownIndex)
            saveCollections()
            
            if hapticEnabled {
                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                impactFeedback.impactOccurred()
            }
        }
    }
    
    // Next occurrence of the countdown, shown where city rows show their
    // time; the year is left out while the date falls in the current year
    func countdownDateText(for countdown: CountdownItem) -> Text {
        let targetDate = countdown.effectiveTargetDate(at: adjustedNow)
        if Calendar.current.isDate(targetDate, equalTo: adjustedNow, toGranularity: .year) {
            return Text(targetDate, format: .dateTime.month().day())
        }
        return Text(targetDate, format: .dateTime.year().month().day())
    }
    
    // Sort cities from West to East (by longitude, smallest to largest)
    func sortCitiesWestToEast() {
        worldClocks.sort { clock1, clock2 in
            let coords1 = TimeZoneCoordinates.getCoordinate(for: clock1.cityIdentifier)
            let coords2 = TimeZoneCoordinates.getCoordinate(for: clock2.cityIdentifier)
            return (coords1?.longitude ?? 0) < (coords2?.longitude ?? 0)
        }
        saveWorldClocks()
        
        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
        }
    }
    
    // Sort cities from East to West (by longitude, largest to smallest)
    func sortCitiesEastToWest() {
        worldClocks.sort { clock1, clock2 in
            let coords1 = TimeZoneCoordinates.getCoordinate(for: clock1.cityIdentifier)
            let coords2 = TimeZoneCoordinates.getCoordinate(for: clock2.cityIdentifier)
            return (coords1?.longitude ?? 0) > (coords2?.longitude ?? 0)
        }
        saveWorldClocks()
        
        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
        }
    }
    
    // Sort cities by how close their wall-clock time is to the local time,
    // wrapping around midnight so e.g. UTC+14 counts as 2h from UTC-10
    func sortCitiesByClosestTimeZone() {
        let now = currentDate.addingTimeInterval(timeOffset)
        let localOffset = TimeZone.current.secondsFromGMT(for: now)
        let secondsPerDay = 24 * 3600
        
        func distanceFromLocal(_ clock: WorldClock) -> Int {
            guard let timeZone = TimeZone(identifier: clock.timeZoneIdentifier) else { return .max }
            let diff = abs(timeZone.secondsFromGMT(for: now) - localOffset) % secondsPerDay
            return min(diff, secondsPerDay - diff)
        }
        
        worldClocks.sort { distanceFromLocal($0) < distanceFromLocal($1) }
        saveWorldClocks()
        
        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
        }
    }
    
    var body: some View {
        NavigationStack {
            List {
                if !collections.isEmpty && showWhatsNewLongpressCollection {
                    Section {
                        HStack(spacing: 16) {
                            Image(systemName: "hand.tap.fill")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .blendMode(.plusLighter)
                                .frame(width: 24, height: 24)
                            
                            Text(String(localized: "Press and hold a collection for more actions"))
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
                                showWhatsNewLongpressCollection = false
                            }
                            if hapticEnabled {
                                let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
                                impactFeedback.impactOccurred()
                            }
                        }
                    }
                }
                
                // Collections Section
                Section {
                    if collections.isEmpty {
                        // Empty state - prompt to create collection
                        Button {
                            showAddCollectionAlert = true
                            if hapticEnabled {
                                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                impactFeedback.impactOccurred()
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "plus.circle")
                                    .font(.title)
                                    .foregroundStyle(.secondary)
                                
                                VStack (alignment: .leading) {
                                    Text("Create Collection")
                                        .font(.headline)
                                    Text("Organize your time in collection")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .blendMode(.plusLighter)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(Color.black.opacity(0.20))
                                .glassEffect(.clear.interactive(),
                                             in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                        )
                    } else {
                        ForEach(collections) { collection in
                            DisclosureGroup(
                                isExpanded: Binding(
                                    get: { 
                                        // Disable expansion if collection has no cities or countdowns
                                        guard itemCount(in: collection) > 0 else { return false }
                                        return expandedCollections.contains(collection.id) 
                                    },
                                    set: { isExpanding in
                                        // Prevent expansion if collection has no cities or countdowns
                                        guard itemCount(in: collection) > 0 else { return }
                                        if isExpanding {
                                            expandedCollections.insert(collection.id)
                                        } else {
                                            expandedCollections.remove(collection.id)
                                        }
                                    }
                                )
                            ) {
                                // Pinned Countdowns in Collection (always above the cities, in the
                                // Pinned Countdowns section's order, not reorderable on their own)
                                ForEach(pinnedCountdowns(in: collection)) { countdown in
                                    HStack {
                                        Text(countdown.title)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        
                                        Spacer()
                                        
                                        countdownDateText(for: countdown)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .moveDisabled(true)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            withAnimation {
                                                removeCountdownFromCollection(countdown: countdown, collectionId: collection.id)
                                            }
                                        } label: {
                                            Label("", systemImage: "xmark.circle")
                                        }
                                    }
                                }
                                
                                // Cities in Collection
                                ForEach(collection.cities) { city in
                                    HStack {
                                        Text(city.localizedCityName)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        
                                        Spacer()
                                        
                                        if let timeZone = TimeZone(identifier: city.timeZoneIdentifier) {
                                            Text(formatTime(for: timeZone))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                        
                                        // Drag hint
                                        Image(systemName: "line.3.horizontal")
                                            .font(.title3)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            withAnimation {
                                                removeCityFromCollection(city: city, collectionId: collection.id)
                                            }
                                        } label: {
                                            Label("", systemImage: "xmark.circle")
                                        }
                                    }
                                }
                                .onMove { source, destination in
                                    if let index = collections.firstIndex(where: { $0.id == collection.id }) {
                                        collections[index].cities.move(fromOffsets: source, toOffset: destination)
                                        saveCollections()
                                        
                                        if hapticEnabled {
                                            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                            impactFeedback.impactOccurred()
                                        }
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(collection.name)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(itemCount(in: collection))")
                                        .foregroundStyle(.secondary)
                                    
                                    // Drag hint, once there's more than one to order
                                    if collections.count > 1 {
                                        Image(systemName: "line.3.horizontal")
                                            .font(.title3)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(Rectangle())
                                .contextMenu {
                                    Button(role:.confirm) {
                                        collectionToRename = collection
                                        renameCollectionName = collection.name
                                        showRenameCollectionAlert = true
                                    } label: {
                                        Label(String(localized: "Rename"), systemImage: "pencil.tip.crop.circle")
                                    }
                                    Menu {
                                        Button(role: .destructive) {
                                            deleteSingleCollection(collection: collection)
                                        } label: {
                                            Label(String(localized: "Confirm Delete"), systemImage: "checkmark.circle.badge.xmark")
                                        }
                                    } label: {
                                        Label(String(localized: "Delete"), systemImage: "xmark.circle")
                                    }
                                }
                            }
                        }
                        // Sets the order of the collections in Home's menu and
                        // on Apple Watch
                        .onMove { source, destination in
                            collections.move(fromOffsets: source, toOffset: destination)
                            saveCollections()
                            
                            if hapticEnabled {
                                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                impactFeedback.impactOccurred()
                            }
                        }
                    }
                } header: {
                    if !collections.isEmpty {
                        Text("Collections")
                    }
                }
                
                // Pinned Countdowns Section: same row design as All Cities;
                // dragging sets the order of the countdown cards on Home
                if !pinnedCountdowns.isEmpty {
                    Section {
                        ForEach(pinnedCountdowns) { countdown in
                            HStack(spacing: 12) {
                                // Plus icon for collection selection
                                if !collections.isEmpty {
                                    Menu {
                                        Section(String(localized: "Add to Collection")) {
                                            ForEach(collections) { collection in
                                                Button {
                                                    if isCountdownInCollection(countdown: countdown, collectionId: collection.id) {
                                                        removeCountdownFromCollection(countdown: countdown, collectionId: collection.id)
                                                    } else {
                                                        addCountdownToCollection(countdown: countdown, collectionId: collection.id)
                                                    }
                                                } label: {
                                                    if isCountdownInCollection(countdown: countdown, collectionId: collection.id) {
                                                        Label(collection.name, systemImage: "checkmark.circle")
                                                    } else {
                                                        Text(collection.name)
                                                    }
                                                }
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "plus.circle")
                                            .font(.title3)
                                    }
                                    .tint(.secondary)
                                }
                                
                                // Countdown title
                                Text(countdown.title)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                
                                Spacer()
                                
                                // Target date
                                countdownDateText(for: countdown)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                
                                // Drag hint, once there's more than one to order
                                if pinnedCountdowns.count > 1 {
                                    Image(systemName: "line.3.horizontal")
                                        .font(.title3)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .deleteDisabled(true)
                        }
                        .onMove { source, destination in
                            var reordered = pinnedCountdowns
                            reordered.move(fromOffsets: source, toOffset: destination)
                            countdownStore.pinnedOrder = reordered.map(\.id)
                            if hapticEnabled {
                                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                impactFeedback.prepare()
                                impactFeedback.impactOccurred()
                            }
                        }
                    } header: {
                        Text("Pinned Countdowns")
                    } footer: {
                        let countdownCount = pinnedCountdowns.count
                        if countdownCount > 1 {
                            Text(String(format: String(localized: "%d countdowns pinned."), countdownCount))
                        } else {
                            Text(String(format: String(localized: "%d countdown pinned."), countdownCount))
                        }
                    }
                }
                
                // City Time Section
                Section {
                    // Local Time Section
                    if showLocalTimeInHome {
                        Section {
                            HStack {
                                // City name
                                Text(String(localized: "Local"))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                
                                Spacer()
                                
                                // Time
                                HStack(spacing: 6) {
                                    Image(systemName: "location.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    
                                    Text(formatTime(for: TimeZone.current))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .deleteDisabled(true)
                            .moveDisabled(true)
                        }
                    }
                    
                    // World Clocks Section (All Cities)
                    if !showLocalTimeInHome && worldClocks.isEmpty {
                        HStack {
                            Spacer()
                            Text(String(localized: "No Cities"))
                                .foregroundStyle(.secondary)
                            Spacer()}
                    }
                    
                    ForEach(worldClocks) { clock in
                        HStack(spacing: 12) {
                            // Plus icon for collection selection
                            if !collections.isEmpty {
                                Menu {
                                    Section(String(localized: "Add to Collection")) {
                                        ForEach(collections) { collection in
                                            Button {
                                                if isCityInCollection(city: clock, collectionId: collection.id) {
                                                    removeCityFromCollection(city: clock, collectionId: collection.id)
                                                } else {
                                                    copyCityToCollection(city: clock, collectionId: collection.id)
                                                }
                                            } label: {
                                                if isCityInCollection(city: clock, collectionId: collection.id) {
                                                    Label(collection.name, systemImage: "checkmark.circle")
                                                } else {
                                                    Text(collection.name)
                                                }
                                            }
                                        }
                                    }
                                } label: {
                                    Image(systemName: "plus.circle")
                                        .font(.title3)
                                }
                                .tint(.secondary)
                            }
                            
                            // City name
                            Text(clock.localizedCityName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            
                            Spacer()
                            
                            // Time
                            if let timeZone = TimeZone(identifier: clock.timeZoneIdentifier) {
                                Text(formatTime(for: timeZone))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            
                            // Drag hint
                            Image(systemName: "line.3.horizontal")
                                .font(.title3)
                                .foregroundStyle(.tertiary)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                withAnimation {
                                    worldClocks.removeAll { $0.id == clock.id }
                                    // From the collections too, in this screen's
                                    // own copy of them: the next save here would
                                    // undo a change made through `CollectionsStore`
                                    for index in collections.indices {
                                        collections[index].cities.removeAll { $0.id == clock.id }
                                    }
                                }
                                saveWorldClocks()
                                saveCollections()
                                if hapticEnabled {
                                    let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                    impactFeedback.impactOccurred()
                                }
                            } label: {
                                Label("", systemImage: "xmark.circle")
                            }
                        }
                    }
                    .onMove { source, destination in
                        worldClocks.move(fromOffsets: source, toOffset: destination)
                        saveWorldClocks()
                        if hapticEnabled {
                            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                            impactFeedback.prepare()
                            impactFeedback.impactOccurred()
                        }
                    }
                } header: {
                    HStack {
                        Text("All Cities")
                        Spacer()
                        if worldClocks.count >= 2 {
                            Menu {
                                Section(String(localized: "Sort by")) {
                                    Button {
                                        sortCitiesEastToWest()
                                    } label: {
                                        Label(String(localized: "East to West"), systemImage: "arrow.left")
                                    }

                                    Button {
                                        sortCitiesWestToEast()
                                    } label: {
                                        Label(String(localized: "West to East"), systemImage: "arrow.right")
                                    }

                                    // Sorting against the local time only makes
                                    // sense while the home list shows it
                                    if showLocalTimeInHome {
                                        Button {
                                            sortCitiesByClosestTimeZone()
                                        } label: {
                                            Label(String(localized: "Close to Local"), systemImage: "location.fill.viewfinder")
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.subheadline.weight(.medium))
                                    .tint(.primary)
                            }
                        }
                    }
                } footer: {
                    let cityCount = worldClocks.count
                    if cityCount > 1 {
                        Text(String(format: String(localized: "%d cities added."), cityCount))
                    } else {
                        Text(String(format: String(localized: "%d city added."), cityCount))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .listStyle(.insetGrouped)
            .navigationTitle("Arrange")
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onAppear {
                loadCollections()
            }
            
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if hasReachedFreeCollectionLimit {
                            showLifetimeStore = true
                            if hapticEnabled {
                                let notificationFeedback = UINotificationFeedbackGenerator()
                                notificationFeedback.notificationOccurred(.error)
                            }
                        } else {
                            showAddCollectionAlert = true
                            if hapticEnabled {
                                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                impactFeedback.impactOccurred()
                            }
                        }
                    } label: {
                        Image(systemName: hasReachedFreeCollectionLimit ? "lock.fill" : "plus")
                    }
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .confirm) {
                        if hapticEnabled {
                            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                            impactFeedback.impactOccurred()
                        }
                        showSheet = false
                    } label: {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.white)
                    }
                }
            }
            .alert(String(localized: "New Collection"), isPresented: $showAddCollectionAlert) {
                TextField(String(localized: "Collection Name"), text: $newCollectionName)
                Button(String(localized: "Cancel"), role: .cancel) {
                    newCollectionName = ""
                }
                Button(String(localized: "Add")) {
                    addCollection()
                }
                .disabled(newCollectionName.isEmpty)
            } message: {
                Text(String(localized: "Enter a name for your new collection"))
            }
            .alert(String(localized: "Rename Collection"), isPresented: $showRenameCollectionAlert) {
                TextField(String(localized: "Collection Name"), text: $renameCollectionName)
                Button(String(localized: "Cancel"), role: .cancel) {
                    renameCollectionName = ""
                    collectionToRename = nil
                }
                Button(String(localized: "Rename")) {
                    renameCollection()
                }
                .disabled(renameCollectionName.isEmpty)
            } message: {
                Text(String(localized: "Enter a new name for your collection"))
            }
            .fullScreenCover(isPresented: $showLifetimeStore) {
                NavigationStack {
                    LifetimeStoreView()
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}
