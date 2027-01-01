//
//  AnalogClockFullView.swift
//  touchtime
//
//  Created on 28/11/2025.
//

import SwiftUI
import Combine
import UIKit
import AVFoundation
import AVKit
import CoreHaptics
import WeatherKit
import TipKit
import Photos

struct AnalogClockFullView: View {
    // Regular width (the unfolded iPhone Duo, either way up): the clock, and
    // Slide to Adjust under it, stop at about a phone's width, leaving the
    // rest of the space to the digital time above and the controls below
    private static let maximumClockWidth: CGFloat = 400
    // Slide to Adjust draws its bar and buttons 5pt in from each side, so it
    // takes 10pt more to line them up with the tab bar's edges
    static let maximumControlsWidth: CGFloat = maximumClockWidth + 10
    // The folded iPhone Duo's screen is short for its width: the clock shrinks
    // so the digits above it and the controls below each keep at least this
    private static let foldedMinimumSectionHeight: CGFloat = 110
    // Slide to Adjust is 52pt tall and 8pt off the bottom
    private static let slideToAdjustHeight: CGFloat = 60
    // On the open iPhone Duo in portrait, between the face circle and Slide
    // to Adjust under it
    private static let gapAboveSlideToAdjust: CGFloat = 16
    // Open flat in portrait, the iPhone Duo's clock grows up past the fold,
    // and the digits above it keep at least this, from the top of the screen:
    // the navigation bar, the digits and what's under them, and the page dots
    private static let flatMinimumDigitsPaneHeight: CGFloat = 300

    @Binding var worldClocks: [WorldClock]
    @Binding var timeOffset: TimeInterval
    @Binding var showScrollTimeButtons: Bool
    /// Set by the Camera Control to open the camera; cleared once handled
    @Binding var opensCamera: Bool
    @ObservedObject var weatherManager: WeatherManager
    /// Where the clouds over the top of the open iPhone Duo's sky give out in
    /// portrait, in global coordinates: the bottom of the List tab's details
    /// time card, so both tabs' clouds stop at the same height. Nil until the
    /// List tab has shown its details there.
    let cloudsBottom: CGFloat?
    @State private var currentDate = Date()
    @State private var selectedCityId: UUID? = nil // nil means Local is selected
    @State private var showDetailsSheet = false
    @State private var showMoonPhaseView = false
    @State private var showShareSheet = false
    @State private var showArrangeListSheet = false
    @State private var showSetAlarmSheet = false
    @State private var showSetTimerSheet = false
    @State private var showStopwatchRecordsSheet = false
    @State private var showCountdownSheet = false
    @State private var showFocusTime = false
    @State private var showWidgetIntroSheet = false
    @State private var showAppleWatchIntroSheet = false
    @State private var showSettingsSheet = false
    @State private var showLifetimeStore = false
    @State private var collections: [CityCollection] = []
    @State private var selectedCollectionId: UUID? = nil
    @State private var showTimeInsteadOfCityName = false
    @State private var showTimeAdjustmentSheet = false
    @State private var selectedDisplayPage: DigitalTimeDisplayView.DisplayPage = {
        if UserDefaults.standard.double(forKey: "homeStopwatchStartEpoch") > 0 {
            return .stopwatch
        }
        return UserDefaults.standard.integer(forKey: "homeTimerConfiguredSeconds") > 0 ? .timer : .time
    }()
    @State private var isCameraBackgroundEnabled = false
    @State private var isCameraPreparing = false
    @State private var activeCameraRequestId = UUID()
    @State private var cameraToggleTask: Task<Void, Never>? = nil
    @State private var cameraWarmupTask: Task<Void, Never>? = nil
    @State private var showCameraPermissionAlert = false
    @State private var cameraAlertTitle = ""
    @State private var cameraAlertMessage = ""
    @State private var isCaptureButtonHidden = false
    /// The Camera Control or a volume button is held down
    @State private var isHardwareButtonPressed = false
    @State private var staticCameraFrame: UIImage?
    @State private var cameraPreviewFilter: CameraPreviewFilter = .standard
    @StateObject private var cameraSessionController = CameraSessionController()
    /// The window is wider than tall: the open iPhone Duo in landscape
    @Environment(\.isWindowLandscape) private var isLandscape
    /// The iPhone Duo is open flat, rather than partially open: in portrait
    /// the clock then grows up past the fold
    @Environment(\.isHingeFullyOpen) private var isHingeFullyOpen
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("showLocalTime") private var showLocalTime = true
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showWeather") private var showWeather = false
    @AppStorage("useCelsius") private var useCelsius = true
    @AppStorage("showSkyDot") private var showSkyDot = true
    @AppStorage("continuousScrollMode") private var continuousScrollMode = true
    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    @AppStorage("selectedCollectionId") private var savedSelectedCollectionId: String = ""
    @AppStorage("additionalTimeDisplay") private var additionalTimeDisplay = "None"
    @AppStorage("homeTimerConfiguredSeconds") private var homeTimerConfiguredSeconds = 0
    @AppStorage("homeTimerEndDateEpoch") private var homeTimerEndDateEpoch: Double = 0
    @AppStorage("homeTimerCompletionHandled") private var homeTimerCompletionHandled = false
    @AppStorage("homeTimerPaused") private var homeTimerPaused = false
    @AppStorage("homeTimerPausedRemainingSeconds") private var homeTimerPausedRemainingSeconds = 0
    @AppStorage("homeTimerAlarmID") private var homeTimerAlarmIDRawValue = ""
    @AppStorage("homeTimerName") private var homeTimerName = ""
    @AppStorage("homeStopwatchStartEpoch") private var homeStopwatchStartEpoch: Double = 0
    @AppStorage("homeStopwatchAccumulatedSeconds") private var homeStopwatchAccumulatedSeconds: Double = 0
    @AppStorage("homeStopwatchLapsData") private var homeStopwatchLapsData = Data()
    @AppStorage("stopwatchLapHandColor") private var stopwatchLapHandColor: StopwatchLapHandColor = .cyan
    
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @State private var homeTimerResetAnimationTrigger = 0
    @State private var homeTimerResetAnimationFromSeconds = 0
    @State private var isTimerCircleAdjusting = false
    @State private var showingTimerRenameAlert = false
    @State private var newTimerName = ""

    // Get displayed clocks based on selected collection
    private var displayedClocks: [WorldClock] {
        if let collectionId = selectedCollectionId,
           let collection = collections.first(where: { $0.id == collectionId }) {
            return collection.cities
        }
        return worldClocks
    }

    // Current collection name for display
    private var currentCollectionName: String {
        if let collectionId = selectedCollectionId,
           let collection = collections.first(where: { $0.id == collectionId }) {
            return collection.name
        }
        return String(localized: "All Cities")
    }

    private var toolbarTitleText: String {
        if selectedCollectionId == nil {
            return selectedCityName
        }
        return currentCollectionName
    }

    private var shouldShowToolbarTitle: Bool {
        !toolbarTitleText.isEmpty
    }
    
    // Get selected city name
    private var selectedCityName: String {
        // Return empty when no local time and no cities
        if displayedClocks.isEmpty && !showLocalTime {
            return ""
        }
        if let cityId = selectedCityId,
           let city = displayedClocks.first(where: { $0.id == cityId }) {
            return city.localizedCityName
        }
        return String(localized: "Local")
    }
    
    // Get selected timezone
    private var selectedTimeZone: TimeZone {
        if let cityId = selectedCityId,
           let city = displayedClocks.first(where: { $0.id == cityId }),
           let timeZone = TimeZone(identifier: city.timeZoneIdentifier) {
            return timeZone
        }
        return TimeZone.current
    }

    // What the selected city's place is looked up by: its weather and sky,
    // the sun and the stars over it
    private var selectedCityIdentifier: String {
        if let cityId = selectedCityId,
           let city = displayedClocks.first(where: { $0.id == cityId }) {
            return city.cityIdentifier
        }
        return TimeZone.current.identifier
    }

    private func loadCollections() {
        collections = CollectionsStore.load()

        if let uuid = UUID(uuidString: savedSelectedCollectionId),
           collections.contains(where: { $0.id == uuid }) {
            selectedCollectionId = uuid
        } else {
            selectedCollectionId = nil
            if !savedSelectedCollectionId.isEmpty {
                savedSelectedCollectionId = ""
            }
        }
    }

    private func saveSelectedCollection() {
        savedSelectedCollectionId = selectedCollectionId?.uuidString ?? ""
    }

    private func ensureValidSelectedCity(in clocks: [WorldClock]) {
        if let cityId = selectedCityId,
           !clocks.contains(where: { $0.id == cityId }) {
            selectedCityId = showLocalTime ? nil : clocks.first?.id
            return
        }

        if !showLocalTime && selectedCityId == nil {
            selectedCityId = clocks.first?.id
        }
    }

    private func selectCollection(_ collectionId: UUID?) {
        selectedCollectionId = collectionId
        saveSelectedCollection()
        ensureValidSelectedCity(in: displayedClocks)
        triggerMenuHaptic()
    }

    private func cycleToNextCollection() {
        guard !collections.isEmpty else { return }

        if let currentId = selectedCollectionId,
           let currentIndex = collections.firstIndex(where: { $0.id == currentId }) {
            let nextIndex = (currentIndex + 1) % collections.count
            selectCollection(collections[nextIndex].id)
        } else {
            selectCollection(collections.first?.id)
        }
    }

    private func weatherConditionForSky(at timeZoneIdentifier: String) -> WeatherCondition? {
        guard showWeather else { return nil }
        return weatherManager.weatherData[timeZoneIdentifier]?.condition
    }

    private var selectedAdditionalTimeText: String {
        switch additionalTimeDisplay {
        case "Time Difference":
            let selectedOffset = selectedTimeZone.secondsFromGMT()
            let localOffset = TimeZone.current.secondsFromGMT()
            let differenceSeconds = selectedOffset - localOffset
            let differenceHours = differenceSeconds / 3600
            if differenceHours == 0 {
                return ""
            } else if differenceHours > 0 {
                return String(format: String(localized: "+%d hours"), differenceHours)
            } else {
                return String(format: String(localized: "%d hours"), differenceHours)
            }
        case "UTC":
            let offsetSeconds = selectedTimeZone.secondsFromGMT()
            let offsetHours = offsetSeconds / 3600
            if offsetHours == 0 {
                return "UTC +0"
            } else if offsetHours > 0 {
                return "UTC +\(offsetHours)"
            } else {
                return "UTC \(offsetHours)"
            }
        default:
            return ""
        }
    }

    private var hasConfiguredHomeTimer: Bool {
        homeTimerConfiguredSeconds > 0
    }

    private var homeTimerDisplayName: String {
        let trimmedName = homeTimerName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName.isEmpty ? String(localized: "Timer") : trimmedName
    }

    private var homeTimerAlarmID: UUID? {
        UUID(uuidString: homeTimerAlarmIDRawValue)
    }

    private var homeTimerEndDate: Date? {
        guard homeTimerEndDateEpoch > 0 else { return nil }
        return Date(timeIntervalSince1970: homeTimerEndDateEpoch)
    }

    private func homeTimerRemainingFromEndDate(at date: Date) -> Int {
        guard let endDate = homeTimerEndDate else {
            return 0
        }

        let remaining = Int(ceil(endDate.timeIntervalSince(date)))
        return max(remaining, 0)
    }

    private func homeTimerRemainingSeconds(at date: Date) -> Int {
        guard hasConfiguredHomeTimer else {
            return 0
        }

        if homeTimerPaused {
            return max(0, min(homeTimerPausedRemainingSeconds, 59 * 60 + 59))
        }

        return homeTimerRemainingFromEndDate(at: date)
    }

    private func startHomeTimer(
        durationSeconds: Int,
        startPaused: Bool = false,
        requestAlarmAuthorization: Bool = true
    ) {
        let clampedDuration = min(max(durationSeconds, 1), 59 * 60 + 59)
        homeTimerConfiguredSeconds = clampedDuration

        if startPaused {
            homeTimerEndDateEpoch = 0
            homeTimerPaused = true
            homeTimerPausedRemainingSeconds = clampedDuration
        } else {
            homeTimerEndDateEpoch = Date().addingTimeInterval(TimeInterval(clampedDuration)).timeIntervalSince1970
            homeTimerPaused = false
            homeTimerPausedRemainingSeconds = 0
        }

        homeTimerCompletionHandled = false

        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }

