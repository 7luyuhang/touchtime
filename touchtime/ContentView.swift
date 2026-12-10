//
//  ContentView.swift
//  touchtime
//
//  Created by yuhang on 23/09/2025.
//

import SwiftUI

struct ContentView: View {
    private enum MainTab: Hashable {
        case list
        case clock
        case search
    }

    @Environment(CountdownStore.self) private var countdownStore
    @State private var selectedTab: MainTab = .list
    @State private var worldClocks: [WorldClock] = []
    @State private var hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
    private let weatherManager = WeatherManager.shared
    
    // Shared time offset state for HomeView and AnalogClockFullView
    @State private var timeOffset: TimeInterval = 0
    @State private var listShowScrollTimeButtons = false
    @State private var clockShowScrollTimeButtons = false
    // Asks the Clock tab to open its camera, for the Camera Control; the tab clears it
    @State private var clockOpensCamera = false
    // Where the clouds over the top of the open iPhone Duo's sky give out in
    // portrait: the bottom of the List tab's details time card, which the
    // Clock tab's clouds stop at too
    @State private var duoCloudsBottom: CGFloat?
    
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("dateStyle") private var dateStyle = "Relative"
    @AppStorage("firstWeekday") private var firstWeekday = 2
    @AppStorage("useCelsius") private var useCelsius = true
    @AppStorage(WindSpeedUnit.storageKey) private var windSpeedUnit = WindSpeedUnit.kilometersPerHour
    @AppStorage(PressureUnit.storageKey) private var pressureUnit = PressureUnit.millibars
    @AppStorage(CountdownSortOrder.storageKey) private var countdownSortOrder = CountdownSortOrder.newestFirst
    @AppStorage("countdownShowYears") private var countdownShowYears = false
    @AppStorage("countdownShowMonths") private var countdownShowMonths = false
    // Written straight to UserDefaults by every screen that edits collections
    @AppStorage(CollectionsStore.collectionsKey) private var collectionsData = Data()
    
    // UserDefaults key for storing world clocks
    private let worldClocksKey = "savedWorldClocks"

    private var searchTab: some View {
        SearchTabView(worldClocks: $worldClocks)
            .onAppear {
                if hapticEnabled {
                    let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
                    impactFeedback.prepare()
                    impactFeedback.impactOccurred()
                }
            }
    }
    
    var body: some View {
        if hasCompletedOnboarding {
            TabView(selection: $selectedTab) {
            Tab(String(localized: "List"), systemImage: "list.bullet", value: MainTab.list) {
                HomeView(
                    worldClocks: $worldClocks,
                    timeOffset: $timeOffset,
                    showScrollTimeButtons: $listShowScrollTimeButtons,
                    weatherManager: weatherManager,
                    detailPaneTimeCardBottom: $duoCloudsBottom
                )
            }
            
            Tab(String(localized: "Clock"), systemImage: "clock", value: MainTab.clock) {
                AnalogClockFullView(
                    worldClocks: $worldClocks,
                    timeOffset: $timeOffset,
                    showScrollTimeButtons: $clockShowScrollTimeButtons,
                    opensCamera: $clockOpensCamera,
                    weatherManager: weatherManager,
                    cloudsBottom: duoCloudsBottom
                )
            }
            
            if #available(iOS 27.0, *) {
                Tab(String(localized: "Search"), systemImage: "plus", value: MainTab.search, role: .prominent) {
                    searchTab
                }
            } else {
                Tab(String(localized: "Search"), systemImage: "plus", value: MainTab.search, role: .search) {
                    searchTab
                }
            }
            }
            .tabViewStyle(.automatic)
            .onAppear {
                loadWorldClocks()
            }
            .task(priority: .utility) {
                // Let the first Home frame settle before preparing the optional
                // watch preview off the main thread, ahead of either menu entry.
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                await AppleWatchMockupView.preload()
            }
            // The Apple Watch app shows the same cities and collections, in the
            // same date style, with temperatures, wind speeds and pressures in
            // the same units, starts its moon calendar's weeks on the same day,
            // and lists the countdowns in the same order, counted in the same
            // unit
            .onChange(of: worldClocks) { _, clocks in
                WatchSyncManager.shared.sync(clocks: clocks)
            }
            .onChange(of: collectionsData) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: dateStyle) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: firstWeekday) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: useCelsius) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: windSpeedUnit) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: pressureUnit) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: countdownSortOrder) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: countdownShowYears) {
                WatchSyncManager.shared.sync()
            }
            .onChange(of: countdownShowMonths) {
                WatchSyncManager.shared.sync()
            }
            // What was already written out in the old language, when
            // another is picked in About: the city names sent to the Apple
            // Watch app, and the notifications waiting to go off
            .onChange(of: AppLanguage.current) {
                WatchSyncManager.shared.sync()
                HourlyNotificationManager.shared.reschedule()
                CountdownReminderManager.shared.reschedule(for: countdownStore.countdowns)
            }
            // Quick actions (Home Screen icon menu / Spotlight App Shortcuts)
            // land on the List tab, where HomeView presents the matching sheet;
            // the Camera Control lands on the Clock tab, which opens its camera.
            // The publisher also delivers the pending value on subscription,
            // which covers cold launches.
            .onReceive(QuickActionsManager.shared.$pendingAction) { action in
                guard let action else { return }
                selectedTab = action == .camera ? .clock : .list
                DispatchQueue.main.async {
                    QuickActionsManager.shared.pendingAction = nil
                    switch action {
                    case .setAlarm:
                        NotificationCenter.default.post(name: .quickActionSetAlarm, object: nil)
                    case .setTimer:
                        NotificationCenter.default.post(name: .quickActionSetTimer, object: nil)
                    case .countdown:
                        NotificationCenter.default.post(name: .quickActionCountdown, object: nil)
                    case .camera:
                        clockOpensCamera = true
                    }
                }
            }
            // A countdown shared from another phone opens in the New
            // Countdown editor, over whatever is on screen. Delivered on
            // subscription too, for a file that opened the app.
            .onReceive(SharedCountdownInbox.shared.$received) { received in
                guard let received else { return }
                DispatchQueue.main.async {
                    SharedCountdownInbox.shared.received = nil
                    SharedCountdownInbox.present(received, addingTo: countdownStore)
                }
            }
        } else {
            NavigationStack {
                OnboardingView(
                    hasCompletedOnboarding: $hasCompletedOnboarding,
                    weatherManager: weatherManager
                )
            }
        }
    }
    
    // Load world clocks from UserDefaults
    func loadWorldClocks() {
        if let data = UserDefaults.standard.data(forKey: worldClocksKey),
           let decoded = try? JSONDecoder().decode([WorldClock].self, from: data) {
            worldClocks = decoded
        } else {
            // If no saved data, use default clocks
            worldClocks = WorldClockData.defaultClocks
            saveWorldClocks()
        }
    }
    
    // Save world clocks to UserDefaults
    func saveWorldClocks() {
        if let encoded = try? JSONEncoder().encode(worldClocks) {
            UserDefaults.standard.set(encoded, forKey: worldClocksKey)
        }
    }
}
