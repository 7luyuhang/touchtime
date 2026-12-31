//
//  HomeView.swift
//  touchtime
//
//  Created on 23/09/2025.
//

import SwiftUI
import Combine
import UIKit
import EventKit
import EventKitUI
import WeatherKit

// Data struct for city time adjustment sheet
struct CityTimeAdjustmentData: Identifiable {
    let id = UUID()
    let cityName: String
    let timeZoneIdentifier: String
}

struct HomeView: View {
    struct DeletedCitySnapshot {
        struct CollectionPosition {
            let collectionId: UUID
            let cityIndex: Int
        }

        let clock: WorldClock
        let worldClockIndex: Int
        let collectionPositions: [CollectionPosition]
    }

    /// Pinned countdown whose card is being shared as an image, with the
    /// scrubbed time at the tap so the share screen shows that moment.
    struct CountdownShareData: Identifiable {
        let id = UUID()
        let item: CountdownItem
        let now: Date
    }

    @Binding var worldClocks: [WorldClock]
    @Binding var timeOffset: TimeInterval
    @Binding var showScrollTimeButtons: Bool
    @ObservedObject var weatherManager: WeatherManager
    @ObservedObject var googleMeet = GoogleMeetManager.shared
    @State var currentDate = Date()
    @State var showingRenameAlert = false
    @State var renamingClockId: UUID? = nil
    @State var newClockName = ""
    @State var originalClockName = ""
    @State var showingTimerRenameAlert = false
    @State var newTimerName = ""
    @State var showShareSheet = false
    @State var showSettingsSheet = false
    @State var showLifetimeStore = false
    @State var showLifetimePromo = false
    @State var eventStore = EKEventStore()
    @State var showEventEditor = false
    @State var eventToEdit: EKEvent?
    @State var scheduleForTimeZone: String = TimeZone.current.identifier
    @State var showSunriseSunsetSheet = false
    @State var selectedTimeZone: String = ""
    // What the selected city's place is looked up by, beside its time zone
    @State var selectedCityIdentifier: String?
    @State var selectedCityName: String = ""
    // iPhone Duo landscape: the list and a city's details side by side
    @Environment(\.isWindowLandscape) private var isLandscape
    // City shown in the detail pane; nil means the local time
    @State var detailPaneCityId: UUID? = nil
    // Bottom of the detail pane's time card when stacked above the list, in
    // global coordinates. The clouds of the sky behind the panes stop there,
    // and the Clock tab's.
    @Binding var detailPaneTimeCardBottom: CGFloat?
    // The same beside the list, where the clouds also stop at the detail
    // pane's trailing edge, the fold, both in global coordinates
    @State private var sideBySideTimeCardBottom: CGFloat?
    @State private var detailPaneTrailing: CGFloat?
    // Bottom of the detail pane when stacked above the list, in global
    // coordinates: the fold, over which the sky fades back in
    @State private var detailPaneBottom: CGFloat?
    @State var showArrangeListSheet = false
    @State var showSetAlarmSheet = false
    @State var showSetTimerSheet = false
    @State var showStopwatchRecordsSheet = false
    @State var showCountdownSheet = false
    @State var focusTimeCity: FocusTimeCity?
    @State var showFocusTimeOnboarding = false
    // Whether the app was opened with Home there, rather than on its own
    // onboarding, with Home only coming after that
    @State var hasBeenOpened = false
    // Pinned countdowns show their preview below the home timer; the shared
    // store is observed, so pins toggled inside the countdown sheet update
    // the cards immediately.
    @Environment(CountdownStore.self) var countdownStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) var scenePhase
    // Countdown being edited after tapping its pinned card on Home.
    @State var editingHomeCountdown: CountdownItem? = nil
    // Pinned countdown being shared as an image from its card's context menu.
    @State var countdownShareData: CountdownShareData? = nil
    // Pinned countdowns folded into a stack from a card's context menu;
    // tapping the stack unfolds them. Saved, so they stay folded after
    // the app is quit.
    @AppStorage("homeCountdownStackCollapsed") var isCountdownStackCollapsed = false
    @State var showComplicationsSheet = false
    @State var showWidgetIntroSheet = false
    @State var showAppleWatchIntroSheet = false
    @State var showEarthView = false
    @State var showSunCompass = false
    @State var cityTimeAdjustmentData: CityTimeAdjustmentData? = nil
    // City card being shared as an image from its context menu.
    @State var cityShareData: CityShareData? = nil
    @State var showCalendarPermissionAlert = false
    
    // Collection management
    @State var collections: [CityCollection] = []
    @State var selectedCollectionId: UUID? = nil
    @State var recentlyDeletedCity: DeletedCitySnapshot? = nil
    @AppStorage("selectedCollectionId") var savedSelectedCollectionId: String = ""
    
    @AppStorage("use24HourFormat") var use24HourFormat = false
    @AppStorage("showLocalTime") var showLocalTime = true
    @AppStorage("showSkyDot") var showSkyDot = true
    @AppStorage("hapticEnabled") var hapticEnabled = true
    @AppStorage("defaultEventDuration") var defaultEventDuration: Double = 3600 // Default 1 hour in seconds
    @AppStorage("selectedCalendarIdentifier") var selectedCalendarIdentifier: String = ""
    @AppStorage("addMeetLinkToEvents") var addMeetLinkToEvents = false
    @AppStorage("availableTimeEnabled") private var availableTimeEnabled = false
    @AppStorage("hasLifetimeAccess") var hasLifetimeAccess = false
    @AppStorage("showWeather") var showWeather = false
    @AppStorage("showAnalogClock") var showAnalogClock = false
    @AppStorage("analogClockShowScale") private var analogClockShowScale = false
    @AppStorage("showSunPosition") var showSunPosition = false
    @AppStorage("showWeatherCondition") var showWeatherCondition = false
    @AppStorage("showTemperatureIndicator") var showTemperatureIndicator = false
    @AppStorage("showTemperatureRange") var showTemperatureRange = false
    @AppStorage("showUVIndex") var showUVIndex = false
    @AppStorage("showWindDirection") var showWindDirection = false
    @AppStorage("showWindSpeed") var showWindSpeed = false
    @AppStorage("showPressure") var showPressure = false
    @AppStorage("showSunAzimuth") var showSunAzimuth = false
    @AppStorage("showMoonAzimuth") var showMoonAzimuth = false
    @AppStorage("showMoonSunAzimuth") var showMoonSunAzimuth = false
    @AppStorage("showSunriseSunset") var showSunriseSunset = false
    @AppStorage("showDaylight") var showDaylight = false
    @AppStorage("showTimeOverlay") var showTimeOverlay = false
    @AppStorage("showSolarCurve") var showSolarCurve = false
    @AppStorage("solarCurveShowSun") private var solarCurveShowSun = false
    @AppStorage("showWhatsNewSwipeAdjust") var showWhatsNewSwipeAdjust = true
    @AppStorage("showWhatsNewFocusTime") var showWhatsNewFocusTime = true
    @AppStorage("showShakeToResetTip") var showShakeToResetTip = false
    @AppStorage("hasTriggeredShakeToResetTip") var hasTriggeredShakeToResetTip = false
    @AppStorage("showTimeZoneUpdatedTip") var showTimeZoneUpdatedTip = false
    @AppStorage("lastKnownTimeZoneIdentifier") var lastKnownTimeZoneIdentifier = ""
    // Pacing of the Unlock All Features sheet, see showLifetimePromoIfDue()
    @AppStorage("lifetimePromoStartTime") var lifetimePromoStartTime: Double = 0
    @AppStorage("lifetimePromoLastShownTime") var lifetimePromoLastShownTime: Double = 0
    @AppStorage("lifetimePromoShownCount") var lifetimePromoShownCount = 0
    @AppStorage("homeTimerConfiguredSeconds") var homeTimerConfiguredSeconds = 0
    @AppStorage("homeTimerEndDateEpoch") var homeTimerEndDateEpoch: Double = 0
    @AppStorage("homeTimerCompletionHandled") var homeTimerCompletionHandled = false
    @AppStorage("homeTimerPaused") var homeTimerPaused = false
    @AppStorage("homeTimerPausedRemainingSeconds") var homeTimerPausedRemainingSeconds = 0
    @AppStorage("homeTimerAlarmID") var homeTimerAlarmIDRawValue = ""
    @AppStorage("homeTimerName") var homeTimerName = ""
    @AppStorage("homeStopwatchStartEpoch") var homeStopwatchStartEpoch: Double = 0
    @AppStorage("homeStopwatchAccumulatedSeconds") var homeStopwatchAccumulatedSeconds: Double = 0
    @AppStorage("homeStopwatchLapsData") var homeStopwatchLapsData = Data()
    
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    // UserDefaults key for storing world clocks
    let worldClocksKey = "savedWorldClocks"
    let collectionsKey = "savedCityCollections"
    
    var effectiveShowWeatherCondition: Bool {
        showWeatherCondition
    }

    var effectiveShowTemperatureIndicator: Bool {
        hasLifetimeAccess && showTemperatureIndicator
    }

    private var effectiveShowTemperatureRange: Bool {
        hasLifetimeAccess && showTemperatureRange
    }

    var effectiveShowUVIndex: Bool {
        hasLifetimeAccess && showUVIndex
    }

    var effectiveShowWindDirection: Bool {
        hasLifetimeAccess && showWindDirection
    }

    private var effectiveShowWindSpeed: Bool {
        hasLifetimeAccess && showWindSpeed
    }

    private var effectiveShowPressure: Bool {
        hasLifetimeAccess && showPressure
    }

    private var effectiveShowMoonAzimuth: Bool {
        hasLifetimeAccess && showMoonAzimuth
    }

    private var effectiveShowMoonSunAzimuth: Bool {
        hasLifetimeAccess && showMoonSunAzimuth
    }

    private var effectiveShowDaylight: Bool {
        hasLifetimeAccess && showDaylight
    }

    private var effectiveShowTimeOverlay: Bool {
        hasLifetimeAccess && showTimeOverlay && availableTimeEnabled
    }

    var complicationOptions: ComplicationDisplayOptions {
        ComplicationDisplayOptions(
            showAnalogClock: showAnalogClock,
            analogClockShowScale: analogClockShowScale,
            showSunPosition: showSunPosition,
            showWeatherCondition: effectiveShowWeatherCondition,
            showTemperatureIndicator: effectiveShowTemperatureIndicator,
            showTemperatureRange: effectiveShowTemperatureRange,
            showUVIndex: effectiveShowUVIndex,
            showWindDirection: effectiveShowWindDirection,
            showWindSpeed: effectiveShowWindSpeed,
            showPressure: effectiveShowPressure,
            showSunAzimuth: showSunAzimuth,
            showMoonAzimuth: effectiveShowMoonAzimuth,
            showMoonSunAzimuth: effectiveShowMoonSunAzimuth,
            showSunriseSunset: showSunriseSunset,
            showDaylight: effectiveShowDaylight,
            showTimeOverlay: effectiveShowTimeOverlay,
            showSolarCurve: showSolarCurve,
            solarCurveShowSun: solarCurveShowSun
        )
    }
    
    /// On the unfolded iPhone Duo a city's details share the screen with the
    /// list instead of opening as a sheet: side by side in landscape, and
    /// stacked in portrait, flat or partially open, the details above the
    /// fold and the list below it. Only at regular width: the keyboard can
    /// leave the folded iPhone Duo's window wider than it is tall.
    /// And only at regular height: the largest iPhones are as wide in
    /// landscape, which they turn to under Focus Time.
    var splitAxis: Axis? {
        guard #available(iOS 27.1, *), horizontalSizeClass == .regular, verticalSizeClass == .regular else { return nil }
        return isLandscape ? .horizontal : .vertical
    }

    var usesSplitLayout: Bool {
        splitAxis != nil
    }

    /// The city in the detail pane: the tapped row while it's still listed,
    /// otherwise the first row.
    var detailPaneCity: (name: String, timeZoneIdentifier: String, cityIdentifier: String)? {
        if let cityId = detailPaneCityId,
           let clock = displayedClocks.first(where: { $0.id == cityId }) {
            return (getLocalizedCityName(for: clock), clock.timeZoneIdentifier, clock.cityIdentifier)
        }
        if showLocalTime {
            return (String(localized: "Local"), TimeZone.current.identifier, TimeZone.current.identifier)
        }
        if let clock = displayedClocks.first {
            return (getLocalizedCityName(for: clock), clock.timeZoneIdentifier, clock.cityIdentifier)
        }
        return nil
    }

    /// The city Focus Time opens with: the one whose details are up, in the
    /// detail pane or the sheet, or without them, where no city stands out, the
    /// first row's.
    private var cityForFocusTime: FocusTimeCity {
        let showsDetails = usesSplitLayout || showSunriseSunsetSheet
        let detailsClock = showsDetails ? displayedClocks.first { $0.id == detailPaneCityId } : nil
        return FocusTimeCity(detailsClock ?? (showLocalTime ? nil : displayedClocks.first))
    }

    /// Opens Focus Time. It doesn't follow the detail pane from then on, nor
    /// close as folding the iPhone Duo takes that away.
    func showFocusTime() {
        focusTimeCity = cityForFocusTime
    }

    /// Says what Focus Time is for, once, as the app is opened. Not right after
    /// the app's own onboarding, nor over what a quick action brought up: it's
    /// left for the next time then.
    func showFocusTimeOnboardingIfPossible() {
        guard hasBeenOpened, !isPresentingAnything else { return }
        showWhatsNewFocusTime = false
        showFocusTimeOnboarding = true
    }

    var body: some View {
        Group {
            // One arrangement whether or not the details are beside the list:
            // without them their pane takes no room, and folding the iPhone
            // Duo takes the pane away instead of building the list anew
            if #available(iOS 27.1, *) {
                ArrangementView {
                    if usesSplitLayout {
                        cityDetailPane
                    } else {
                        Color.clear
                            .splitArrangementLayoutRatio(0)
                    }
                } secondary: {
                    homeContent
                }
                .arrangementViewStyle(.split.axes(splitAxis == .horizontal ? .horizontal : .vertical))
                // Stacked even at compact height, as in landscape under Focus
                // Time: where it can't stack the panes, the split keeps only
                // the first, and the list would go
                .environment(\.verticalSizeClass, .regular)
                // Not shortened by the keyboard: stacked above it the panes
                // don't fit, and the split drops the list, along with the
                // alert whose text field brought the keyboard up
                .ignoresSafeArea(.keyboard, edges: usesSplitLayout ? .bottom : [])
                .background {
                    if usesSplitLayout {
                        splitSkyBackground(showsClouds: true)
                    }
                }
                .overlay { skyOverFold }
                // The clouds behind both panes, too
                .weatherPaused(focusTimeCity != nil || showFocusTimeOnboarding)
            } else {
                homeContent
            }
        }
        // The detail pane takes over from the details sheet, though not from
        // under Focus Time, which would close along with it
        .onChange(of: usesSplitLayout && focusTimeCity == nil) { _, showsDetailPane in
            if showsDetailPane {
                showSunriseSunsetSheet = false
            }
        }
        // Not with the list's sheets: switching layouts would close it and
        // open it again, and it's to stay up as the iPhone Duo folds. Over the
        // details sheet it's that which presents it
        .fullScreenCover(item: Binding(
            get: { showSunriseSunsetSheet ? nil : focusTimeCity },
            set: { focusTimeCity = $0 }
        )) { city in
            FocusTimeView(city: city, worldClocks: worldClocks)
                .environmentObject(weatherManager)
        }
        // Not with the list's sheets either, so it stays up as the iPhone Duo
        // is turned
        .fullScreenCover(isPresented: $showLifetimeStore) {
            NavigationStack {
                LifetimeStoreView()
            }
        }
        // Here as well, since Focus Time opens over them
        .sheet(isPresented: $showSunriseSunsetSheet) {
            detailsSheet
        }
        .sheet(isPresented: $showFocusTimeOnboarding) {
            FocusTimeOnboardingSheet(city: cityForFocusTime, worldClocks: worldClocks)
                .environmentObject(weatherManager)
        }
    }

    /// The widest iPhone's width, for the list column on wider screens.
    private static let maximumColumnWidth: CGFloat = 440

    /// On a wide screen without the details beside it (the unfolded iPhone
    /// Duo in portrait, flat or partially open) the list and Slide to Adjust
    /// keep to a phone-wide column.
    var usesPhoneColumn: Bool {
        horizontalSizeClass == .regular && splitAxis != .horizontal
    }

    // Fades in from 20% of the way across the window to full at 80%.
    // Smoothstep opacity ramp: a linear one shows hard bands where the fade
    // starts and ends
    private static let splitSkyFadeStops: [Gradient.Stop] = (0...8).map { step in
        let progress = Double(step) / 8
        return .init(color: .black.opacity(progress * progress * (3 - 2 * progress)), location: 0.2 + progress * 0.6)
    }

    /// Where the clouds over the top of the details give out, in global
    /// coordinates: the bottom of their time card, and beside the list the
    /// fold as well. Nil until the pane is laid out.
    private var detailPaneCloudsEdges: (bottom: CGFloat, trailing: CGFloat?)? {
        if splitAxis == .horizontal {
            guard let sideBySideTimeCardBottom, let detailPaneTrailing else { return nil }
            return (sideBySideTimeCardBottom, detailPaneTrailing)
        }
        return detailPaneTimeCardBottom.map { ($0, nil) }
    }

    /// Behind both panes: the detail pane city's sky, fading in from under
    /// the list to full strength on the left, or at the top when stacked.
    private func splitSkyBackground(showsClouds: Bool) -> some View {
        ZStack {
            Color(UIColor.systemGroupedBackground)

            if showSkyDot, let city = detailPaneCity {
                let cloudsEdges = detailPaneCloudsEdges
                TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                    SkyBackgroundView(
                        date: currentDate.addingTimeInterval(timeOffset),
                        timeZoneIdentifier: city.cityIdentifier,
                        weatherCondition: showWeather ? weatherManager.weatherData[city.cityIdentifier]?.condition : nil,
                        // The details get the details sheet's clouds: over their
                        // top, down to the time card, and beside the list no
                        // further across than the details
                        showClouds: showsClouds && cloudsEdges != nil,
                        cloudVariation: city.name,
                        cloudScale: SunriseSunsetSheet.cloudScale,
                        cloudsBottom: cloudsEdges?.bottom,
                        cloudsTrailing: cloudsEdges?.trailing,
                        appliesCardChrome: false,
                        // Full screen, like the Clock tab's sky
                        starCount: 150,
                        starsMotion: StarsView.Motion(timeOffset: timeOffset, timeZoneIdentifier: city.cityIdentifier)
                    )
                }
                .mask {
                    LinearGradient(
                        stops: Self.splitSkyFadeStops,
                        startPoint: splitAxis == .vertical ? .bottom : .trailing,
                        endPoint: splitAxis == .vertical ? .top : .leading
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    /// Stacked above the list, the details dissolve into the sky toward the
    /// fold by the sky fading back in over them. Fading them out instead would
    /// composite them on their own first, out of reach of the sky their text
    /// and cards blend with.
    @ViewBuilder
    private var skyOverFold: some View {
        if splitAxis == .vertical, let detailPaneBottom {
            // The clouds give out at the time card, well above the fold
            splitSkyBackground(showsClouds: false)
                .fadesInAboveFold(at: detailPaneBottom)
                // Gone at once when the iPhone turns: fading out, it would
                // keep its stacked sky over the side-by-side panes
                .transition(.identity)
        }
    }

    @ViewBuilder
    private var cityDetailPane: some View {
        if let city = detailPaneCity {
            TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                SunriseSunsetSheet(
                    cityName: city.name,
                    timeZoneIdentifier: city.timeZoneIdentifier,
                    cityIdentifier: city.cityIdentifier,
                    initialDate: currentDate,
                    timeOffset: timeOffset,
                    splitAxis: splitAxis,
                    // Above the list its cards line up with the list's: they sit
                    // 16pt inside this column, the list's 20pt inside its own
                    columnWidth: usesPhoneColumn ? Self.maximumColumnWidth - 8 : nil,
                    onTimeCardBottomChanged: { bottom in
                        if splitAxis == .vertical {
                            detailPaneTimeCardBottom = bottom
                        } else {
                            sideBySideTimeCardBottom = bottom
                        }
                    },
                    onTimeCardTap: showFocusTime
                )
            }
            .environmentObject(weatherManager)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .global).maxY + proxy.safeAreaInsets.bottom
            } action: { bottom in
                if splitAxis == .vertical {
                    detailPaneBottom = bottom
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .global).maxX + proxy.safeAreaInsets.trailing
            } action: { trailing in
                if splitAxis == .horizontal {
                    detailPaneTrailing = trailing
                }
            }
        } else {
            Color(UIColor.systemGroupedBackground)
                .ignoresSafeArea()
        }
    }

    /// The tapped city's details, where there's no detail pane.
    private var detailsSheet: some View {
        TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
            SunriseSunsetSheet(
                cityName: selectedCityName,
                timeZoneIdentifier: selectedTimeZone,
                cityIdentifier: selectedCityIdentifier,
                initialDate: currentDate,
                timeOffset: timeOffset,
                onTimeCardTap: showFocusTime
            )
        }
        // Before Focus Time, whose own weather keeps moving
        .weatherPaused(focusTimeCity != nil)
        .fullScreenCover(item: $focusTimeCity) { city in
            FocusTimeView(city: city, worldClocks: worldClocks)
        }
        .environmentObject(weatherManager)
    }

    private var homeContent: some View {
        NavigationStack {
            homeScreen
                // Navigation Title
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .scrollEdgeEffectStyle(.soft, for: .top)
                // Next to the details pane everything in the list's bar brings
                // its own glass
                .scrollEdgeEffectHidden(usesSplitLayout, for: .top)
                .toolbar { homeToolbar }
                // Before the sheets and covers, whose own weather keeps moving
                .weatherPaused(isCoveredByPresentation)
                // Kept as separate steps: as a single expression the compiler
                // needs many seconds to type-check this chain
                .apply(handlingEvents)
                .apply(handlingRequests)
                .apply(presentingAlerts)
                .apply(presentingCitySheets)
                .apply(presentingToolSheets)
                .apply(presentingAppSheets)
        }
    }

    private var homeScreen: some View {
        ZStack(alignment: .bottom) {
            ShakeDetectorView {
                withAnimation(.spring()) {
                    restoreLastDeletedCity()
                }
            }
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            
            // Blank View
            if displayedClocks.isEmpty && !showLocalTime && !hasConfiguredHomeTimer && !homeStopwatch.hasStarted && !hasPinnedCountdowns {
                emptyState
            } else {
                homeList
            }
            
            // Scroll Time View - Hide when renaming or when there's no content to display
            if !showingRenameAlert && !(displayedClocks.isEmpty && !showLocalTime) {
                scrollTimeBar
            }
        }
        .frame(maxWidth: usesPhoneColumn ? Self.maximumColumnWidth : nil)
        .frame(maxWidth: .infinity)
        .background(homeBackground)
        
        // Animations
        .animation(.spring(), value: showingRenameAlert)
        .animation(.spring(), value: worldClocks)
        .animation(.spring(), value: showSkyDot)
        .animation(.spring(), value: showLocalTime)
        .animation(.spring(), value: hasLifetimeAccess && availableTimeEnabled)
        .animation(.spring(), value: showWhatsNewSwipeAdjust)
        .animation(.spring(), value: showShakeToResetTip)
        .animation(.spring(), value: showTimeZoneUpdatedTip)
        .animation(.snappy(), value: selectedCollectionId) // Collection Animation
        
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .verticalBarBottomInset()
        // Lets the split's sky background show through the stack
        .containerBackground(usesSplitLayout ? .clear : Color(UIColor.systemGroupedBackground), for: .navigation)
    }

    private var homeBackground: some View {
        ZStack {
            // Base system background. Beside the detail pane the split's
            // sky background shows through instead
            if !usesSplitLayout {
                Color(UIColor.systemGroupedBackground)
                    .ignoresSafeArea()
            }
            
            // Sky Background Effect for System Time
            if showLocalTime && showSkyDot && !usesSplitLayout {
                VStack {
                    LocalSkyGlowBackground(
                        currentDate: $currentDate,
                        timeOffset: $timeOffset,
                        weatherManager: weatherManager
                    )
                    
                    Spacer()
                }
                .ignoresSafeArea()
            }
        }
    }

    private var scrollTimeBar: some View {
        ScrollTimeView(
            timeOffset: $timeOffset,
            showButtons: $showScrollTimeButtons,
            worldClocks: $worldClocks,
            enableDoubleTapExpandedControls: true,
            onAlarmTap: {
                showSetAlarmSheet = true
            },
            onTimerTap: {
                showSetTimerSheet = true
            },
            onCountdownTap: {
                showCountdownSheet = true
            },
            onStopwatchTap: {
                showStopwatchRecordsSheet = true
            },
            onFocusTimeTap: {
                showFocusTime()
            }
        )
            .padding(.horizontal)
            .padding(.bottom, 8)
            .transition(.blurReplace())
    }
}

private extension View {
    /// Hands the view to `transform`, so a long modifier chain can be split
    /// into methods.
    func apply<Modified: View>(_ transform: (Self) -> Modified) -> Modified {
        transform(self)
    }
}