        refreshHomeTimerAlarm(
            requestAuthorization: requestAlarmAuthorization
        )
    }

    private func handleHomeTimerTap() {
        guard hasConfiguredHomeTimer else {
            if hapticEnabled {
                let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                impactFeedback.prepare()
                impactFeedback.impactOccurred()
            }
            showSetTimerSheet = true
            return
        }

        let remaining = homeTimerRemainingSeconds(at: Date())
        if remaining == 0 {
            startHomeTimer(durationSeconds: homeTimerConfiguredSeconds)
            return
        }

        if homeTimerPaused {
            let secondsToResume = max(1, min(homeTimerPausedRemainingSeconds, 59 * 60 + 59))
            homeTimerEndDateEpoch = Date().addingTimeInterval(TimeInterval(secondsToResume)).timeIntervalSince1970
            homeTimerPaused = false
            homeTimerPausedRemainingSeconds = 0
            homeTimerCompletionHandled = false
            refreshHomeTimerAlarm(requestAuthorization: true)
        } else {
            homeTimerPausedRemainingSeconds = remaining
            homeTimerPaused = true
            homeTimerEndDateEpoch = 0
            refreshHomeTimerAlarm(requestAuthorization: false)
        }

        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
    }

    private func resetHomeTimer() {
        guard hasConfiguredHomeTimer else { return }
        homeTimerResetAnimationFromSeconds = homeTimerRemainingSeconds(at: Date())
        homeTimerResetAnimationTrigger += 1
        startHomeTimer(
            durationSeconds: homeTimerConfiguredSeconds,
            startPaused: homeTimerPaused,
            requestAlarmAuthorization: !homeTimerPaused
        )
    }

    private var isHomeTimerRunning: Bool {
        !homeTimerPaused && homeTimerRemainingSeconds(at: Date()) > 0
    }

    private func renameHomeTimer() {
        newTimerName = homeTimerName.trimmingCharacters(in: .whitespacesAndNewlines)
        showingTimerRenameAlert = true

        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
    }

    private func saveHomeTimerName() {
        let trimmedName = newTimerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousName = homeTimerName
        withAnimation(.smooth(duration: 0.25)) {
            homeTimerName = trimmedName
        }
        newTimerName = ""

        // Keep the Timer Recents entry for this timer in sync with the latest name
        RecentTimerStore.renameMatching(
            durationSeconds: homeTimerConfiguredSeconds,
            oldName: RecentTimerStore.normalizedName(previousName),
            newName: RecentTimerStore.normalizedName(trimmedName)
        )

        refreshHomeTimerAlarm(requestAuthorization: false)
    }

    private func clearHomeTimer() {
        homeTimerConfiguredSeconds = 0
        homeTimerEndDateEpoch = 0
        homeTimerCompletionHandled = false
        homeTimerPaused = false
        homeTimerPausedRemainingSeconds = 0
        homeTimerName = ""
        refreshHomeTimerAlarm(requestAuthorization: false)

        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
    }

    private func timerPlayPauseSymbol(at date: Date) -> String {
        let remaining = homeTimerRemainingSeconds(at: date)
        return (homeTimerPaused || remaining == 0) ? "play.fill" : "pause.fill"
    }

    private func timerPlayPauseTitle(at date: Date) -> String {
        if timerPlayPauseSymbol(at: date) == "pause.fill" {
            return String(localized: "Pause")
        }
        let clampedConfigured = min(max(homeTimerConfiguredSeconds, 0), 59 * 60 + 59)
        let clampedPausedRemaining = min(max(homeTimerPausedRemainingSeconds, 0), 59 * 60 + 59)
        let canResumeProgress = homeTimerPaused
            && clampedConfigured > 0
            && clampedPausedRemaining > 0
            && clampedPausedRemaining < clampedConfigured
        return canResumeProgress ? String(localized: "Resume") : String(localized: "Start")
    }

    private func isTimerInStartState(at date: Date) -> Bool {
        // Allow scroll-to-configure when starting from empty state (00:00).
        if homeTimerConfiguredSeconds == 0 { return true }
        guard timerPlayPauseSymbol(at: date) == "play.fill" else { return false }
        let clampedConfigured = min(max(homeTimerConfiguredSeconds, 0), 59 * 60 + 59)
        let clampedPausedRemaining = min(max(homeTimerPausedRemainingSeconds, 0), 59 * 60 + 59)
        let canResumeProgress = homeTimerPaused
            && clampedConfigured > 0
            && clampedPausedRemaining > 0
            && clampedPausedRemaining < clampedConfigured
        return !canResumeProgress
    }

    /// Turns the timer by whole minutes on its dial, which goes round past 0
    /// either way: on from 59 to 0, and back from 0 to 59.
    @discardableResult
    private func adjustHomeTimerConfiguredSeconds(by deltaSeconds: Int) -> Bool {
        guard deltaSeconds != 0 else { return false }
        // A duration with seconds stops at the next whole minute in the
        // direction of the turn, so the hand can always land on 0
        let turnedMinutes = (Double(homeTimerConfiguredSeconds + deltaSeconds) / 60)
            .rounded(deltaSeconds > 0 ? .down : .up)
        let newMinutes = (Int(turnedMinutes) % 60 + 60) % 60
        let newConfigured = newMinutes * 60
        guard newConfigured != homeTimerConfiguredSeconds else { return false }
        homeTimerConfiguredSeconds = newConfigured
        // 00:00 leaves no timer, so nothing to pause
        homeTimerPaused = newConfigured > 0
        homeTimerPausedRemainingSeconds = newConfigured
        homeTimerEndDateEpoch = 0
        homeTimerCompletionHandled = false
        refreshHomeTimerAlarm(requestAuthorization: false)
        return true
    }

    private func restoreHomeTimerStateIfNeeded() {
        defer {
            refreshHomeTimerAlarm(requestAuthorization: false)
        }

        if !homeTimerAlarmIDRawValue.isEmpty, homeTimerAlarmID == nil {
            homeTimerAlarmIDRawValue = ""
        }

        let clampedConfiguredSeconds = min(max(homeTimerConfiguredSeconds, 0), 59 * 60 + 59)
        if clampedConfiguredSeconds != homeTimerConfiguredSeconds {
            homeTimerConfiguredSeconds = clampedConfiguredSeconds
        }

        guard clampedConfiguredSeconds > 0 else {
            homeTimerEndDateEpoch = 0
            homeTimerCompletionHandled = false
            homeTimerPaused = false
            homeTimerPausedRemainingSeconds = 0
            return
        }

        if homeTimerPaused {
            let clampedPausedRemaining = min(max(homeTimerPausedRemainingSeconds, 0), 59 * 60 + 59)
            if clampedPausedRemaining != homeTimerPausedRemainingSeconds {
                homeTimerPausedRemainingSeconds = clampedPausedRemaining
            }
            if homeTimerPausedRemainingSeconds == 0 {
                homeTimerPausedRemainingSeconds = clampedConfiguredSeconds
            }
            homeTimerEndDateEpoch = 0
            homeTimerCompletionHandled = homeTimerPausedRemainingSeconds == 0
            return
        }

        if homeTimerEndDateEpoch <= 0 {
            homeTimerEndDateEpoch = Date().addingTimeInterval(TimeInterval(clampedConfiguredSeconds)).timeIntervalSince1970
            homeTimerCompletionHandled = false
            return
        }

        let remaining = homeTimerRemainingFromEndDate(at: Date())
        if remaining == 0 {
            // The timer ran out while this view was away: still count that run
            if !homeTimerCompletionHandled {
                recordHomeTimerCompletion()
            }
        } else {
            homeTimerCompletionHandled = false
        }
    }

    /// Marks the current run as finished, counting it once towards the
    /// usage count of its Recents entry.
    private func recordHomeTimerCompletion() {
        RecentTimerStore.recordCompletion(
            durationSeconds: homeTimerConfiguredSeconds,
            name: RecentTimerStore.normalizedName(homeTimerName)
        )
        homeTimerCompletionHandled = true
    }

    private func refreshHomeTimerAlarm(
        requestAuthorization: Bool
    ) {
        Task {
            await HomeTimerAlarm.refresh(requestAuthorization: requestAuthorization)
        }
    }

    private func handleHomeTimerTick(at now: Date) {
        guard hasConfiguredHomeTimer, !homeTimerPaused else { return }

        let remaining = homeTimerRemainingSeconds(at: now)
        if remaining == 0 {
            guard !homeTimerCompletionHandled else { return }
            recordHomeTimerCompletion()

            if hapticEnabled {
                let notificationFeedback = UINotificationFeedbackGenerator()
                notificationFeedback.prepare()
                notificationFeedback.notificationOccurred(.success)
            }
        } else if homeTimerCompletionHandled {
            homeTimerCompletionHandled = false
        }
    }

    private func triggerLightHaptic() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .rigid) // Capture Haptic
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }

    private func triggerMenuHaptic() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }

    // MARK: - Home Stopwatch

    private var homeStopwatch: StopwatchSnapshot {
        StopwatchSnapshot(
            startEpoch: homeStopwatchStartEpoch,
            accumulatedSeconds: homeStopwatchAccumulatedSeconds,
            laps: StopwatchLapStore.decode(homeStopwatchLapsData)
        )
    }

    private func startHomeStopwatch() {
        let stopwatch = homeStopwatch
        guard !stopwatch.isRunning, !stopwatch.isFinished else { return }
        homeStopwatchStartEpoch = Date().timeIntervalSince1970
    }

    /// Start from the Stopwatch records sheet. A session under way is
    /// replaced, going to the records first as Reset sends it; then the page
    /// turns to the Stopwatch the way a freshly set timer turns to the Timer page.
    private func startNewHomeStopwatch() {
        resetHomeStopwatch()
        startHomeStopwatch()
        withAnimation(.spring(duration: 0.25)) {
            selectedDisplayPage = .stopwatch
        }
    }

    /// Persist the stop once the running total hits 99:59:59.99. The display
    /// is already clamped, so this only has to flip the controls over.
    private func finalizeHomeStopwatchIfLimitReached(at now: Date) {
        guard homeStopwatch.hasReachedLimit(at: now) else { return }
        homeStopwatchAccumulatedSeconds = StopwatchSnapshot.maxElapsed
        homeStopwatchStartEpoch = 0
    }

    private func stopHomeStopwatch() {
        let stopwatch = homeStopwatch
        guard stopwatch.isRunning else { return }
        homeStopwatchAccumulatedSeconds = stopwatch.elapsed(at: Date())
        homeStopwatchStartEpoch = 0
    }

    /// Start / Stop button and the tap on the stopwatch digits.
    private func toggleHomeStopwatch() {
        if homeStopwatch.isRunning {
            stopHomeStopwatch()
        } else {
            startHomeStopwatch()
        }
    }

    private func handleHomeStopwatchDigitsTap() {
        guard !homeStopwatch.isFinished else { return }
        toggleHomeStopwatch()

        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
    }

    private func recordHomeStopwatchLap() {
        let stopwatch = homeStopwatch
        guard stopwatch.isRunning else { return }
        let lapTime = stopwatch.currentLapElapsed(at: Date())
        homeStopwatchLapsData = StopwatchLapStore.encode(stopwatch.laps + [lapTime])
    }

    /// Reset ends the session: its time and laps go to the Stopwatch records
    /// (see `StopwatchRecordsSheet`) before the stopwatch is cleared.
    private func resetHomeStopwatch() {
        let stopwatch = homeStopwatch
        if stopwatch.hasStarted {
            StopwatchRecordStore.remember(
                totalSeconds: stopwatch.elapsed(at: Date()),
                laps: stopwatch.laps
            )
        }

        homeStopwatchStartEpoch = 0
        homeStopwatchAccumulatedSeconds = 0
        homeStopwatchLapsData = Data()
    }

    /// Lap while running, Reset once stopped.
    private func handleHomeStopwatchLapResetTap() {
        if homeStopwatch.isRunning {
            recordHomeStopwatchLap()
        } else {
            resetHomeStopwatch()
        }
    }

    private var scrollTimeExpandedControlsMode: ScrollTimeView.ExpandedControlsMode {
        switch selectedDisplayPage {
        case .time:
            return .alarmTimerClose
        case .timer:
            return .timerControls
        case .stopwatch:
            return .stopwatchControls
        }
    }

    /// Once the time is adjusted, Slide to Adjust floats the offset and its
    /// reset button above itself, in the middle. Asked with the offset from
    /// a `TimeOffsetReader`, as this view's body stays clear of reading it.
    private func showsTimeOffsetControls(timeOffset: TimeInterval) -> Bool {
        continuousScrollMode && timeOffset != 0 && !showScrollTimeButtons
    }

    private var cityTimeSegmentSelection: Binding<Bool> {
        Binding(
            get: { showTimeInsteadOfCityName },
            set: { newValue in
                guard newValue != showTimeInsteadOfCityName || selectedDisplayPage != .time else { return }
                triggerMenuHaptic()
                showTimeInsteadOfCityName = newValue
                selectedDisplayPage = .time
            }
        )
    }

    private var stopwatchLapHandColorSelection: Binding<StopwatchLapHandColor> {
        Binding(
            get: { stopwatchLapHandColor },
            set: { newValue in
                guard newValue != stopwatchLapHandColor else { return }
                triggerMenuHaptic()
                stopwatchLapHandColor = newValue
            }
        )
    }

    @ViewBuilder
    private var principalToolbarTitle: some View {
        switch selectedDisplayPage {
        case .timer:
            timerToolbarTitle
        case .stopwatch:
            stopwatchToolbarTitle
        case .time:
            if shouldShowToolbarTitle {
                collectionTitleView
            }
        }
    }

    // Stopwatch Tool Bar Title
    private var stopwatchToolbarTitle: some View {
        Menu {
            Picker(String(localized: "Lap Hand Colour"), selection: stopwatchLapHandColorSelection) {
                ForEach(StopwatchLapHandColor.allCases) { option in
                    Label(option.displayName, systemImage: "circle.fill")
                        .tint(option.color)
                        .tag(option)
                }
            }
            .pickerStyle(.palette)
            // No selected look: without this the system boxes the current colour
            .paletteSelectionEffect(.custom)
            // A palette picker in a menu hides its label unless told to show it
            .labelsVisibility(.visible)
        } label: {
            HStack(spacing: 6) {
                Text(String(localized: "Stopwatch"))
                    .lineLimit(1)

                Image(systemName: "chevron.compact.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .glassEffect(.regular, in: Capsule(style: .continuous))
            .contentShape(Capsule())
        }
    }

    // Timer Tool Bar Title
    @ViewBuilder
    private var timerToolbarTitle: some View {
        let titleLabel = HStack(spacing: 6) {
            Text(homeTimerDisplayName)
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.numericText())
                // Hugs the name, up to 200pt. With the max width alone, the
                // title without its menu (no timer set) stretches to fill
                // any extra width the navigation bar gives it.
                .frame(maxWidth: 200)
                .fixedSize(horizontal: true, vertical: false)

            if hasConfiguredHomeTimer {
                Image(systemName: "chevron.compact.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(height: 44)
        .glassEffect(.regular, in: Capsule(style: .continuous))
        .contentShape(Capsule())
        .animation(.snappy, value: homeTimerDisplayName)

        if hasConfiguredHomeTimer {
            Menu {
                if !isHomeTimerRunning {
                    Button(action: renameHomeTimer) {
                        Label(String(localized: "Rename"), systemImage: "pencil.tip.crop.circle")
                    }
                    Divider()
                }
                Button(role: .destructive, action: clearHomeTimer) {
                    Label(String(localized: "Delete"), systemImage: "xmark.circle")
                }
            } label: {
                titleLabel
            }
        } else {
            titleLabel
        }
    }

    @ViewBuilder
    private var collectionTitleView: some View {
        if selectedCollectionId == nil {
            Picker("", selection: cityTimeSegmentSelection) {
                Text(String(localized: "City")).tag(false)
                Text(String(localized: "Time")).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 128)
        } else {
            Text(toolbarTitleText)
                .font(.subheadline.weight(.semibold))
                .contentTransition(.numericText())
                .padding(.horizontal, 16)
                .frame(height: 44)
                .glassEffect(.regular.interactive(), in: Capsule(style: .continuous))
                .lineLimit(1)
                .contentShape(Capsule())
                .animation(.snappy, value: currentCollectionName)
                .onTapGesture {
                    if collections.count > 1 {
                        cycleToNextCollection()
                    }
                }
        }
    }

    /// On the open iPhone Duo the digital time takes a pane of its own:
    /// beside the clock in landscape, and above it in portrait, flat or
    /// partially open. Only at regular width: the keyboard can leave the
    /// folded iPhone Duo's window wider than it is tall. And only at regular
    /// height: the largest iPhones are as wide in landscape, which they turn
    /// to under Focus Time.
    private var splitAxis: Axis? {
        guard #available(iOS 27.1, *), horizontalSizeClass == .regular, verticalSizeClass == .regular else { return nil }
        return isLandscape ? .horizontal : .vertical
    }

    /// The open iPhone Duo in portrait, flat or partially open, where the
    /// ellipsis and camera buttons leave the navigation bar for just below
    /// the fold, as on the List tab
    private var usesPortraitSplit: Bool {
        splitAxis == .vertical && !(displayedClocks.isEmpty && !showLocalTime)
    }

    /// Open flat in portrait, the iPhone Duo's clock grows up past the fold
    /// until its face is as wide as Slide to Adjust under it, and the digits
    /// keep what's left above: this much of the screen, from its top. Nil
    /// while the split stays even about the fold: partially open, in
    /// landscape, or when that already gives the clock as much room.
    private func flatDigitsPaneHeight(screenHeight: CGFloat, bottomInset: CGFloat) -> CGFloat? {
        guard splitAxis == .vertical, isHingeFullyOpen else { return nil }
        let clockPaneHeight = Self.maximumClockWidth + Self.gapAboveSlideToAdjust
            + Self.slideToAdjustHeight + bottomInset
        let digitsPaneHeight = max(screenHeight - clockPaneHeight, Self.flatMinimumDigitsPaneHeight)
        return digitsPaneHeight < screenHeight / 2 ? digitsPaneHeight : nil
    }

    /// Where the clouds over the top of the sky give out, in global
    /// coordinates, or nil for none: on the open iPhone Duo in portrait,
    /// where the List tab's do, and otherwise at `faceTop`, the top of the
    /// clock face's circle, with the digital time over the clock in one
    /// column or beside it in landscape.
    private func skyCloudsBottom(faceTop: CGFloat) -> CGFloat? {
        if usesPortraitSplit {
            return cloudsBottom
        }
        guard !(displayedClocks.isEmpty && !showLocalTime) else { return nil }
        return faceTop
    }

    /// The top of the clock face beside the digits on the open iPhone Duo in
    /// landscape, in global coordinates, where `clockPane` puts it: centered
    /// in the pane, which spans the full height less the bottom inset at
    /// either end, and as large as the pane is tall, up to its largest. The
    /// pane is wider than that.
    private func sideBySideFaceTop(in geometry: GeometryProxy) -> CGFloat {
        let insets = geometry.safeAreaInsets
        let screenHeight = geometry.size.height + insets.top + insets.bottom
        let size = min(screenHeight - 2 * insets.bottom, Self.maximumClockWidth)
        return geometry.frame(in: .global).minY - insets.top + (screenHeight - size) / 2
    }

    private var moreMenu: some View {
        Menu {
            leadingMenuContent
        } label: {
            Image(systemName: "ellipsis")
        }
    }

    private var cameraControls: some View {
        AnalogClockCameraToolbarControls(
            isCameraBackgroundEnabled: isCameraBackgroundEnabled,
            filter: cameraPreviewFilter,
            onSelectFilter: setCameraFilter,
            onFlipCamera: handleCameraFlip,
            onEnableCamera: handleCameraToggle
        )
        // The camera background belongs to the Time page only
        .disabled(selectedDisplayPage != .time)
    }

    @ToolbarContentBuilder
    private var cameraToolbarItem: some ToolbarContent {
        if !displayedClocks.isEmpty && !usesPortraitSplit {
            ToolbarItemGroup(placement: .topBarTrailing) {
                cameraControls
                    .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var leadingMenuContent: some View {
        if !hasLifetimeAccess {
            Button(action: {
                triggerMenuHaptic()
                showLifetimeStore = true
            }) {
                Text(String(localized: "Lifetime"))
                Text(String(localized: "Unlock all features"))
                Image(systemName: "heart")
            }

            Divider()
        }

        ControlGroup {
            // Settings Section
            Button(action: {
                triggerMenuHaptic()
                showSettingsSheet = true
            }) {
                Label("Settings", systemImage: "gear")
            }

            // Share Section - entry stays even with nothing to share
            Button(action: {
                triggerMenuHaptic()
                showShareSheet = true
            }) {
                Label("Share", systemImage: "square.and.arrow.up")
            }

            // Arrange Section - show if there are world clocks or collections
            if !worldClocks.isEmpty || !collections.isEmpty {
                Button(action: {
                    triggerMenuHaptic()
                    showArrangeListSheet = true
                }) {
                    Label(String(localized: "Arrange"), systemImage: "list.bullet")
                }
            }
        }

        Divider()

        if !collections.isEmpty {
            Button {
                selectCollection(nil)
            } label: {
                Label("All Cities", systemImage: selectedCollectionId == nil ? "checkmark.circle" : "")
            }

            ForEach(collections) { collection in
                Button {
                    selectCollection(collection.id)
                } label: {
                    Label(collection.name, systemImage: selectedCollectionId == collection.id ? "checkmark.circle" : "")
                }
            }
            Divider()
        }

        Section(String(localized: "Tools")) {
            Button(action: {
                triggerMenuHaptic()
                showSetAlarmSheet = true
            }) {
                Label(String(localized: "Alarms"), systemImage: "alarm")
            }

            Button(action: {
                triggerMenuHaptic()
                showSetTimerSheet = true
            }) {
                Label(String(localized: "Timers"), systemImage: "timer")
            }

            Button(action: {
                triggerMenuHaptic()
                showStopwatchRecordsSheet = true
            }) {
                Label(String(localized: "Stopwatch"), systemImage: "stopwatch")
            }

            Button(action: {
                triggerMenuHaptic()
                showCountdownSheet = true
            }) {
                Label(String(localized: "Countdowns"), systemImage: "hourglass")
            }

            Button(action: {
                triggerMenuHaptic()
                showFocusTime = true
            }) {
                Label(String(localized: "Focus Time"), systemImage: "camera.macro")
            }
        }

        Divider()

        Button(action: {
            triggerMenuHaptic()
            showAppleWatchIntroSheet = true
        }) {
            Label("Apple Watch", systemImage: "applewatch")
        }

        Button(action: {
            triggerMenuHaptic()
            showWidgetIntroSheet = true
        }) {
            Label(String(localized: "Widgets"), systemImage: "widget.small")
        }
    }

    private var addCitiesButton: some View {
        Button {
            showArrangeListSheet = true
            triggerMenuHaptic()
        } label: {
            Text("Add Cities")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .glassEffect(.clear.interactive())
        }
        .buttonStyle(.plain)
    }

    private func showCameraAlert(title: String = "", message: String) {
        cameraAlertTitle = title
        cameraAlertMessage = message
        showCameraPermissionAlert = true
    }

    private func disableCameraBackground() {
        cameraToggleTask?.cancel()
        cameraToggleTask = nil
        activeCameraRequestId = UUID()
        isCameraPreparing = false
        // A press still held as the capture events turn off may never end
        isHardwareButtonPressed = false
        withAnimation(.spring()) {
            isCameraBackgroundEnabled = false
        }
        cameraSessionController.stopRunning()
        cameraSessionController.zoomFactor = 1
    }

    /// Stops the camera while nothing shows it, but leaves the background
    /// enabled for when the clock is back. Also drops a toggle still under
    /// way, so it can't start the camera meanwhile.
    private func suspendCameraBackground() {
        cameraWarmupTask?.cancel()
        cameraWarmupTask = nil
        cameraToggleTask?.cancel()
        cameraToggleTask = nil
        activeCameraRequestId = UUID()
        isCameraPreparing = false
        cameraSessionController.stopRunning()
    }

    private func handleCameraToggle() {
        guard !isCameraBackgroundEnabled && !isCameraPreparing else { return }
        triggerLightHaptic()
        startCameraBackground()
    }

    /// Opens the camera on the Time page for the Camera Control. Waits for
    /// the scene to be active, as the camera only starts then.
    private func openCameraIfRequested() {
        guard opensCamera, scenePhase == .active else { return }
        opensCamera = false
        // The empty state has no button to close the camera with
        guard !(displayedClocks.isEmpty && !showLocalTime),
              !isCameraBackgroundEnabled, !isCameraPreparing else { return }

        if selectedDisplayPage != .time {
            withAnimation(.spring(duration: 0.25)) {
                selectedDisplayPage = .time
            }
        }
        startCameraBackground()
    }

    private func startCameraBackground() {
        let requestId = UUID()
        activeCameraRequestId = requestId
        isCameraPreparing = true

        cameraToggleTask?.cancel()
        cameraToggleTask = Task {
            defer {
                Task { @MainActor in
                    if activeCameraRequestId == requestId {
                        cameraToggleTask = nil
                    }
                }
            }

            let granted = await cameraSessionController.requestAccess()
            if Task.isCancelled { return }
            let isRequestActiveAfterPermission = await MainActor.run { activeCameraRequestId == requestId }
            guard isRequestActiveAfterPermission else { return }
            guard granted else {
                await MainActor.run {
                    isCameraPreparing = false
                    showCameraAlert(
                        message: String(localized: "Please allow camera access in Settings to show live camera background.")
                    )
                }
                return
            }

            let configured = await cameraSessionController.configureIfNeeded()
            if Task.isCancelled { return }
            let isRequestActiveAfterConfigure = await MainActor.run { activeCameraRequestId == requestId }
            guard isRequestActiveAfterConfigure else { return }
            guard configured else {
                await MainActor.run {
                    isCameraPreparing = false
                    showCameraAlert(
                        title: String(localized: "Camera Unavailable"),
                        message: String(localized: "Please allow camera access in Settings to show live camera background.")
                    )
                }
                return
            }

            let sceneIsActive = await MainActor.run { scenePhase == .active }
            guard sceneIsActive else {
                await MainActor.run {
                    isCameraPreparing = false
                }
                return
            }

            let started = await cameraSessionController.startRunning()
            if Task.isCancelled { return }
            let isRequestActiveAfterStart = await MainActor.run { activeCameraRequestId == requestId }
            guard isRequestActiveAfterStart else { return }
            guard cameraSessionController.isCameraAvailable else {
                await MainActor.run {
                    isCameraPreparing = false
                    showCameraAlert(
                        title: String(localized: "Camera Unavailable"),
                        message: String(localized: "Please allow camera access in Settings to show live camera background.")
                    )
                }
                return
            }

            await MainActor.run {
                isCameraPreparing = false
                if started {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        isCameraBackgroundEnabled = true
                    }
                } else {
                    showCameraAlert(
                        title: String(localized: "Camera Unavailable"),
                        message: String(localized: "Please allow camera access in Settings to show live camera background.")
                    )
                }
            }
        }
    }

    private func handleCameraClose() {
        triggerLightHaptic()
        disableCameraBackground()
    }

    /// Closes the camera behind the clock as the details sheet over it turns
    /// into one itself, including a toggle that is still preparing: only one
    /// camera runs at a time.
    private func handleDetailsCameraOpened() {
        guard isCameraBackgroundEnabled || isCameraPreparing else { return }
        disableCameraBackground()
    }

    private func handleCameraFlip() {
        triggerLightHaptic()
        cameraSessionController.flipCamera()
    }

    private func setCameraFilter(_ filter: CameraPreviewFilter) {
        guard cameraPreviewFilter != filter else { return }
        triggerLightHaptic()
        cameraPreviewFilter = filter
    }
    
    @MainActor
    private func captureScreenshot() -> UIImage? {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else { return nil }

        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        return renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func handleCapturePhoto() {
        guard cameraSessionController.hasVideoFrame else { return }
        triggerLightHaptic()

        Task { @MainActor in
            let hasPhotoAccess = await PHPhotoLibrary.requestAddAccess()
            guard hasPhotoAccess else {
                showCameraAlert(
                    title: String(localized: "Photo Access Needed"),
                    message: String(localized: "Please allow photo library access in Settings to save captures.")
                )
                return
            }

            guard let frame = cameraSessionController.getLatestFrameAsImage() else { return }

            staticCameraFrame = frame
            withAnimation(.spring()) {
                isCaptureButtonHidden = true
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                let screenshot = captureScreenshot()

                if let screenshot {
                    UIImageWriteToSavedPhotosAlbum(screenshot, nil, nil, nil)
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    staticCameraFrame = nil
                    withAnimation(.spring()) {
                        isCaptureButtonHidden = false
                    }
                }
            }
        }
    }

    /// The analog face for the selected page. Only the timer's is redrawn by
    /// the second as a whole. The clock goes by `currentDate`, as the digital
    /// time does, so the two move on together, once a minute.
    private func clockFace(size: CGFloat, isFolded: Bool) -> some View {
        ZStack {
            if selectedDisplayPage == .stopwatch {
                StopwatchClockFaceView(
                    size: size,
                    stopwatch: homeStopwatch,
                    lapHandColor: stopwatchLapHandColor.color
                )
            } else if selectedDisplayPage == .timer {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    TimerClockFaceView(
                        size: size,
                        remainingSeconds: homeTimerRemainingSeconds(at: context.date),
                        configuredSeconds: homeTimerConfiguredSeconds,
                        resetAnimationTrigger: homeTimerResetAnimationTrigger,
                        resetAnimationFromSeconds: homeTimerResetAnimationFromSeconds,
                        isAdjustable: isTimerInStartState(at: context.date),
                        hapticEnabled: hapticEnabled,
                        onAdjustSeconds: { delta in
                            adjustHomeTimerConfiguredSeconds(by: delta)
                        },
                        onAdjustingChanged: { adjusting in
                            isTimerCircleAdjusting = adjusting
                        }
                    )
                }
            } else {
                AnalogClockFaceView(
                    now: currentDate,
                    timeOffset: $timeOffset,
                    showScrollTimeButtons: $showScrollTimeButtons,
                    selectedTimeZone: selectedTimeZone,
                    selectedCityIdentifier: selectedCityIdentifier,
                    size: size,
                    isFolded: isFolded,
                    worldClocks: displayedClocks,
                    showLocalTime: showLocalTime,
                    selectedCityId: $selectedCityId,
                    hapticEnabled: hapticEnabled,
                    showDetailsSheet: $showDetailsSheet,
                    showMoonPhaseView: $showMoonPhaseView,
                    weather: weatherManager.weatherData[selectedCityIdentifier],
                    showWeather: showWeather,
                    showTimeInsteadOfCityName: showTimeInsteadOfCityName
                )
            }
        }
    }

    /// The digital time pager: above the clock, or in a pane of its own on the
    /// open iPhone Duo, beside the clock in landscape and above the fold in
    /// portrait.
    private func digitalTimeDisplay(isInOwnPane: Bool, centeringHeight: CGFloat? = nil) -> some View {
        DigitalTimeDisplayView(
            currentDate: currentDate,
            timeOffset: $timeOffset,
            selectedTimeZone: selectedTimeZone,
            use24HourFormat: use24HourFormat,
            weather: weatherManager.weatherData[selectedCityIdentifier],
            showWeather: showWeather,
            useCelsius: useCelsius,
            hapticEnabled: hapticEnabled,
            timerConfiguredSeconds: homeTimerConfiguredSeconds,
            timerEndDateEpoch: homeTimerEndDateEpoch,
            timerIsPaused: homeTimerPaused,
            timerPausedRemainingSeconds: homeTimerPausedRemainingSeconds,
            timerIsAdjusting: isTimerCircleAdjusting,
            onTimerConfigureTap: {
                triggerMenuHaptic()
                showSetTimerSheet = true
            },
            stopwatch: homeStopwatch,
            onStopwatchTap: handleHomeStopwatchDigitsTap,
            selectedPage: $selectedDisplayPage,
            onDisplayPageChange: { page in
                selectedDisplayPage = page
            },
            isInOwnPane: isInOwnPane,
            centeringHeight: centeringHeight
        ) {
            if hapticEnabled {
                let impactFeedback = UIImpactFeedbackGenerator(style: .rigid)
                impactFeedback.impactOccurred()
            }
            showTimeAdjustmentSheet = true
        }
        .animation(.spring(), value: selectedCityIdentifier)
    }

    /// Under the clock: lap history or the local time, then Slide to Adjust.
    /// `isFolded` is for the folded iPhone Duo.
    private func bottomControls(isFolded: Bool) -> some View {
        VStack {
            clockInfo(isAboveSlideToAdjust: true)
            scrollTimeControls(isFolded: isFolded)
        }
        // As on a phone, the laps span Slide to Adjust and its 16pt side padding
        .frame(maxWidth: horizontalSizeClass == .regular ? Self.maximumControlsWidth + 32 : nil)
    }

    /// Lap history on the Stopwatch page, the local time on the Time page.
    @ViewBuilder
    private func clockInfo(isAboveSlideToAdjust: Bool) -> some View {
        if selectedDisplayPage == .stopwatch {
            // Lap history between the stopwatch face and its controls
            StopwatchLapHistoryView(laps: homeStopwatch.laps)
                .padding(.bottom, 4)
        } else {
            Spacer()
            // Local time display (hidden for the camera's zoom slider, and when
            // continuous scroll reset button is showing in its place above
            // Slide to Adjust)
            if selectedDisplayPage == .time,
               !isCameraBackgroundEnabled,
               selectedCityId != nil {
                TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                    if !(isAboveSlideToAdjust && showsTimeOffsetControls(timeOffset: timeOffset)) {
                        HStack(spacing: 4) {
                            Image(systemName: "location.fill")
                                .font(.footnote.weight(.medium))
                            Text({
                                if showTimeInsteadOfCityName {
                                    // Show "Local" when hands show time
                                    return String(localized: "Local")
                                } else {
                                    // Show local time when hands show city names
                                    let formatter = DateFormatter()
                                    formatter.locale = Locale(identifier: "en_US_POSIX")
                                    formatter.timeZone = TimeZone.current
                                    if use24HourFormat {
                                        formatter.dateFormat = "HH:mm"
                                    } else {
                                        formatter.dateFormat = "h:mm"
                                    }
                                    return formatter.string(from: currentDate.addingTimeInterval(timeOffset))
                                }
                            }())
                            .font(.subheadline.weight(.medium))

                            // For the local time beside it, not the city's
                            if additionalTimeDisplay == "AM/PM", !showTimeInsteadOfCityName {
                                DayPeriodLabel(date: currentDate.addingTimeInterval(timeOffset), timeZone: .current)
                                    .font(.subheadline.weight(.medium))
                            }

                            let additionalText = selectedAdditionalTimeText
                            let shouldShowAdditionalText = showTimeInsteadOfCityName
                                ? (additionalTimeDisplay == "Time Difference" && !additionalText.isEmpty)
                                : (!additionalText.isEmpty || additionalTimeDisplay == "UTC")
                            if shouldShowAdditionalText {
                                Text("·")
                                    .font(.subheadline.weight(.medium))
                                Text(additionalText)
                                    .font(.subheadline.weight(.medium))
                                    .contentTransition(.numericText())
                                    .animation(.smooth(duration: 0.25), value: additionalText)
                            }
                        }
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .padding(.bottom, 16)
                    }
                }
            }
            Spacer()
        }
    }

    /// Slide to Adjust, with the camera's buttons and zoom slider above it.
    /// `isFolded` is for the folded iPhone Duo.
    private func scrollTimeControls(isFolded: Bool = false) -> some View {
        ScrollTimeView(
            timeOffset: $timeOffset,
            showButtons: $showScrollTimeButtons,
            worldClocks: $worldClocks,
            enableDoubleTapExpandedControls: true,
            expandedControlsMode: scrollTimeExpandedControlsMode,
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
                showFocusTime = true
            },
            onTimerResetTap: {
                resetHomeTimer()
            },
            onTimerPlayPauseTap: {
                handleHomeTimerTap()
            },
            timerPlayPauseSymbol: timerPlayPauseSymbol(at: Date()),
            timerPlayPauseTitle: timerPlayPauseTitle(at: Date()),
            stopwatchControlsState: homeStopwatch.controlsState,
            onStopwatchStartStopTap: toggleHomeStopwatch,
            onStopwatchLapResetTap: handleHomeStopwatchLapResetTap
        )
        // As wide as the tab bar below it
        .frame(maxWidth: horizontalSizeClass == .regular ? Self.maximumControlsWidth : nil)
        .padding(.horizontal)
        .padding(.bottom, 8)
        .overlay(alignment: .topTrailing) { // Capture Button
            AnalogClockCameraCaptureButton(
                isVisible: isCameraBackgroundEnabled && cameraSessionController.hasVideoFrame && !isCaptureButtonHidden,
                isHardwareButtonPressed: isHardwareButtonPressed,
                action: handleCapturePhoto
            )
        }
        .overlay(alignment: .topLeading) { // Close Camera Button
            AnalogClockCameraCloseButton(
                isVisible: isCameraBackgroundEnabled && !isCaptureButtonHidden,
                action: handleCameraClose
            )
        }
        .overlay(alignment: .top) { // Zoom Slider
            TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                AnalogClockCameraZoomSlider(
                    // Gives way to the time offset controls, as the local time does
                    isVisible: isCameraBackgroundEnabled && !isCaptureButtonHidden
                        && !showsTimeOffsetControls(timeOffset: timeOffset),
                    // The iPhone Duo, folded or open either way up
                    alignsWithButtonBottoms: isFolded || horizontalSizeClass == .regular,
                    zoomFactor: $cameraSessionController.zoomFactor,
                    zoomFactorRange: cameraSessionController.zoomFactorRange
                )
            }
        }
    }

    /// The digital time in a pane of its own on the open iPhone Duo, the left
    /// column in landscape or the pane above the clock in portrait. Under it is
    /// what otherwise sits under the clock (lap history or the local time),
    /// centered between the subtitle and the page dots. The digits center in
    /// `centeringHeight` from the pane's top, by default the pane's height.
    private func digitsPane(centeringHeight: CGFloat? = nil) -> some View {
        GeometryReader { pane in
            let centeringHeight = centeringHeight ?? pane.size.height
            let digitsHeight = DigitalTimeDisplayView.digitsBlockHeight(forAvailableHeight: pane.size.height)
            // Top of the page dots: 6pt dots in the middle of a 52pt row, 8pt
            // off the bottom
            let dotsInset: CGFloat = 37
            // From under the subtitle to the dots
            let spaceUnderDigits = max(pane.size.height - dotsInset - (centeringHeight + digitsHeight) / 2, 0)
            // Above the fold there's less room than this, and the lap history
            // would run into the subtitle and the dots
            let infoHeight = min(140, spaceUnderDigits)

            digitalTimeDisplay(isInOwnPane: true, centeringHeight: centeringHeight)
                .overlay(alignment: .bottom) {
                    VStack {
                        clockInfo(isAboveSlideToAdjust: false)
                    }
                    // Lines the laps up with the tab bar, which is as wide as
                    // the clock at its largest
                    .frame(maxWidth: Self.maximumClockWidth + 2 * StopwatchLapHistoryView.rowInset)
                    .frame(height: infoHeight)
                    .frame(height: spaceUnderDigits)
                    .padding(.bottom, dotsInset)
                }
        }
    }

    /// The open iPhone Duo's clock pane. Beside the digits in landscape: the
    /// face centered, level with the digits, and Slide to Adjust under it.
    /// Below the digits in portrait: the face as large as fits above Slide to
    /// Adjust. Partially open the pane starts at the fold, and that's about
    /// the size of the folded screen's face, so it takes the folded screen's
    /// numbers and labels. Open flat the pane runs `heightAboveFold` up past
    /// the fold, for a face as wide as Slide to Adjust. Either way there's no
    /// room left for the reset button that floats above Slide to Adjust once
    /// the time is adjusted, so it covers the bottom of the face. The
    /// ellipsis and camera buttons sit just below the fold, either side of
    /// the face.
    ///
    /// The same views both ways up, so turning the iPhone moves the face and
    /// Slide to Adjust instead of building them anew mid-rotation.
    private func clockPane(isBelowDigits: Bool, heightAboveFold: CGFloat = 0) -> some View {
        GeometryReader { pane in
            // Between the face circle and Slide to Adjust
            let gapAboveControls: CGFloat = isBelowDigits ? Self.gapAboveSlideToAdjust : 0
            // The face circle is drawn 12pt inside the face's frame. Below the
            // digits that empty band can run up past the top of the pane and
            // down into the gap above Slide to Adjust.
            let clockFaceInset: CGFloat = isBelowDigits ? 12 : 0
            let size = min(
                pane.size.width,
                isBelowDigits
                    ? max(pane.size.height - Self.slideToAdjustHeight - gapAboveControls + 2 * clockFaceInset, 0)
                    : pane.size.height,
                // Below the digits it's the circle that stops at this width,
                // as wide as Slide to Adjust
                Self.maximumClockWidth + 2 * clockFaceInset
            )

            VStack(spacing: gapAboveControls) {
                // Smaller than beside the digits, the face takes the folded
                // screen's numbers and labels
                clockFace(size: size, isFolded: isBelowDigits && size < Self.maximumClockWidth)
                    .mask { clockPaneMask(isBelowDigits: isBelowDigits, clockFaceInset: clockFaceInset) }
                    .padding(.vertical, -clockFaceInset)
                    // Beside the digits Slide to Adjust takes as much room
                    // below the face as is left above it, so it's centered
                    .frame(maxHeight: .infinity, alignment: isBelowDigits ? .center : .bottom)
                scrollTimeControls()
                    .frame(height: isBelowDigits ? nil : (pane.size.height - size) / 2, alignment: .bottom)
            }
            .frame(width: pane.size.width, height: pane.size.height)
            .overlay(alignment: .top) {
                if isBelowDigits {
                    // Where the List tab's navigation bar below the fold puts
                    // its buttons
                    HStack {
                        moreMenu
                        Spacer()
                        if !displayedClocks.isEmpty {
                            cameraControls
                        }
                    }
                    .buttonStyle(BarGlassCircleButtonStyle())
                    .padding(.horizontal, 20)
                    .padding(.top, heightAboveFold + 10)
                }
            }
        }
    }

    /// Below the digits the zoom slider runs over the bottom of the face, so
    /// in camera mode the face fades out under it, gone from just above its
    /// ticks. `clockFaceInset` is the empty band around the face circle.
    /// Beside the digits the face shows in full.
    private func clockPaneMask(isBelowDigits: Bool, clockFaceInset: CGFloat) -> some View {
        ZStack {
            Color.black
                .opacity(isBelowDigits && isCameraBackgroundEnabled ? 0 : 1)
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 48)
                // The ticks reach about 27pt up the circle
                Color.clear
                    .frame(height: clockFaceInset + 32)
            }
        }
    }

    /// A sheet or a full-screen cover, any of those `body` presents, is up
    /// over the clock, whose rain and clouds hold still meanwhile. Not on the
    /// open iPhone Duo, where a sheet can take just one half of the screen,
    /// other than for Focus Time, which takes both.
    private var isCoveredByPresentation: Bool {
        if showFocusTime { return true }
        guard splitAxis == nil else { return false }
        let cityPresentations = showDetailsSheet || showMoonPhaseView || showShareSheet
            || showArrangeListSheet || showTimeAdjustmentSheet
        let toolPresentations = showSetAlarmSheet || showSetTimerSheet
            || showStopwatchRecordsSheet || showCountdownSheet
        let appPresentations = showSettingsSheet || showLifetimeStore
            || showWidgetIntroSheet || showAppleWatchIntroSheet
        return cityPresentations || toolPresentations || appPresentations
    }

    /// The selected city's details.
    private var detailsSheet: some View {
        let city = displayedClocks.first { $0.id == selectedCityId }

        return TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
            SunriseSunsetSheet(
                cityName: city?.localizedCityName ?? String(localized: "Local"),
                timeZoneIdentifier: city?.timeZoneIdentifier ?? TimeZone.current.identifier,
                cityIdentifier: city?.cityIdentifier,
                initialDate: currentDate,
                timeOffset: timeOffset,
                onCameraOpened: handleDetailsCameraOpened,
                onTimeCardTap: { showFocusTime = true }
            )
        }
        // Before Focus Time, whose own weather keeps moving
        .weatherPaused(showFocusTime)
        .fullScreenCover(isPresented: $showFocusTime) {
            focusTime
        }
        .environmentObject(weatherManager)
    }

    /// Focus Time with the selected city.
    private var focusTime: some View {
        FocusTimeView(
            city: FocusTimeCity(displayedClocks.first { $0.id == selectedCityId }),
            worldClocks: worldClocks
        )
        .environmentObject(weatherManager)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let isRegularWidth = horizontalSizeClass == .regular
                // In portrait only the folded Duo has side insets, from its
                // vertical bar
                let hasVerticalBar = geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing > 0
                let size = min(
                    geometry.size.width,
                    max(geometry.size.height - (hasVerticalBar ? 2 * Self.foldedMinimumSectionHeight : 0), 0),
                    isRegularWidth ? Self.maximumClockWidth : .infinity
                )
                // The face circle is drawn `size - 24` wide, so the 12pt band
                // around it is empty and reads as part of the gap above the clock.
                let clockFaceInset: CGFloat = 12
                let sectionHeight = (geometry.size.height - size) / 2
                // Where the clouds drawn over the sky give out, if any are
                let drawnCloudsBottom = skyCloudsBottom(
                    faceTop: splitAxis == .horizontal
                        ? sideBySideFaceTop(in: geometry) + clockFaceInset
                        : geometry.frame(in: .global).minY + sectionHeight + clockFaceInset
                )
                // Whose sky it is, looked up here rather than on every frame
                // of a scrub
                let skyCityIdentifier = selectedCityIdentifier
                let skyCityName = selectedCityName
                let skyWeatherCondition = weatherConditionForSky(at: skyCityIdentifier)
                
                ZStack {
                    // Background: the sky at the adjusted time, the only part
                    // of this screen's backdrop a scrub redraws
                    TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                        AnalogClockCameraBackgroundLayer(
                            isCameraBackgroundEnabled: isCameraBackgroundEnabled,
                            staticCameraFrame: staticCameraFrame,
                            cameraSessionController: cameraSessionController,
                            cameraSaturation: cameraPreviewFilter.saturation,
                            cameraContrast: cameraPreviewFilter.contrast,
                            isBlurFilterEnabled: cameraPreviewFilter == .blur,
                            showSkyDot: showSkyDot,
                            skyGradient: SkyColorGradient(
                                date: currentDate.addingTimeInterval(timeOffset),
                                timeZoneIdentifier: skyCityIdentifier,
                                weatherCondition: skyWeatherCondition
                            ),
                            cloudsBottom: drawnCloudsBottom,
                            cloudVariation: skyCityName,
                            selectedTimeZoneIdentifier: skyCityIdentifier,
                            timeOffset: timeOffset
                        )
                    }
                    .overlay(alignment: .top) {
                        // Square darkening gradient at the top of the sky
                        if !isCameraBackgroundEnabled && showSkyDot {
                            LinearGradient(
                                colors: [.black.opacity(0.05), .black.opacity(0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .blendMode(.plusDarker)
                            .frame(height: geometry.size.width)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                        }
                    }

                    // Empty state when no local time and no cities
                    if displayedClocks.isEmpty && !showLocalTime {
                        ContentUnavailableView {
                            Label("Nothing here", systemImage: selectedCollectionId != nil ? "questionmark.folder" : "location.magnifyingglass")
                                .blendMode(.plusLighter)
                        } description: {
                            Text(selectedCollectionId != nil ? "No cities in this collection." : "Add cities to track time.")
                                .blendMode(.plusLighter)
                        } actions: {
                            if selectedCollectionId != nil {
                                addCitiesButton
                            }
                        }
                    } else if #available(iOS 27.1, *), let splitAxis {
                        // The open iPhone Duo. In landscape the digital time
                        // and the clock side by side: the columns span the
                        // full height so the digits and the face center on the
                        // screen, and the bottom inset given back at both ends
                        // keeps the dots and controls off the home indicator.
                        // In portrait, partially open, the digital time above
                        // the fold, and the clock and Slide to Adjust below
                        // it: the split spans the full height so it stays
                        // even about the fold, the digits center on the whole
                        // screen above it, under the navigation bar, and the
                        // bottom inset is given back below the fold. Open
                        // flat, the clock takes more than its half for a
                        // larger face, and the digits center on what's left
                        // above it.
                        // One arrangement both ways up, so turning the iPhone
                        // moves the panes instead of building them anew
                        // mid-rotation.
                        let isSideBySide = splitAxis == .horizontal
                        let bottomInset = geometry.safeAreaInsets.bottom
                        let screenHeight = geometry.size.height
                            + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
                        let flatDigitsHeight = flatDigitsPaneHeight(
                            screenHeight: screenHeight,
                            bottomInset: bottomInset
                        )
                        ArrangementView {
                            digitsPane(centeringHeight: isSideBySide ? nil : flatDigitsHeight ?? screenHeight / 2)
                                .padding(.vertical, isSideBySide ? bottomInset : 0)
                                .splitArrangementLayoutRatio(flatDigitsHeight.map { $0 / screenHeight })
                        } secondary: {
                            clockPane(
                                isBelowDigits: !isSideBySide,
                                heightAboveFold: flatDigitsHeight.map { screenHeight / 2 - $0 } ?? 0
                            )
                            .padding(.top, isSideBySide ? bottomInset : 0)
                            .padding(.bottom, bottomInset)
                        }
                        .arrangementViewStyle(.split.axes(isSideBySide ? .horizontal : .vertical))
                        .ignoresSafeArea(.container, edges: .vertical)
                    } else {
                        // Analog Clock - always centered
                        clockFace(size: size, isFolded: hasVerticalBar)
                        
                        // Digital time and scroll controls overlay
                        VStack(spacing: 0) {
                            // Top section - Digital time between the nav bar and the face
                            // circle. The section height is proposed directly so the digits
                            // pager can shrink (and scale its type) instead of overflowing
                            // under the navigation bar on shorter screens; it runs down to
                            // the circle itself so the dots are centered on what is visible.
                            digitalTimeDisplay(isInOwnPane: false)
                                .frame(height: sectionHeight + clockFaceInset)
                            
                            // Middle - clock area (transparent placeholder)
                            Color.clear
                                .frame(height: max(size - clockFaceInset, 0))
                            
                            // Bottom section - Scroll controls
                            bottomControls(isFolded: hasVerticalBar)
                                .frame(height: sectionHeight)
                        }
                    }
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .verticalBarBottomInset()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    principalToolbarTitle
                }
                
                if !usesPortraitSplit {
                    ToolbarItem(placement: .topBarLeading) {
                        moreMenu
                    }
                }
            }
            // Under the ellipsis in the iPhone Duo's vertical bar
            .toolbarPreferringVerticalBar(cameraToolbarItem)
            // The Camera Control (and the volume buttons) take the picture
            // like the capture button while the camera is on, pressing it
            // down while held
            .onCameraCaptureEvent(isEnabled: isCameraBackgroundEnabled && cameraSessionController.isSessionRunning) { event in
                isHardwareButtonPressed = event.phase == .began
                guard event.phase == .ended, !isCaptureButtonHidden else { return }
                handleCapturePhoto()
            }
            .onReceive(timer) { now in
                handleHomeTimerTick(at: now)
                finalizeHomeStopwatchIfLimitReached(at: now)

                let calendar = Calendar.current
                if !calendar.isDate(now, equalTo: currentDate, toGranularity: .minute) {
                    currentDate = now
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ResetScrollTime"))) { _ in
                withAnimation(.smooth()) { // Hands Animation
                    timeOffset = 0
                    showScrollTimeButtons = false
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ShowSetAlarmSheet"))) { _ in
                showSetAlarmSheet = true
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ShowSetTimerSheet"))) { _ in
                showSetTimerSheet = true
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ShowCountdownSheet"))) { _ in
                showCountdownSheet = true
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ShowStopwatchSheet"))) { _ in
                showStopwatchRecordsSheet = true
            }
            // Before the sheets and the cover, whose own weather keeps moving
            .weatherPaused(isCoveredByPresentation)
            // The sheets that show the adjusted time read the offset through a
            // TimeOffsetReader as well: read here once, it would have this
            // view follow every scrub from then on
            .sheet(isPresented: $showDetailsSheet) {
                detailsSheet
            }
            .sheet(isPresented: $showMoonPhaseView) {
                TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                    MoonPhaseView(
                        cityName: selectedCityName,
                        timeZoneIdentifier: selectedTimeZone.identifier,
                        cityIdentifier: selectedCityIdentifier,
                        timeOffset: timeOffset
                    )
                }
            }
            .sheet(isPresented: $showShareSheet) {
                // Empty when there is no local time and no cities to share
                if worldClocks.isEmpty && !showLocalTime {
                    ShareCitiesEmptyView()
                } else {
                    TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                        ShareCitiesSheet(
                            worldClocks: $worldClocks,
                            showSheet: $showShareSheet,
                            currentDate: currentDate,
                            timeOffset: timeOffset
                        )
                    }
                    .environmentObject(weatherManager)
                }
            }
            .sheet(isPresented: $showArrangeListSheet) {
                TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                    ArrangeListView(
                        worldClocks: $worldClocks,
                        showSheet: $showArrangeListSheet,
                        currentDate: currentDate,
                        timeOffset: timeOffset
                    )
                }
            }
            .onChange(of: showArrangeListSheet) { oldValue, newValue in
                if oldValue && !newValue {
                    loadCollections()
                    ensureValidSelectedCity(in: displayedClocks)
                }
            }
            .sheet(isPresented: $showSetAlarmSheet) {
                SetAlarmSheet()
            }
            .sheet(isPresented: $showSetTimerSheet) {
                SetTimerSheet(
                    initialDurationSeconds: homeTimerConfiguredSeconds,
                    onConfirm: { durationSeconds in
                        startHomeTimer(durationSeconds: durationSeconds)
                    },
                    onPlayPause: handleHomeTimerTap,
                    onClearHomeTimer: clearHomeTimer
                )
            }
            .sheet(isPresented: $showStopwatchRecordsSheet) {
                StopwatchRecordsSheet(stopwatch: homeStopwatch, onStart: startNewHomeStopwatch)
            }
            .sheet(isPresented: $showCountdownSheet) {
                CountdownSheet()
            }
            // Over the details sheet it's that which presents it
            .fullScreenCover(isPresented: Binding(
                get: { showFocusTime && !showDetailsSheet },
                set: { showFocusTime = $0 }
            )) {
                focusTime
            }
            .onChange(of: showFocusTime) { _, isShown in
                // Not a disappearance to the clock, whose camera would go on
                // behind it for as long as it's up
                if isShown {
                    suspendCameraBackground()
                } else if isCameraBackgroundEnabled && scenePhase == .active {
                    Task {
                        _ = await cameraSessionController.startRunning()
                    }
                }
            }
            .sheet(isPresented: $showWidgetIntroSheet) {
                WidgetIntroSheet()
            }
            .sheet(isPresented: $showAppleWatchIntroSheet) {
                AppleWatchIntroSheet()
            }
            .sheet(isPresented: $showSettingsSheet) {
                SettingsView(
                    worldClocks: $worldClocks,
                    weatherManager: weatherManager
                )
            }
            .onChange(of: showSettingsSheet) { oldValue, newValue in
                if oldValue && !newValue {
                    loadCollections()
                    ensureValidSelectedCity(in: displayedClocks)
                }
            }
            .fullScreenCover(isPresented: $showLifetimeStore) {
                NavigationStack {
                    LifetimeStoreView()
                }
            }
            .sheet(isPresented: $showTimeAdjustmentSheet) {
                CityTimeAdjustmentSheet(
                    cityName: selectedCityName,
                    timeZoneIdentifier: selectedTimeZone.identifier,
                    timeOffset: $timeOffset,
                    showSheet: $showTimeAdjustmentSheet,
                    showScrollTimeButtons: $showScrollTimeButtons
                )
            }
            .alert(cameraAlertTitle, isPresented: $showCameraPermissionAlert) {
                Button(String(localized: "Cancel"), role: .cancel) { }
                Button(String(localized: "Go to Settings")) {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(settingsURL)
                    }
                }
            } message: {
                Text(cameraAlertMessage)
            }
            .alert(String(localized: "Rename Timer"), isPresented: $showingTimerRenameAlert) {
                TextField(homeTimerDisplayName, text: $newTimerName)
                Button(String(localized: "Cancel"), role: .cancel) {
                    newTimerName = ""
                }
                Button(String(localized: "Save")) {
                    saveHomeTimerName()
                }
            } message: {
                Text(String(localized: "Customize the name of this timer"))
            }
            // Unified weather fetch trigger for this screen.
            .task(id: "\(showWeather)-\(selectedCityIdentifier)") {
                if showWeather {
                    await weatherManager.getWeather(for: selectedCityIdentifier)
                }
            }
            .onAppear {
                loadCollections()
                ensureValidSelectedCity(in: displayedClocks)
                restoreHomeTimerStateIfNeeded()
                finalizeHomeStopwatchIfLimitReached(at: Date())

                cameraWarmupTask?.cancel()
                cameraWarmupTask = Task {
                    let status = AVCaptureDevice.authorizationStatus(for: .video)
                    if Task.isCancelled { return }
                    guard status == .authorized else { return }
                    _ = await cameraSessionController.configureIfNeeded()
                    if Task.isCancelled { return }
                    // Resume the live background that was suspended in
                    // `onDisappear` once the user returns to the Clock tab.
                    let shouldResume = await MainActor.run {
                        isCameraBackgroundEnabled && scenePhase == .active
                    }
                    if shouldResume {
                        _ = await cameraSessionController.startRunning()
                    }
                }

                openCameraIfRequested()
            }
            .onChange(of: opensCamera) {
                openCameraIfRequested()
            }
            .onDisappear {
                // Stop the capture session when leaving the Clock tab. Otherwise
                // the camera (high preset + per-frame video output) keeps running
                // on other tabs, draining battery and heating the device.
                // The background resumes automatically in `onAppear`.
                suspendCameraBackground()
            }
            .onChange(of: scenePhase) { oldValue, newValue in
                if newValue == .active {
                    loadCollections()
                    ensureValidSelectedCity(in: displayedClocks)
                    if isCameraBackgroundEnabled && !showFocusTime {
                        Task {
                            _ = await cameraSessionController.startRunning()
                        }
                    }
                    openCameraIfRequested()
                } else if newValue == .background {
                    // Not while just inactive, as under Control Center, a
                    // banner or an alert: restarting after each takes a while
                    cameraSessionController.stopRunning()
                }
            }
            .onChange(of: selectedDisplayPage) { _, newValue in
                // The camera background belongs to the Time page only; leaving it
                // (by swipe or the auto-switch to a freshly set timer) shuts the
                // camera down, including a toggle that is still preparing.
                guard newValue != .time,
                      isCameraBackgroundEnabled || isCameraPreparing else { return }
                disableCameraBackground()
            }
            .onChange(of: showLocalTime) { oldValue, newValue in
                ensureValidSelectedCity(in: displayedClocks)
            }
            .onChange(of: worldClocks) { oldValue, newValue in
                ensureValidSelectedCity(in: displayedClocks)
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Time Offset Arc View
struct TimeOffsetArcView: View {
    let timeOffset: TimeInterval
    let currentDate: Date  // 原始时间（未加偏移）
    let timeZone: TimeZone
    let size: CGFloat
    
    // 计算指定日期在给定时区的角度（弧度，从顶部顺时针）
    private func angleRadians(for date: Date) -> Double {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hour = Double(components.hour ?? 0)
        let minute = Double(components.minute ?? 0)
        let second = Double(components.second ?? 0)
        // 24小时制：0时在顶部，每小时15度
        // -90 度调整使 0 时在顶部（标准坐标系中0度在右边）
        let degrees = (hour + minute / 60 + second / 3600) * 15 - 90
        return degrees * .pi / 180
    }
    
    var body: some View {
        let adjustedDate = currentDate.addingTimeInterval(timeOffset)
        let startAngle = angleRadians(for: currentDate)
        let endAngle = angleRadians(for: adjustedDate)
        
        Path { path in
            let center = CGPoint(x: size / 2, y: size / 2)
            let radius = (size - 24) / 2
            
            path.addArc(
                center: center,
                radius: radius,
                startAngle: Angle(radians: startAngle),
                endAngle: Angle(radians: endAngle),
                clockwise: timeOffset < 0
            )
        }
        .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        .drawingGroup()
    }
}

// MARK: - Double Tap Tip
struct DoubleTapClockFaceTip: Tip {
    var title: Text {
        Text(String(localized: "Focus Time"))
    }
    
    var message: Text? {
        Text(String(localized: "Double-tap to focus on the selected time."))
    }
    
    var image: Image? {
        Image(systemName: "hand.rays.fill")
    }
    
    var options: [TipOption] {
        MaxDisplayCount(1)
    }
}

// MARK: - Analog Clock Face View
struct AnalogClockFaceView: View {
    /// The time right now, to the minute, which the face shows `timeOffset`
    /// away from.
    let now: Date
    @Binding var timeOffset: TimeInterval
    @Binding var showScrollTimeButtons: Bool
    let selectedTimeZone: TimeZone
    /// What the selected city's place is looked up by, for the sun over it.
    let selectedCityIdentifier: String
    let size: CGFloat
    let isFolded: Bool
    let worldClocks: [WorldClock]
    let showLocalTime: Bool
    @Binding var selectedCityId: UUID?
    let hapticEnabled: Bool
    @Binding var showDetailsSheet: Bool
    @Binding var showMoonPhaseView: Bool
    let weather: CurrentWeather?
    let showWeather: Bool
    let showTimeInsteadOfCityName: Bool
    
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("showArcIndicator") private var showArcIndicator = true
    @AppStorage("availableTimeEnabled") private var availableTimeEnabled = false
    @AppStorage("availableStartTime") private var availableStartTime = "09:00"
    @AppStorage("availableEndTime") private var availableEndTime = "17:00"
    @AppStorage("availableWeekdays") private var availableWeekdays = AvailableTimeDefaults.weekdays
    @AppStorage("additionalTimeDisplay") private var additionalTimeDisplay = "None"
    @AppStorage("showSunriseSunsetLines") private var showSunriseSunsetLines = true
    @AppStorage("showGoldenHour") private var showGoldenHour = false
    @AppStorage("showMinuteHand") private var showMinuteHand = true
    @AppStorage("showUTCHand") private var showUTCHand = true
    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    @AppStorage("continuousScrollMode") private var continuousScrollMode = true
    @AppStorage("showSkyDot") private var showSkyDot = true
    
    @State private var hideOtherHands = false
    @State private var lastRotationAngle: Double? = nil
    @State private var arcCitySwitchRotationDegrees: Double = 0
    private let rotationSecondsPerDegree: Double = 180
    private let focusedIconScale: CGFloat = 1.25 // icon scale
    private let focusedIconShift: CGFloat = 6 // icon shift
    @State private var hapticEngine: CHHapticEngine?
    @State private var hapticPlayer: CHHapticPatternPlayer?
    @State private var lastRotationHapticOffset: TimeInterval = 0
    
    private let doubleTapTip = DoubleTapClockFaceTip()

    /// The adjusted time the face shows. Worked out here, from the offset
    /// the face reads anyway, rather than handed in by the Clock tab's root
    /// view, which stays clear of reading it (see `TimeOffsetReader`).
    private var date: Date {
        now.addingTimeInterval(timeOffset)
    }

    private func angleDegrees(at location: CGPoint, in size: CGFloat) -> Double {
        let center = CGPoint(x: size / 2, y: size / 2)
        let dx = Double(location.x - center.x)
        let dy = Double(location.y - center.y)
        return atan2(dy, dx) * 180 / .pi
    }
    
    private func normalizedAngleDelta(_ delta: Double) -> Double {
        var value = delta
        if value > 180 {
            value -= 360
        } else if value < -180 {
            value += 360
        }
        return value
    }

    private func animateArcSwitchIfNeeded(from oldTimeZoneId: String, to newTimeZoneId: String) {
        guard showArcIndicator, timeOffset != 0, oldTimeZoneId != newTimeZoneId else { return }
        guard let oldTimeZone = TimeZone(identifier: oldTimeZoneId),
              let newTimeZone = TimeZone(identifier: newTimeZoneId) else { return }

        let oldOffset = Double(oldTimeZone.secondsFromGMT(for: now))
        let newOffset = Double(newTimeZone.secondsFromGMT(for: now))
        let deltaDegrees = normalizedAngleDelta((newOffset - oldOffset) / 240.0)
        guard deltaDegrees != 0 else { return }

        // Draw with new timezone immediately, then animate from old arc position.
        arcCitySwitchRotationDegrees = -deltaDegrees
        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
            arcCitySwitchRotationDegrees = 0
        }
    }
    
    
    private func prepareHaptics() {
        guard hapticEnabled && CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        
        do {
            if hapticEngine == nil {
                hapticEngine = try CHHapticEngine()
                let engine = hapticEngine
                
                hapticEngine?.stoppedHandler = { _ in
                    DispatchQueue.main.async {
                        do {
                            try engine?.start()
                        } catch {
                            print("Failed to restart haptic engine: \(error.localizedDescription)")
                        }
                    }
                }
                
                hapticEngine?.resetHandler = {
                    DispatchQueue.main.async {
                        do {
                            try engine?.start()
                        } catch {
                            print("Failed to restart haptic engine: \(error.localizedDescription)")
                        }
                    }
                }
            }
            
            try hapticEngine?.start()
            prepareHapticPlayer()
        } catch {
            print("Error creating/starting haptic engine: \(error.localizedDescription)")
        }
    }
    
    private func restartHapticEngine() {
        guard hapticEnabled && CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        
        do {
            try hapticEngine?.start()
            prepareHapticPlayer()
        } catch {
            print("Failed to restart haptic engine: \(error.localizedDescription)")
        }
    }
    
    private func prepareHapticPlayer() {
        guard let engine = hapticEngine else { return }
        
        do {
            let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
            let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.5)
            let tickEvent = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [sharpness, intensity],
                relativeTime: 0
            )
            let pattern = try CHHapticPattern(events: [tickEvent], parameters: [])
            hapticPlayer = try engine.makePlayer(with: pattern)
        } catch {
            print("Failed to create haptic player: \(error.localizedDescription)")
        }
    }
    
    private func ensureHapticEngineRunning() {
        guard hapticEnabled && CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        
        if hapticEngine == nil {
            prepareHaptics()
        } else {
            do {
                try hapticEngine?.start()
            } catch {
                restartHapticEngine()
            }
        }
    }
    
    private func playTickHaptic(intensity: Float = 0.50) {
        guard hapticEnabled && CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        ensureHapticEngineRunning()
        
        do {
            if let player = hapticPlayer {
                try player.start(atTime: CHHapticTimeImmediate)
            } else if let engine = hapticEngine {
                let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.20)
                let intensityParam = CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity)
                let tickEvent = CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [sharpness, intensityParam],
                    relativeTime: 0
                )
                let pattern = try CHHapticPattern(events: [tickEvent], parameters: [])
                let newPlayer = try engine.makePlayer(with: pattern)
                try newPlayer.start(atTime: CHHapticTimeImmediate)
            }
        } catch {
            print("Failed to play tick haptic: \(error.localizedDescription)")
            restartHapticEngine()
        }
    }
    
    private func checkAndPlayRotationHapticTick() {
        let tickInterval: TimeInterval = 1800
        let currentTicks = Int(timeOffset / tickInterval)
        let lastTicks = Int(lastRotationHapticOffset / tickInterval)
        if currentTicks != lastTicks {
            playTickHaptic(intensity: 0.5)
            lastRotationHapticOffset = timeOffset
        }
    }
    
    
    // MARK: - Sun Times Cache
    private struct SunTimesData {
        let sunrise: Date?
        let sunset: Date?
        let goldenHourStart: Date?
        let goldenHourEnd: Date?
    }
    
    private class SunTimesDataWrapper {
        let data: SunTimesData
        init(_ data: SunTimesData) { self.data = data }
    }
    
    private static let sunTimesCache: NSCache<NSString, SunTimesDataWrapper> = {
        let cache = NSCache<NSString, SunTimesDataWrapper>()
        cache.countLimit = 30
        return cache
    }()
    
    // Calculate sunrise and sunset times (with caching)
    private var sunTimes: SunTimesData? {
        guard let coordinates = TimeZoneCoordinates.getCoordinate(for: selectedCityIdentifier) else {
            return nil
        }
        
        // Create cache key based on day-level precision and city
        var calendar = Calendar.current
        calendar.timeZone = selectedTimeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let cacheKey = "\(selectedCityIdentifier)_sun_\(components.year ?? 0)_\(components.month ?? 0)_\(components.day ?? 0)" as NSString
        
        // Lock-free read from NSCache (thread-safe without blocking)
        if let cached = Self.sunTimesCache.object(forKey: cacheKey) {
            return cached.data
        }
        
        let events = SolarCalculator.events(
            latitude: coordinates.latitude,
            longitude: coordinates.longitude,
            date: date,
            timeZone: selectedTimeZone
        )
        
        let data = SunTimesData(
            sunrise: events.sunrise,
            sunset: events.sunset,
            goldenHourStart: events.eveningGoldenHourStart,
            goldenHourEnd: events.eveningGoldenHourEnd
        )
        Self.sunTimesCache.setObject(SunTimesDataWrapper(data), forKey: cacheKey)
        return data
    }
    
    // Calculate angle for a date (hour and minute extracted from the date)
    private func angleForDate(_ date: Date?) -> Double? {
        guard let date = date else { return nil }
        var calendar = Calendar.current
        calendar.timeZone = selectedTimeZone
        let components = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else { return nil }
        // 24-hour clock: full rotation = 24 hours
        let hourAngle = Double(hour) * 15.0 // 15 degrees per hour
        let minuteAngle = Double(minute) * 0.25 // 15/60 degrees per minute
        return hourAngle + minuteAngle
    }
    
    // Parse time string like "09:00" to (hour, minute)
    private func parseTimeString(_ timeString: String) -> (hour: Int, minute: Int) {
        let components = timeString.split(separator: ":")
        guard components.count == 2,
              let hour = Int(components[0]),
              let minute = Int(components[1]) else {
            return (9, 0)
        }
        return (hour, minute)
    }
    
    // Calculate position for available time indicator
    private func positionForTime(hour: Int, minute: Int, radius: CGFloat, center: CGFloat) -> CGPoint {
        let angleDegrees = Double(hour) * 15.0 + Double(minute) * 0.25 - 90
        let angleRadians = angleDegrees * .pi / 180
        let x = center + radius * CGFloat(cos(angleRadians))
        let y = center + radius * CGFloat(sin(angleRadians))
        return CGPoint(x: x, y: y)
    }
    
    private func getTime(in timeZone: TimeZone) -> (hour: Int, minute: Int) {
        getTime(in: timeZone, at: date)
    }

    private func getTime(in timeZone: TimeZone, at sourceDate: Date) -> (hour: Int, minute: Int) {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.hour, .minute], from: sourceDate)
        return (components.hour ?? 0, components.minute ?? 0)
    }

    // Get local time components
    private var localTime: (hour: Int, minute: Int) {
        getTime(in: TimeZone.current)
    }
    
    // Get UTC time components
    private var utcTime: (hour: Int, minute: Int) {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0, components.minute ?? 0)
    }

    // Get the minute and second the minute hand points at, in the selected
    // timezone: those the face shows when it's `now`, to the second.
    private func minuteHandTime(at now: Date) -> (minute: Int, second: Int) {
        var calendar = Calendar.current
        calendar.timeZone = selectedTimeZone
        let components = calendar.dateComponents([.minute, .second], from: now.addingTimeInterval(timeOffset))
        return (components.minute ?? 0, components.second ?? 0)
    }

    // Get time for a specific timezone
    private func getTime(for timeZoneIdentifier: String) -> (hour: Int, minute: Int) {
        getTime(for: timeZoneIdentifier, at: date)
    }

    private func getTime(for timeZoneIdentifier: String, at sourceDate: Date) -> (hour: Int, minute: Int) {
        guard let timeZone = TimeZone(identifier: timeZoneIdentifier) else {
            return (0, 0)
        }
        return getTime(in: timeZone, at: sourceDate)
    }

    private var clockHandTimeOffsetDegrees: Double {
        (timeOffset / 240.0).truncatingRemainder(dividingBy: 360)
    }

    private var localClockHandAngle: Double {
        clockHandAngle(in: TimeZone.current)
    }

    private func clockHandAngle(for timeZoneIdentifier: String) -> Double {
        guard let timeZone = TimeZone(identifier: timeZoneIdentifier) else {
            return clockHandTimeOffsetDegrees
        }
        return clockHandAngle(in: timeZone)
    }

    private func clockHandAngle(in timeZone: TimeZone) -> Double {
        let baseTime = getTime(in: timeZone, at: now)
        let hourAngle = Double(baseTime.hour) * 15.0
        let minuteAngle = Double(baseTime.minute) * 0.25
        return hourAngle + minuteAngle + clockHandTimeOffsetDegrees
    }
    
    // Group non-selected world clocks by time - show only one city per unique time
    // Also excludes times that match the selected city's time
    private var groupedNonSelectedClocks: [WorldClock] {
        // Get selected city's time if any
        var selectedTime: (hour: Int, minute: Int)? = nil
        if let cityId = selectedCityId,
           let selectedClock = worldClocks.first(where: { $0.id == cityId }) {
            selectedTime = getTime(for: selectedClock.timeZoneIdentifier)
        }
        
        var seenTimes: Set<String> = []
        var result: [WorldClock] = []
        
        for clock in worldClocks where clock.id != selectedCityId {
            let time = getTime(for: clock.timeZoneIdentifier)
            let key = "\(time.hour):\(time.minute)"
            
            // Skip if we already have a clock at this time
            if seenTimes.contains(key) {
                continue
            }
            
            // Skip if this time matches local time (when showLocalTime is enabled)
            if showLocalTime && time.hour == localTime.hour && time.minute == localTime.minute {
                continue
            }
            
            // Skip if this time matches the selected city's time
            if let selectedTime = selectedTime,
               time.hour == selectedTime.hour && time.minute == selectedTime.minute {
                continue
            }
            
            seenTimes.insert(key)
            result.append(clock)
        }
        
        return result
    }
    
    // Moon phase for the displayed day in the selected city, the same
    // day-level rule as the moon calendar (MoonDay). The moon's age is the
    // same everywhere on Earth and MoonAstronomy.snapshot costs
    // microseconds, so there is nothing to cache.
    private var moonPhase: MoonPhase {
        var calendar = Calendar.current
        calendar.timeZone = selectedTimeZone
        return MoonDay(containing: date, calendar: calendar).phase
    }

    private var moonPhaseIcon: String {
        moonPhase.symbolName
    }

    private var moonPhaseName: String {
        moonPhase.localizedName
    }

    private func collapseScrollButtonsIfNeeded() {
        guard showScrollTimeButtons else { return }
        withAnimation(.spring()) {
            showScrollTimeButtons = false
        }
    }

    /// Rain intensity in [0, 1] for the clock-face rain shader. Driven by the
    /// displayed weather (matching `SkyStarBackground`): returns 0 when Sky
    /// Colour is off, weather is hidden, or the current condition isn't rainy,
    /// which disables the effect.
    private var rainIntensity: Float {
        guard showSkyDot, showWeather, let condition = weather?.condition else { return 0 }
        return condition.rainIntensity
    }

    /// The sky the snow on the clock face falls out of: the one behind the
    /// clock, at the displayed time. Nil, with no snow, wherever the rain
    /// would be off too, and when it isn't snowing.
    private var snowSky: SkyColorGradient? {
        guard showSkyDot, showWeather, let condition = weather?.condition, condition.snowIntensity > 0 else { return nil }
        return SkyColorGradient(date: date, timeZoneIdentifier: selectedCityIdentifier, weatherCondition: condition)
    }

    /// Snow falling through the clock face, where the rain would be, into the
    /// snow that lies at the bottom. Both keep inside the glass's bright edge.
    private var snow: some View {
        let sky = snowSky
        return ZStack {
            if let sky {
                Group {
                    SnowFallView(sky: sky, isInFrame: true)
                    SnowCoverView(sky: sky, ground: .circle)
                }
                .transition(.opacity)
            }
        }
        .frame(width: max(size - 24, 0), height: max(size - 24, 0))
        .clipShape(Circle().inset(by: 1))
        .animation(.easeInOut(duration: 1), value: sky == nil)
        .allowsHitTesting(false)
    }

    var body: some View {
        ZStack {
            // Clock face background
            ClockFaceGlass(diameter: max(size - 24, 0))
                .contentShape(Circle())
                .onTapGesture(count: 2) {
                    if hapticEnabled {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    }
                    hideOtherHands.toggle()
                    doubleTapTip.invalidate(reason: .actionPerformed)
                }
                .popoverTip(doubleTapTip)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            guard continuousScrollMode else { return }
                            collapseScrollButtonsIfNeeded()
                            let angle = angleDegrees(at: value.location, in: size)
                            if let lastAngle = lastRotationAngle {
                                let delta = normalizedAngleDelta(angle - lastAngle)
                                if delta != 0 {
                                    timeOffset += delta * rotationSecondsPerDegree
                                    checkAndPlayRotationHapticTick()
                                }
                            } else {
                                NotificationCenter.default.post(
                                    name: NSNotification.Name("StopScrollTimeInertia"),
                                    object: nil
                                )
                                lastRotationHapticOffset = timeOffset
                            }
                            lastRotationAngle = angle
                        }
                        .onEnded { value in
                            guard continuousScrollMode else { return }
                            lastRotationHapticOffset = timeOffset
                            lastRotationAngle = nil
                        }
                )

            // Rain-on-glass effect sitting on the clock face, below all clock
            // markings. Fills a full square so the shader never samples
            // transparent pixels (which would show as black refractive halos),
            // then masks to the clock-face circle. `.plusLighter` keeps the dark
            // base from dimming the face so only the luminous drops read.
            if rainIntensity > 0 {
                Rectangle()
                    .fill(Color.black)
                    .frame(width: max(size - 24, 0), height: max(size - 24, 0))
                    .rainFallEffect(intensity: rainIntensity, dropScale: 0.6)
                    .mask {
                        Circle()
                            .frame(width: max(size - 24, 0), height: max(size - 24, 0))
                    }
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
            }

            snow

            // Time offset arc (显示滚动时间的起点到终点)
            if showArcIndicator && timeOffset != 0 {
                TimeOffsetArcView(
                    timeOffset: timeOffset,
                    currentDate: now,
                    timeZone: selectedTimeZone,
                    size: size
                )
                .rotationEffect(.degrees(arcCitySwitchRotationDegrees))
                .transition(.identity)
            }
            
            // Hour numbers
            HourNumbersView(size: size, isFolded: isFolded)
            
            
            // Golden hour indicator (yellow)
            if hasLifetimeAccess, showGoldenHour, let times = sunTimes,
               let goldenHourStartAngle = angleForDate(times.goldenHourStart),
               let goldenHourEndAngle = angleForDate(times.goldenHourEnd) {
                ResizedByScaling(size: size) { drawnSize in
                    // Golden hour arc fill
                    GoldenHourArcView(
                        startAngle: goldenHourStartAngle,
                        endAngle: goldenHourEndAngle,
                        size: drawnSize
                    )
                    
                    // Golden hour start line
                    GoldenHourLineView(
                        angle: goldenHourStartAngle,
                        size: drawnSize
                    )
                    
                    // Golden hour end line
                    GoldenHourLineView(
                        angle: goldenHourEndAngle,
                        size: drawnSize
                    )
                }
            }
            
            // Sunrise and Sunset indicator lines with daylight arc
            if showSunriseSunsetLines, let times = sunTimes {
                // Daylight arc fill between sunrise and sunset
                if let sunriseAngle = angleForDate(times.sunrise),
                   let sunsetAngle = angleForDate(times.sunset) {
                    ResizedByScaling(size: size) { drawnSize in
                        DaylightArcView(
                            sunriseAngle: sunriseAngle,
                            sunsetAngle: sunsetAngle,
                            size: drawnSize
                        )
                        
                        // Sunrise line
                        SunriseSunsetLineView(
                            angle: sunriseAngle,
                            size: drawnSize,
                            isSunrise: true
                        )
                        
                        // Sunset line
                        SunriseSunsetLineView(
                            angle: sunsetAngle,
                            size: drawnSize,
                            isSunrise: false
                        )
                    }
                }
            }
            
            // Available time indicators
            if hasLifetimeAccess, availableTimeEnabled, !availableWeekdays.isEmpty {
                let startTime = parseTimeString(availableStartTime)
                let endTime = parseTimeString(availableEndTime)
                let indicatorRadius = (size - 24) / 2 - 10
                let center = size / 2
                
                // Start time indicator
                Circle()
                    .glassEffect(.clear)
                    .frame(width: 6, height: 6)
                    .blendMode(.plusLighter)
                    .position(positionForTime(hour: startTime.hour, minute: startTime.minute, radius: indicatorRadius, center: center))
                
                // End time indicator
                Circle()
                    .glassEffect(.clear)
                    .frame(width: 6, height: 6)
                    .blendMode(.plusLighter)
                    .position(positionForTime(hour: endTime.hour, minute: endTime.minute, radius: indicatorRadius, center: center))
            }

            if hasLifetimeAccess, showMinuteHand {
                MinuteTickMarksView(size: size)
                    .allowsHitTesting(false)
            }
            
            // Sun/Weather icon
            Button {
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                showDetailsSheet = true
            } label: {
                Image(systemName: showWeather && weather != nil ? weather!.condition.icon : "sun.max.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .blendMode(.plusLighter)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .scaleEffect(hideOtherHands ? focusedIconScale : 1.0)
            .position(x: size / 2,  y: size / 2 + (size / 2 - 64) - (hideOtherHands ? focusedIconShift : 0))
            .contentTransition(.symbolEffect(.replace))
            .animation(.spring(), value: weather?.condition)
            .animation(.spring(), value: hideOtherHands)

            if hideOtherHands, showWeather, let weather {
                Text(weather.condition.displayName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
                    .position(x: size / 2, y: size / 2 + (size / 2 - 64) / 2)
            }
            
            // Moon phase icon
            Button {
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                showMoonPhaseView = true
            } label: {
                Image(systemName: moonPhaseIcon)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .blendMode(.plusLighter)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .scaleEffect(hideOtherHands ? focusedIconScale : 1.0)
            .position(x: size / 2, y: size / 2 - (size / 2 - 62) + (hideOtherHands ? focusedIconShift : 0))
            .contentTransition(.symbolEffect(.replace))
            .animation(.spring(), value: moonPhaseIcon)
            .animation(.spring(), value: hideOtherHands)

            if hideOtherHands {
                Text(moonPhaseName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
                    .position(x: size / 2, y: size / 2 - (size / 2 - 62) / 2)
                    .contentTransition(.numericText())
                    .animation(.spring(), value: moonPhaseName)
            }
            
            if hasLifetimeAccess, showMinuteHand {
                // A timeline of its own: it moves on every second, while the
                // rest of the face goes by the minute. Counted from `now`, so
                // it's at twelve just as the next minute shows.
                TimelineView(.periodic(from: now, by: 1)) { context in
                    let time = minuteHandTime(at: context.date)
                    MinuteHandView(minute: time.minute, second: time.second, size: size)
                }
                .allowsHitTesting(false)
            }
            
            
            // UTC Hand
            if additionalTimeDisplay == "UTC", showUTCHand {
                UTCClockHandView(
                    hour: utcTime.hour,
                    minute: utcTime.minute,
                    size: size
                )
                .allowsHitTesting(false)
            }
            
            // World clock hands with city labels (non-selected first)
            // Grouped by time to avoid overlapping labels - only one city shown per unique time
            // Hidden when hideOtherHands is true (double-tap to toggle)
            if !hideOtherHands {
                ForEach(groupedNonSelectedClocks) { clock in
                    let time = getTime(for: clock.timeZoneIdentifier)
                    ClockHandWithLabel(
                        cityId: clock.id,
                        cityName: clock.localizedCityName,
                        hour: time.hour,
                        minute: time.minute,
                        angle: clockHandAngle(for: clock.timeZoneIdentifier),
                        size: size,
                        isFolded: isFolded,
                        color: .white.opacity(0.25), // Hand colour
                        isSelected: false,
                        isLocal: false,
                        selectedCityId: $selectedCityId,
                        hapticEnabled: hapticEnabled,
                        showDetailsSheet: $showDetailsSheet,
                        showTimeInsteadOfCityName: showTimeInsteadOfCityName,
                        use24HourFormat: use24HourFormat
                    )
                }
            }
            
            // Local time hand (non-selected)
            if showLocalTime && selectedCityId != nil {
                ClockHandWithLabel(
                    cityId: nil,
                    cityName: String(localized: "Local"),
                    hour: localTime.hour,
                    minute: localTime.minute,
                    angle: localClockHandAngle,
                    size: size,
                    isFolded: isFolded,
                    color: .blue,
                    isSelected: false,
                    isLocal: true,
                    selectedCityId: $selectedCityId,
                    hapticEnabled: hapticEnabled,
                    showDetailsSheet: $showDetailsSheet,
                    showTimeInsteadOfCityName: showTimeInsteadOfCityName,
                    use24HourFormat: use24HourFormat
                )
            }
            
            // Selected city hand (rendered last to be on top)
            if let cityId = selectedCityId,
               let clock = worldClocks.first(where: { $0.id == cityId }) {
                let time = getTime(for: clock.timeZoneIdentifier)
                if !showLocalTime || time.hour != localTime.hour || time.minute != localTime.minute {
                    ClockHandWithLabel(
                        cityId: clock.id,
                        cityName: clock.localizedCityName,
                        hour: time.hour,
                        minute: time.minute,
                        angle: clockHandAngle(for: clock.timeZoneIdentifier),
                        size: size,
                        isFolded: isFolded,
                        color: .white.opacity(0.25),
                        isSelected: true,
                        isLocal: false,
                        selectedCityId: $selectedCityId,
                        hapticEnabled: hapticEnabled,
                        showDetailsSheet: $showDetailsSheet,
                        showTimeInsteadOfCityName: showTimeInsteadOfCityName,
                        use24HourFormat: use24HourFormat
                    )
                }
            } else if showLocalTime && selectedCityId == nil {
                // Local is selected - render on top
                ClockHandWithLabel(
                    cityId: nil,
                    cityName: String(localized: "Local"),
                    hour: localTime.hour,
                    minute: localTime.minute,
                    angle: localClockHandAngle,
                    size: size,
                    isFolded: isFolded,
                    color: .blue,
                    isSelected: true,
                    isLocal: true,
                    selectedCityId: $selectedCityId,
                    hapticEnabled: hapticEnabled,
                    showDetailsSheet: $showDetailsSheet,
                    showTimeInsteadOfCityName: showTimeInsteadOfCityName,
                    use24HourFormat: use24HourFormat
                )
            }
            
            // Center Circle
            Circle()
                .fill(.white)
                .frame(width: 8, height: 8)
        }
        .frame(width: size, height: size)
        .onChange(of: continuousScrollMode) { _, newValue in
            if !newValue {
                lastRotationAngle = nil
                lastRotationHapticOffset = timeOffset
            }
        }
        .onChange(of: selectedTimeZone.identifier) { oldValue, newValue in
            animateArcSwitchIfNeeded(from: oldValue, to: newValue)
        }
        .onChange(of: timeOffset) { _, newValue in
            if newValue == 0 {
                arcCitySwitchRotationDegrees = 0
            }
        }
        .onAppear {
            prepareHaptics()
        }
        .onDisappear {
            hapticEngine?.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            if hapticEnabled {
                restartHapticEngine()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            hapticEngine?.stop()
        }
    }
}

// MARK: - Clock Hand with Label
struct ClockHandWithLabel: View {
    let cityId: UUID?
    let cityName: String
    let hour: Int
    let minute: Int
    let angle: Double
    let size: CGFloat
    let isFolded: Bool
    let color: Color
    let isSelected: Bool
    let isLocal: Bool
    @Binding var selectedCityId: UUID?
    let hapticEnabled: Bool
    @Binding var showDetailsSheet: Bool
    let showTimeInsteadOfCityName: Bool
    let use24HourFormat: Bool
    
    // Format time string based on hour and minute
    private var timeString: String {
        if use24HourFormat {
            return String(format: "%02d:%02d", hour, minute)
        } else {
            let displayHour = hour % 12 == 0 ? 12 : hour % 12
            return String(format: "%d:%02d", displayHour, minute)
        }
    }
    
    // Display text - either city name or time
    private var displayText: String {
        showTimeInsteadOfCityName ? timeString : cityName
    }
    
    private var normalizedAngle: Double {
        let normalized = angle.truncatingRemainder(dividingBy: 360)
        return normalized >= 0 ? normalized : normalized + 360
    }
    
    // Counter-rotation: flip text 180° when pointing down/left to keep it readable
    private var textCounterRotation: Double {
        // When angle is greater than 180° (bottom half), flip the text
        normalizedAngle > 180 ? 180 : 0
    }
    
    // Hand color: white when selected, blue for Local when not selected
    private var handColor: Color {
        if isSelected {
            return .white
        }
        if isLocal {
            return .blue
        }
        return color
    }

    // Shorter on the folded iPhone Duo, and below the fold when it's partially
    // open in portrait, where the smaller clock would otherwise leave the
    // labels crowding the center
    private var labelLength: CGFloat {
        isFolded ? 80 : 95
    }

    // Whatever the label's length, its outer end stays just inside the hour
    // numbers
    private var labelCenterOffset: CGFloat {
        size / 2 - 47.5 - labelLength / 2
    }

    // Stop the hand at the inner edge of the label instead of its center.
    private var handLength: CGFloat {
        max(labelCenterOffset - labelLength / 2 + 2, 0)
    }
    
    var body: some View {
        ZStack {
            // Visual layer
            ZStack {
                // Hand line - positioned straight up
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(handColor)
                    .frame(width: (isSelected || isLocal) ? 2.5 : 1.25, height: handLength)
                    .offset(y: -handLength / 2)
                    .blendMode((isSelected || isLocal) ? .normal : .plusLighter)
                
                // City label - positioned straight up, at outer end, parallel to hand
                Group {
                    if isSelected {
                        // Selected (either Local or city) - white background
                        if isLocal {
                            HStack(spacing: 4) {
                                Image(systemName: "location.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.black)
                                Text(displayText)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.black)
                                    .contentTransition(.numericText())
                            }
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: labelLength)
                            .glassEffect(
                                .regular.tint(.white).interactive(),
                                in: Capsule(style: .continuous)
                            )
                        } else {
                            Text(displayText)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.black)
                                .contentTransition(.numericText())
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.vertical, 4)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: labelLength)
                                .glassEffect(
                                    .regular.tint(.white).interactive(),
                                    in: Capsule(style: .continuous)
                                )
                        }
                    } else if isLocal {
                        // Local not selected - blue style
                        HStack(spacing: 4) {
                            Image(systemName: "location.fill")
                                .font(.caption2.weight(.semibold))
                            Text(displayText)
                                .font(.caption.weight(.semibold))
                                .contentTransition(.numericText())
                        }
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: labelLength)
                        .glassEffect(
                            .regular.tint(.blue).interactive(),
                            in: Capsule(style: .continuous)
                        )
                    } else {
                        // Non-local not selected
                        Text(displayText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: labelLength)
                        .blendMode(.plusLighter)
                        .glassEffect(
                            .regular.tint(.black.opacity(0.10)).interactive(),
                            in: Capsule(style: .continuous)
                        )
                }
            }
                .animation(.smooth, value: showTimeInsteadOfCityName)
                .allowsHitTesting(false)
                // Rotate 90° to align parallel with hand, then flip if needed for readability
                .rotationEffectIgnoringLayout(.degrees(-90 + textCounterRotation))
                // Position closer to center
                .offset(y: -labelCenterOffset)
            }
            .animation(.none, value: angle)
            .rotationEffectIgnoringLayout(.degrees(angle))
            
            // Separate hit target so taps follow the rotated label's visible position.
            Color.clear
                .frame(width: labelLength, height: 28)
                .contentShape(Capsule(style: .continuous))
                .rotationEffect(.degrees(-90 + textCounterRotation))
                .offset(y: -labelCenterOffset)
                .rotationEffect(.degrees(angle))
                .onTapGesture {
                    if hapticEnabled {
                        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                        impactFeedback.impactOccurred()
                    }
                    // Open details sheet when tapping selected city
                    if isSelected {
                        showDetailsSheet = true
                    } else {
                        selectedCityId = cityId
                    }
                }
        }
        .frame(width: size, height: size)
    }
}

extension View {
    /// Adds `content` to the toolbar, preferring the iPhone Duo's vertical bar,
    /// which of its own accord only takes items that are plain images. Checked
    /// here rather than in the toolbar: its builder can't hide the newer type
    /// from earlier systems.
    @ViewBuilder
    func toolbarPreferringVerticalBar(_ content: some ToolbarContent) -> some View {
        if #available(iOS 27.1, *) {
            toolbar { content.axisBehavior(.verticalPreferred) }
        } else {
            toolbar { content }
        }
    }
}

/// A navigation bar button's look outside the bar: its symbol on a 48pt glass
/// circle. Applied through a button style so a menu's glass travels with it
/// into the open menu, and the whole circle takes taps.
private struct BarGlassCircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // The bar's symbol size and weight, which don't follow Dynamic Type
            .font(.system(size: 17, weight: .medium))
            .imageScale(.large)
            .foregroundStyle(.primary)
            .frame(width: 48, height: 48)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(.circle)
    }
}

private extension View {
    func rotationEffectIgnoringLayout(_ angle: SwiftUI.Angle, anchor: UnitPoint = .center) -> some View {
        modifier(_RotationEffect(angle: angle, anchor: anchor).ignoredByLayout())
    }

    /// Fades the view out toward its leading and trailing edges. The mask
    /// draws it on its own, so it is blended in plus-lighter as a whole.
    func plusLighterHorizontalEdgeFade() -> some View {
        mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.15),
                    .init(color: .black, location: 0.85),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .blendMode(.plusLighter)
    }
}

// MARK: - UTC Clock Hand
struct UTCClockHandView: View {
    let hour: Int
    let minute: Int
    let size: CGFloat
    
    private var angle: Double {
        let hourAngle = Double(hour) * 15.0
        let minuteAngle = Double(minute) * 0.25
        return hourAngle + minuteAngle
    }
    
    private var handLength: CGFloat {
        max(size / 2 - 20, 0)
    }
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.red)
                .frame(width: 2, height: handLength)
                .offset(y: -handLength / 2)
            
            Circle()
                .fill(.red)
                .frame(width: 8, height: 8)
                .offset(y: -handLength)
        }
        .animation(.none, value: angle)
        .rotationEffect(.degrees(angle))
    }
}

// MARK: - Minute Hand
struct MinuteHandView: View {
    let minute: Int
    let second: Int
    let size: CGFloat
    let color: Color
    private let tailLength: CGFloat = 24

    init(minute: Int, second: Int, size: CGFloat, color: Color = .white) {
        self.minute = minute
        self.second = second
        self.size = size
        self.color = color
    }
    
    private var angle: Double {
        Double(minute) * 6.0 + Double(second) * 0.1
    }
    
    private var forwardLength: CGFloat {
        max(size / 2 - 20, 0)
    }
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(color)
                .frame(width: 2, height: forwardLength + tailLength)
                .offset(y: -(forwardLength - tailLength) / 2)
            
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .offset(y: -forwardLength)
        }
        .animation(.none, value: angle)
        .rotationEffect(.degrees(angle))
    }
}

// MARK: - Minute Tick Marks
struct MinuteTickMarksView: View {
    let size: CGFloat
    
    private let tickLength: CGFloat = 10
    private let tickWidth: CGFloat = 2
    
    private var tickRadius: CGFloat {
        max(size / 2 - 63, 0)
    }
    
    var body: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { index in
                if index != 0 && index != 6 {
                    RoundedRectangle(cornerRadius: tickWidth / 2, style: .continuous)
                        .fill(.white.opacity(0.25))
                        .frame(width: tickWidth, height: tickLength)
                        .offset(y: -tickRadius)
                        .rotationEffect(.degrees(Double(index) * 30.0))
                        .blendMode(.plusLighter)
                }
            }
        }
    }
}

// MARK: - Daylight Arc View
struct DaylightArcView: View {
    let sunriseAngle: Double
    let sunsetAngle: Double
    let size: CGFloat
    
    var body: some View {
        let center = CGPoint(x: size / 2, y: size / 2)
        let radius = (size - 24) / 2
        
        // Convert to radians (subtract 90 to align with clock where 0 is at top)
        let startRadians = (sunriseAngle - 90) * .pi / 180
        let endRadians = (sunsetAngle - 90) * .pi / 180
        
        Path { path in
            path.move(to: center)
            path.addArc(
                center: center,
                radius: radius,
                startAngle: Angle(radians: startRadians),
                endAngle: Angle(radians: endRadians),
                clockwise: false
            )
            path.closeSubpath()
        }
        .fill(
            RadialGradient(
                colors: [
                    Color.white.opacity(0.1),
                    Color.white.opacity(0.0)
                ],
                center: .center,
                startRadius: 0,
                endRadius: radius
            )
        )
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

// MARK: - Golden Hour Arc View
struct GoldenHourArcView: View {
    let startAngle: Double
    let endAngle: Double
    let size: CGFloat
    
    var body: some View {
        let center = CGPoint(x: size / 2, y: size / 2)
        let radius = (size - 24) / 2
        
        // Convert to radians (subtract 90 to align with clock where 0 is at top)
        let startRadians = (startAngle - 90) * .pi / 180
        let endRadians = (endAngle - 90) * .pi / 180
        
        Path { path in
            path.move(to: center)
            path.addArc(
                center: center,
                radius: radius,
                startAngle: Angle(radians: startRadians),
                endAngle: Angle(radians: endRadians),
                clockwise: false
            )
            path.closeSubpath()
        }
        .fill(
            RadialGradient(
                colors: [
                    Color.yellow.opacity(0.20),
                    Color.clear
                ],
                center: .center,
                startRadius: 0,
                endRadius: radius
            )
        )
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

// MARK: - Sunrise/Sunset Line View
struct SunriseSunsetLineView: View {
    let angle: Double
    let size: CGFloat
    let isSunrise: Bool
    
    var body: some View {
        let center = CGPoint(x: size / 2, y: size / 2)
        let radius = (size - 24) / 2 - 50
        let angleRadians = (angle - 90) * .pi / 180
        let endPoint = CGPoint(
            x: center.x + radius * CGFloat(cos(angleRadians)),
            y: center.y + radius * CGFloat(sin(angleRadians))
        )
        
        Path { path in
            path.move(to: center)
            path.addLine(to: endPoint)
        }
        .stroke(
            LinearGradient(
                colors: [Color.white.opacity(0.25), Color.white.opacity(0)],
                startPoint: UnitPoint(x: 0.5, y: 0.5),
                endPoint: UnitPoint(
                    x: 0.5 + (radius / size) * CGFloat(cos(angleRadians)),
                    y: 0.5 + (radius / size) * CGFloat(sin(angleRadians))
                )
            ),
            style: StrokeStyle(
                lineWidth: 1.25,
                lineCap: .round
            )
        )
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

// MARK: - Golden Hour Line View
struct GoldenHourLineView: View {
    let angle: Double
    let size: CGFloat
    
    var body: some View {
        let center = CGPoint(x: size / 2, y: size / 2)
        let radius = (size - 24) / 2 - 50
        let angleRadians = (angle - 90) * .pi / 180
        let endPoint = CGPoint(
            x: center.x + radius * CGFloat(cos(angleRadians)),
            y: center.y + radius * CGFloat(sin(angleRadians))
        )
        
        Path { path in
            path.move(to: center)
            path.addLine(to: endPoint)
        }
        .stroke(
            LinearGradient(
                colors: [Color.yellow.opacity(0.25), Color.clear],
                startPoint: UnitPoint(x: 0.5, y: 0.5),
                endPoint: UnitPoint(
                    x: 0.5 + (radius / size) * CGFloat(cos(angleRadians)),
                    y: 0.5 + (radius / size) * CGFloat(sin(angleRadians))
                )
            ),
            style: StrokeStyle(
                lineWidth: 1.25,
                lineCap: .round
            )
        )
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

// MARK: - Digital Time Display
struct DigitalTimeDisplayView: View {
    /// Declaration order is the page (and dot) order: swipe right from Time
    /// for the Stopwatch, swipe left for the Timer.
    enum DisplayPage: Int, CaseIterable {
        case stopwatch
        case time
        case timer
    }

    let currentDate: Date
    /// Only read by the Time page's digits and date, through a
    /// `TimeOffsetReader`: a scrub redraws those two texts, not the pager.
    @Binding var timeOffset: TimeInterval
    let selectedTimeZone: TimeZone
    let use24HourFormat: Bool
    let weather: CurrentWeather?
    let showWeather: Bool
    let useCelsius: Bool
    let hapticEnabled: Bool
    let timerConfiguredSeconds: Int
    let timerEndDateEpoch: Double
    let timerIsPaused: Bool
    let timerPausedRemainingSeconds: Int
    let timerIsAdjusting: Bool
    let onTimerConfigureTap: () -> Void
    let stopwatch: StopwatchSnapshot
    let onStopwatchTap: () -> Void
    @Binding var selectedPage: DisplayPage
    let onDisplayPageChange: (DisplayPage) -> Void
    /// In a pane of its own (the open iPhone Duo, beside the clock in
    /// landscape or above the fold in portrait) the digits sit in the middle
    /// of the pane and the dots at its foot.
    let isInOwnPane: Bool
    /// In a pane of its own, the height from the top that the digits center
    /// in, when it isn't the pane's. It can run past the pane's bottom.
    let centeringHeight: CGFloat?
    let onTimeTap: () -> Void
    
    @AppStorage("dateStyle") private var dateStyle = "Relative"
    @State private var showsLapSheet = false

    init(
        currentDate: Date,
        timeOffset: Binding<TimeInterval>,
        selectedTimeZone: TimeZone,
        use24HourFormat: Bool,
        weather: CurrentWeather?,
        showWeather: Bool,
        useCelsius: Bool,
        hapticEnabled: Bool,
        timerConfiguredSeconds: Int,
        timerEndDateEpoch: Double,
        timerIsPaused: Bool,
        timerPausedRemainingSeconds: Int,
        timerIsAdjusting: Bool,
        onTimerConfigureTap: @escaping () -> Void,
        stopwatch: StopwatchSnapshot,
        onStopwatchTap: @escaping () -> Void,
        selectedPage: Binding<DisplayPage>,
        onDisplayPageChange: @escaping (DisplayPage) -> Void,
        isInOwnPane: Bool = false,
        centeringHeight: CGFloat? = nil,
        onTimeTap: @escaping () -> Void
    ) {
        self.currentDate = currentDate
        _timeOffset = timeOffset
        self.selectedTimeZone = selectedTimeZone
        self.use24HourFormat = use24HourFormat
        self.weather = weather
        self.showWeather = showWeather
        self.useCelsius = useCelsius
        self.hapticEnabled = hapticEnabled
        self.timerConfiguredSeconds = timerConfiguredSeconds
        self.timerEndDateEpoch = timerEndDateEpoch
        self.timerIsPaused = timerIsPaused
        self.timerPausedRemainingSeconds = timerPausedRemainingSeconds
        self.timerIsAdjusting = timerIsAdjusting
        self.onTimerConfigureTap = onTimerConfigureTap
        self.stopwatch = stopwatch
        self.onStopwatchTap = onStopwatchTap
        _selectedPage = selectedPage
        self.onDisplayPageChange = onDisplayPageChange
        self.isInOwnPane = isInOwnPane
        self.centeringHeight = centeringHeight
        self.onTimeTap = onTimeTap
    }

    private var hasConfiguredTimer: Bool {
        timerConfiguredSeconds > 0
    }

    private var timerEndDate: Date? {
        guard timerEndDateEpoch > 0 else { return nil }
        return Date(timeIntervalSince1970: timerEndDateEpoch)
    }

    /// Height of the top section (navigation bar to the face circle) the design
    /// was drawn for. The digits are full size from here up and scale down with
    /// the section below it.
    private static let designHeight: CGFloat = 140

    /// Digit size that goes with `designHeight`.
    private static let preferredDigitFontSize: CGFloat = 52

    /// Scales the digits with the section so they keep the design's proportions
    /// on screens where the section is shorter than `designHeight`.
    private static func digitFontSize(forAvailableHeight height: CGFloat) -> CGFloat {
        let scale = min(max(height / designHeight, 0), 1)
        return preferredDigitFontSize * scale
    }

    /// Height of a page's content: one line of digits over one subheadline
    /// subtitle. Font metrics rather than a measurement so the pager can be
    /// sized in the same layout pass; they match the rendered text to within
    /// a third of a point.
    private static func digitsBlockHeight(digitFontSize: CGFloat) -> CGFloat {
        let digitFont = UIFont.systemFont(ofSize: digitFontSize, weight: .light)
        let subtitleFont = UIFont.preferredFont(forTextStyle: .subheadline)
        return digitFont.lineHeight + subtitleFont.lineHeight
    }

    /// Height of the digits and their subtitle when the view is `height` tall.
    static func digitsBlockHeight(forAvailableHeight height: CGFloat) -> CGFloat {
        digitsBlockHeight(digitFontSize: digitFontSize(forAvailableHeight: height))
    }

    /// The time the Time page shows: the current one, `timeOffset` away.
    private func adjustedDate(timeOffset: TimeInterval) -> Date {
        currentDate.addingTimeInterval(timeOffset)
    }

    private func formattedTime(at date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = selectedTimeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if use24HourFormat {
            formatter.dateFormat = "HH:mm"
        } else {
            formatter.dateFormat = "h:mm"
        }
        return formatter.string(from: date)
    }

    private func formattedDateText(at date: Date) -> String {
        date.formattedDate(style: dateStyle, timeZone: selectedTimeZone)
    }

    private func timerRemainingSeconds(at date: Date) -> Int {
        if timerIsPaused {
            return max(0, min(timerPausedRemainingSeconds, 59 * 60 + 59))
        }

        guard let timerEndDate else { return 0 }
        let remaining = Int(ceil(timerEndDate.timeIntervalSince(date)))
        return max(remaining, 0)
    }

    private func formattedTimer(seconds: Int) -> String {
        let clampedSeconds = max(0, min(seconds, 59 * 60 + 59))
        let minutes = clampedSeconds / 60
        let remainingSeconds = clampedSeconds % 60
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }

    private func formattedConfiguredDuration(seconds: Int) -> String {
        let clampedSeconds = max(0, min(seconds, 59 * 60 + 59))
        let minutes = clampedSeconds / 60
        let remainingSeconds = clampedSeconds % 60

        if minutes > 0 && remainingSeconds > 0 {
            return String.localizedStringWithFormat(
                String(localized: "%d min %d sec"),
                minutes,
                remainingSeconds
            )
        }
        if minutes > 0 {
            return String.localizedStringWithFormat(String(localized: "%d min"), minutes)
        }
        return String.localizedStringWithFormat(String(localized: "%d sec"), remainingSeconds)
    }
    
    private func triggerPageHapticIfNeeded() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .rigid)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }

    @ViewBuilder
    private func timePage(digitFontSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            Button(action: onTimeTap) {
                TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                    Text(formattedTime(at: adjustedDate(timeOffset: timeOffset)))
                        .font(.system(size: digitFontSize))
                        .fontWeight(.light)
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                }
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())

            HStack(spacing: 4) {
                if showWeather {
                    WeatherView(
                        weather: weather,
                        useCelsius: useCelsius
                    )
                }
                TimeOffsetReader(timeOffset: $timeOffset) { timeOffset in
                    Text(formattedDateText(at: adjustedDate(timeOffset: timeOffset)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .contentTransition(.numericText())
                }
            }
        }
    }

    @ViewBuilder
    private func timerPage(digitFontSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            if hasConfiguredTimer {
                // Timer Set
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = timerRemainingSeconds(at: context.date)
                    Text(formattedTimer(seconds: remaining))
                        .font(.system(size: digitFontSize))
                        .fontWeight(.light)
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(timerIsAdjusting ? .identity : .numericText(countsDown: true))
                        .animation(timerIsAdjusting ? nil : .spring(duration: 0.25), value: remaining)
                }

                Text(
                    String.localizedStringWithFormat(
                        String(localized: "Set to %@"),
                        formattedConfiguredDuration(seconds: timerConfiguredSeconds)
                    )
                )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
                    .monospacedDigit()
                    .contentTransition(timerIsAdjusting ? .identity : .numericText())
            } else {
                // No timer yet
                Button(action: onTimerConfigureTap) {
                    Text("00:00")
                        .font(.system(size: digitFontSize))
                        .fontWeight(.light)
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .blendMode(.plusLighter)
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                
                Text(String(localized: "Set Timer"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)
            }
        }
    }

    private func stopwatchSubtitle(at date: Date) -> String {
        guard !stopwatch.laps.isEmpty else {
            return String(localized: "Stopwatch")
        }
        let lapLabel = String.localizedStringWithFormat(
            String(localized: "Lap %d"),
            stopwatch.currentLapNumber
        )
        let lapTime = StopwatchTimeFormatter.string(from: stopwatch.currentLapElapsed(at: date))
        return "\(lapLabel) · \(lapTime)"
    }

    @ViewBuilder
    private func stopwatchPage(digitFontSize: CGFloat) -> some View {
        // Digits only redraw while the stopwatch is running, as often as the
        // hands on its face
        TimelineView(.animation(minimumInterval: StopwatchClockFaceView.redrawInterval, paused: !stopwatch.isRunning)) { context in
            VStack(spacing: 0) {
                Button(action: onStopwatchTap) {
                    Text(StopwatchTimeFormatter.string(from: stopwatch.elapsed(at: context.date)))
                        .font(.system(size: digitFontSize))
                        .fontWeight(.light)
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(stopwatch.hasStarted ? .white : .primary)
                        .blendMode(stopwatch.hasStarted ? .normal : .plusLighter)
                        // Roll the digits back to zero on Reset only. `hasStarted`
                        // also flips on Start, so the animation is nil for that
                        // direction; the TimelineView's own updates never animate.
                        .contentTransition(.numericText(countsDown: true))
                        .animation(
                            stopwatch.hasStarted ? nil : .spring(duration: 0.25),
                            value: stopwatch.hasStarted
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())

                // Opens the full lap list, once there are laps
                Button {
                    guard !stopwatch.laps.isEmpty else { return }
                    if hapticEnabled {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    showsLapSheet = true
                } label: {
                    Text(stopwatchSubtitle(at: context.date))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .monospacedDigit()
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .allowsHitTesting(!stopwatch.laps.isEmpty)
            }
        }
    }
    
    // Top Dots
    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(DisplayPage.allCases, id: \.self) { page in
                Circle()
                    .fill(Color.white.opacity(page == selectedPage ? 1.0 : 0.25))
                    .frame(width: 6, height: 6)
            }
        }
        .blendMode(.plusLighter)
        .animation(.spring(duration: 0.25), value: selectedPage)
    }
    
    var body: some View {
        // The section is shared out dynamically: the pager hugs its digits and
        // the three spacers split what is left equally, so the dots sit halfway
        // between the subtitle and the clock face, and the digits halfway
        // between the navigation bar and the dots.
        GeometryReader { geometry in
            // Globally, as the pages measure themselves: next to a vertical
            // bar on the leading edge (the iPhone Duo's left pane) the pager
            // doesn't start at the window's edge
            let viewportMidX = geometry.frame(in: .global).midX
            let digitFontSize = Self.digitFontSize(forAvailableHeight: geometry.size.height)

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                TabView(selection: $selectedPage) {
                    stopwatchPage(digitFontSize: digitFontSize)
                        .edgeChromaticSwipeEffect(viewportMidX: viewportMidX)
                        .tag(DisplayPage.stopwatch)

                    timePage(digitFontSize: digitFontSize)
                        .edgeChromaticSwipeEffect(viewportMidX: viewportMidX)
                        .tag(DisplayPage.time)

                    timerPage(digitFontSize: digitFontSize)
                        .edgeChromaticSwipeEffect(viewportMidX: viewportMidX)
                        .tag(DisplayPage.timer)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                // A paged TabView takes all the height it is offered and has no
                // ideal height of its own, so size it to its digits explicitly.
                .frame(height: Self.digitsBlockHeight(digitFontSize: digitFontSize))
                // Pages fade out toward the sides mid-swipe instead of being
                // cut off at the pager's edges
                .plusLighterHorizontalEdgeFade()

                Spacer(minLength: 0)

                if !isInOwnPane {
                    pageDots

                    Spacer(minLength: 0)
                }
            }
            .padding(.bottom, geometry.size.height - (centeringHeight ?? geometry.size.height))
            .frame(width: geometry.size.width, height: geometry.size.height)
            .overlay(alignment: .bottom) {
                if isInOwnPane {
                    // In landscape, level with Slide to Adjust in the clock
                    // column, which is 52pt tall and 8pt off the bottom
                    pageDots
                        .frame(height: 52)
                        .padding(.bottom, 8)
                }
            }
        }
        .onChange(of: hasConfiguredTimer) { oldValue, newValue in
            if !oldValue && newValue {
                withAnimation(.spring(duration: 0.25)) {
                    selectedPage = .timer
                }
            }
        }
        .onChange(of: selectedPage) { oldValue, newValue in
            guard oldValue != newValue else { return }
            triggerPageHapticIfNeeded()
            onDisplayPageChange(newValue)
        }
        .sheet(isPresented: $showsLapSheet) {
            StopwatchLapListSheet(laps: stopwatch.laps)
        }
    }
}
