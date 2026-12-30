//
//  MoonPhaseDetailsView.swift
//  touchtime
//
//  Created on 12/08/2026.
//

import SwiftUI

// MoonSnapshot and MoonAstronomy (the lightweight Duffett-Smith moon math
// this sheet scrubs with) live in Shared/MoonAstronomy.swift, so the
// widget extension's Moon Calendar widget can use the same computation.

// MARK: - Moon Phase Details View

struct MoonPhaseDetailsView: View {
    let timeZoneIdentifier: String
    /// The moment shown when the view opens (the tapped day).
    let initialDate: Date
    /// Scrubbing can't leave this window: the previous, current and next
    /// month, matching the pages of the moon phase calendar.
    let dateRange: ClosedRange<Date>
    /// What the moon calendar counts as now: the current time, moved by any
    /// time scrolled in the main view. Its day is the only one the compass
    /// button shows on.
    let calendarNow: Date
    /// Where the city is, for the moon compass. Without it the compass
    /// button is left out.
    var coordinate: (latitude: Double, longitude: Double)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("use24HourFormat") private var use24HourFormat = false

    // Committed scrub offset (seconds relative to initialDate) plus the live
    // drag translation, mirroring ScrollTimeView's accumulate-then-commit model.
    @State private var accumulatedOffset: TimeInterval = 0
    @State private var dragOffset: CGFloat = 0
    @State private var lastHapticOffset: CGFloat = 0

    // Inertia scrolling, same physics as ScrollTimeView: the fling velocity
    // decays per display frame via the shared CADisplayLink driver.
    @State private var inertiaVelocity: CGFloat = 0
    @State private var inertiaActive = false
    @State private var lastInertiaHapticOffset: TimeInterval = 0
    @State private var frameDriver = ScrollTimeFrameDriver()

    // A reset plays the moon back through the phases between, and the tape
    // with it. Counted, so only a reset animates them this way.
    @State private var rewindCount = 0
    @State private var rewindAnimation = Animation.smooth

    // Center of the day range already prefetched into MoonPhaseCache
    @State private var prefetchAnchor: Date? = nil

    // Moon compass: where the moon is at the time the sheet shows, on a
    // dial. It's only there on today, and the scrubber rests while it's open.
    @State private var isCompassMode = false
    /// Whether the compass button shows, which follows `isShowingToday`
    /// without animation, though a step or the reset changes the day in
    /// one: removed animated from the iPhone Duo's vertical bar, the button
    /// leaves its glass behind, empty.
    @State private var showsCompassButton = false
    /// The big moon's glow, off from the moment the compass opens until the
    /// moon is back in the middle.
    @State private var showsMoonGlow = true

    /// One day of scrubbing per 60 points of drag.
    private static let pointsPerDay: CGFloat = 60
    /// Haptic tick every quarter day of dragging.
    private static let hapticTickPoints: CGFloat = 15
    private static let moonSize: CGFloat = 240
    /// The dial grows to fill the moon's space up to this.
    private static let maxDialDiameter: CGFloat = 320
    /// The most of the content's width the dial takes.
    private static let dialWidthFraction: CGFloat = 0.82
    /// The moon shrinking out to its place on the dial, or back.
    private static let compassTransitionDuration: TimeInterval = 0.5

    // The moon disc only spans ~86% of the source photo, the rest is black
    // margin. Scaling inside the circular clip crops the margin away,
    // matching DayCellView and MoonPhaseWidget.
    private static let discCropScale: CGFloat = 1.18

    init(
        timeZoneIdentifier: String,
        initialDate: Date,
        dateRange: ClosedRange<Date>,
        calendarNow: Date,
        coordinate: (latitude: Double, longitude: Double)? = nil
    ) {
        self.timeZoneIdentifier = timeZoneIdentifier
        self.initialDate = initialDate
        self.dateRange = dateRange
        self.calendarNow = calendarNow
        self.coordinate = coordinate
        _showsCompassButton = State(initialValue: calendar.isDate(initialDate, inSameDayAs: calendarNow))
    }

    private var timeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? .current
    }

    private var calendar: Calendar {
        var cal = Calendar.current
        cal.timeZone = timeZone
        return cal
    }

    /// Seconds scrubbed from initialDate, with the live drag.
    private var scrubOffset: TimeInterval {
        accumulatedOffset + TimeInterval(dragOffset / Self.pointsPerDay) * 86400
    }

    private var displayedDate: Date {
        initialDate.addingTimeInterval(scrubOffset)
    }

    /// Clamps a total scrub offset (seconds relative to initialDate) so the
    /// displayed date stays inside the allowed month window.
    private func clampedTotalOffset(_ offset: TimeInterval) -> TimeInterval {
        let minOffset = dateRange.lowerBound.timeIntervalSince(initialDate)
        let maxOffset = dateRange.upperBound.timeIntervalSince(initialDate)
        return min(max(offset, minOffset), maxOffset)
    }

    private var snapshot: MoonSnapshot {
        MoonAstronomy.snapshot(for: displayedDate)
    }

    /// Where the moon is over the city at the displayed time.
    private var moonPosition: MoonPosition? {
        guard let coordinate else { return nil }
        return MoonAstronomy.position(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            date: displayedDate
        )
    }

    /// Up by the same measure as moonrise and moonset in the details.
    private var isMoonUp: Bool {
        (moonPosition?.altitude ?? 90) > MoonAstronomy.riseSetAltitude
    }

    /// The compass is for today's moon: the calendar's today.
    private var isShowingToday: Bool {
        calendar.isDate(displayedDate, inSameDayAs: calendarNow)
    }

    // Phase for the displayed day: prefer the shared cache so the title
    // always matches the calendar grid, fall back to the same day-level
    // computation while the cache warms up.
    private var displayedDayPhase: MoonPhase {
        if let cached = MoonPhaseCache.shared.dayInfo(for: displayedDate, calendar: calendar) {
            return cached.phase
        }
        return MoonDay(containing: displayedDate, calendar: calendar).phase
    }

    private var phaseTitle: String {
        displayedDayPhase.localizedName
    }

    /// Number of bundled moon_scrub frames: one per ~6 hours of moon age,
    /// sampled age-uniformly from NASA SVS's hourly renders by
    /// scripts/fetch_moon_scrub_frames.py.
    private static let scrubFrameCount = 118
    /// Mean synodic month length in days, the age span the frames cover.
    private static let synodicMonthDays = 29.530589

    // Frame for the instantaneous moon age. Unlike the calendar grid's 30
    // daily moon_age images, the scrub set advances every quarter day —
    // the same spacing as the haptic ticks — so the moon changes
    // continuously while scrubbing.
    private func moonImageName(for date: Date) -> String {
        let ageDays = MoonAstronomy.snapshot(for: date).ageDays
        let steps = ageDays / Self.synodicMonthDays * Double(Self.scrubFrameCount)
        let index = Int(steps.rounded()) % Self.scrubFrameCount
        return String(format: "moon_scrub_%03d", index)
    }

    private var illuminationText: String {
        Int((snapshot.illuminatedFraction * 100).rounded()).formatted(.percent)
    }

    // Road-usage formatting converts to km or miles following the system
    // Measurement System setting (Language & Region), which the older
    // MeasurementFormatter ignores in favour of the region default.
    private static let distanceStyle = Measurement<UnitLength>.FormatStyle(
        width: .abbreviated,
        usage: .road,
        numberFormatStyle: .number.precision(.fractionLength(0))
    )

    private var distanceText: String {
        Measurement(value: snapshot.distanceKilometers, unit: UnitLength.kilometers)
            .formatted(Self.distanceStyle.locale(locale))
    }

    // Month and day without the year, following the locale
    // (e.g. "Aug 10" or "8月10日"). One per language the app has shown,
    // in a cache as the warm-up fills it from another thread.
    private static let dateFormatters = NSCache<NSString, DateFormatter>()

    private static func dateFormatter(for locale: Locale) -> DateFormatter {
        let key = locale.identifier as NSString
        if let cached = dateFormatters.object(forKey: key) {
            return cached
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        dateFormatters.setObject(formatter, forKey: key)
        return formatter
    }

    // Same 12/24-hour treatment as DetailsSheet's time labels
    private static let timeFormatter24: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let timeFormatter12: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        formatter.amSymbol = "am"
        formatter.pmSymbol = "pm"
        return formatter
    }()

    /// "Aug 10 · 10:24": scrubbed date (no year) and time of day.
    private var dateText: String {
        let dateFormatter = Self.dateFormatter(for: locale)
        dateFormatter.timeZone = timeZone

        let timeFormatter = use24HourFormat ? Self.timeFormatter24 : Self.timeFormatter12
        timeFormatter.timeZone = timeZone

        let date = displayedDate
        return "\(dateFormatter.string(from: date)) · \(timeFormatter.string(from: date))"
    }

    /// Prime locale-heavy formatters while the calendar is on screen, so the
    /// details sheet's first frame doesn't hitch on ICU setup.
    static func warmupFormatters() {
        _ = dateFormatter(for: Locale.current)
        _ = timeFormatter24
        _ = timeFormatter12
        // Formatting once primes the format style's ICU data
        _ = Measurement(value: 384400, unit: UnitLength.kilometers).formatted(distanceStyle.locale(Locale.current))
    }

    // True once the user scrubbed away from the initially opened moment,
    // unless the scrubber rests under the compass
    private var isScrubbed: Bool {
        !isCompassMode && (accumulatedOffset != 0 || dragOffset != 0)
    }

    // MARK: Sub Views

    private var moonImage: some View {
        ScrubPlayback(offset: scrubOffset) { offset in
            Image(moonImageName(for: initialDate.addingTimeInterval(offset)))
                .resizable()
                .scaledToFill()
                .scaleEffect(Self.discCropScale)
                .frame(width: Self.moonSize, height: Self.moonSize)
                .clipShape(Circle())
                .grayscale(1)
                // The playback picks the frames, which still swap in place
                .transaction { $0.animation = nil }
        }
        .animation(rewindAnimation, value: rewindCount)
    }

    /// The moon, and in the compass the dial it shrinks onto: out from the
    /// middle to where it is in the sky, by its direction around the dial.
    private var moonStage: some View {
        GeometryReader { geometry in
            // Narrower than the card under it, as in the design, unless
            // there's less height than that
            let diameter = min(
                geometry.size.width * Self.dialWidthFraction,
                geometry.size.height,
                Self.maxDialDiameter
            )
            let layout = CompassDialLayout(diameter: diameter)
            let position = moonPosition

            ZStack {
                // Both always here, shown by the same progress as the moon
                // (MoonCompassReveal) rather than inserted, so tapping the
                // compass open and shut quickly turns them back with it
                CompassDial(layout: layout)
                    .modifier(MoonCompassReveal(progress: isCompassMode ? 1 : 0))

                if let position {
                    MoonCompassReadout(
                        azimuth: position.azimuth,
                        altitude: isMoonUp
                            ? max(0, MoonAstronomy.apparentAltitude(
                                geocentric: position.altitude,
                                distanceKilometers: snapshot.distanceKilometers
                            ))
                            : nil
                    )
                    // Once the moon is mostly out of the middle, and gone
                    // before it comes back
                    .modifier(MoonCompassReveal(progress: isCompassMode ? 1 : 0, start: 0.65))
                }

                // Frames swap in place, never cross-fade: plusLighter adds
                // overlapping moons together, so a moon still fading out from
                // a chevron step's or reset's spring under the next drag frame
                // flashed near white. Clearing the animation also keeps those
                // springs from fading the swap.
                moonImage
                    .transaction { $0.animation = nil }
                    // The glow is off while the moon moves and on the dial.
                    // With it, the moon drew frames behind the rest of the
                    // transition: its 50pt blur, redrawn at every step of
                    // the shrink, is the costliest part of the moon.
                    .shadow(color: .white.opacity(showsMoonGlow ? 0.10 : 0), radius: showsMoonGlow ? 50 : 0)
                    .modifier(MoonOrbitEffect(
                        progress: isCompassMode ? 1 : 0,
                        azimuth: position?.azimuth ?? 0,
                        radius: layout.trackRadius,
                        trackScale: layout.moonDiameter / Self.moonSize
                    ))
                    // Last so opacity/shadow don't flatten it into an isolated layer.
                    .blendMode(.plusLighter)
            }
            .frame(width: diameter, height: diameter)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isCompassMode ? Text("Moon Compass") : Text(phaseTitle))
        .accessibilityValue(isCompassMode ? compassAccessibilityValue : illuminationText)
    }

    /// The moon's azimuth and altitude, as on the watch's Sun Position.
    private var compassAccessibilityValue: String {
        guard let position = moonPosition else { return "" }
        let degrees = Measurement<UnitAngle>.FormatStyle(
            width: .narrow,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
        return String(
            format: String(localized: "Azimuth %@, altitude %@"),
            Measurement(value: position.azimuth, unit: UnitAngle.degrees).formatted(degrees),
            Measurement(value: position.altitude, unit: UnitAngle.degrees).formatted(degrees)
        )
    }

    /// Opens and closes the moon compass, white while it's open.
    @ViewBuilder
    private var compassButton: some View {
        // One button whose tint changes, clear (the toolbar's usual glass)
        // or white: swapping a plain button for a prominent one morphed the
        // glass through a larger, empty circle when tapped quickly
        Button(action: toggleCompass) {
            Image(systemName: "safari")
                .foregroundStyle(isCompassMode ? Color.black : Color.white)
        }
        .buttonStyle(.borderedProminent)
        .tint(isCompassMode ? Color.white : Color.clear)
        .accessibilityLabel("Moon Compass")
        .accessibilityAddTraits(isCompassMode ? .isSelected : [])
    }

    private func infoRow(_ title: LocalizedStringKey, value: String) -> some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)

            Spacer()

            Text(value)
                .font(.body)
                .foregroundStyle(.primary)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }

    private var scrubber: some View {
        // The chevrons are plain images with tap gestures, not Buttons: a drag
        // that starts on a Button gets captured by it and never reaches the
        // pill's drag gesture, while a tap gesture fails as soon as the finger
        // moves and lets the drag through.
        // Resting, dimmed, while the compass shows the moon now
        let canStepBackward = !isCompassMode && stepTarget(byDays: -1) != nil
        let canStepForward = !isCompassMode && stepTarget(byDays: 1) != nil

        return HStack {
            Image(systemName: "chevron.left")
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .opacity(canStepBackward ? 1 : 0.3)
                .animation(.spring(), value: canStepBackward)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
                .onTapGesture {
                    step(byDays: -1)
                }

            Spacer(minLength: 0)

            // The tick tape scrolls with the scrub: committed offset plus the
            // live drag translation (their sum stays continuous across drag
            // end), converted at this view's 60-points-per-day mapping so it
            // moves 1:1 with the finger.
            ScrollTimeDotsIndicator(
                scrollOffset: dragOffset + CGFloat(accumulatedOffset / 86400) * Self.pointsPerDay
            )
            // In step with the moon as a reset plays it back
            .animation(rewindAnimation, value: rewindCount)
            .opacity(isCompassMode ? 0.3 : 1)

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .opacity(canStepForward ? 1 : 0.3)
                .animation(.spring(), value: canStepForward)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
                .onTapGesture {
                    step(byDays: 1)
                }
        }
        .padding(.horizontal, 12)
        .font(.subheadline)
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        // Same border treatment as the info card above: hairline white
        // stroke lifted with plusLighter. Applied before glassEffect so the
        // border lives inside the glass container and follows the interactive
        // glass as it deforms, instead of separating from it.
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
        .contentShape(Capsule(style: .continuous))
        .glassEffect(.regular.interactive())
        .gesture(scrubGesture)
        .allowsHitTesting(!isCompassMode)
    }

    private var scrubGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                // Grabbing the scrubber stops any ongoing inertia, like ScrollTimeView
                stopInertia()
                // Clamp the live translation so the displayed date can't
                // leave the allowed month window: dragging past the edge
                // goes dead and the haptic ticks stop with it.
                let proposedSeconds = accumulatedOffset
                    + TimeInterval(value.translation.width / Self.pointsPerDay) * 86400
                let clampedSeconds = clampedTotalOffset(proposedSeconds)
                dragOffset = CGFloat((clampedSeconds - accumulatedOffset) / 86400) * Self.pointsPerDay
                checkAndPlayHapticTick()
            }
            .onEnded { value in
                // Fold the drag into the committed offset without animation:
                // the sum stays constant so nothing on screen jumps.
                accumulatedOffset = clampedTotalOffset(
                    accumulatedOffset + TimeInterval(dragOffset / Self.pointsPerDay) * 86400
                )
                dragOffset = 0
                lastHapticOffset = 0

                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }

                startInertiaScroll(velocity: value.velocity.width)
            }
    }

    // MARK: Inertia Scroll

    private func stopInertia() {
        inertiaActive = false
        inertiaVelocity = 0
        frameDriver.stop()
    }

    // Start inertia scroll animation (same thresholds as ScrollTimeView)
    private func startInertiaScroll(velocity: CGFloat) {
        guard abs(velocity) > 200 else { return }

        // Cap the initial velocity to prevent extreme scrolling
        let maxVelocity: CGFloat = 1000
        inertiaVelocity = min(max(velocity, -maxVelocity), maxVelocity)

        lastInertiaHapticOffset = accumulatedOffset
        inertiaActive = true
        frameDriver.start()
    }

    // Per-frame integration of the inertia velocity, expressed in real time so
    // the 0.96-per-frame-at-60fps feel is identical on 60 Hz and 120 Hz displays.
    private func advanceInertia(dt: CFTimeInterval) {
        guard inertiaActive else {
            frameDriver.stop()
            return
        }

        let decelerationPerSecond = pow(0.96, 60.0)
        inertiaVelocity *= CGFloat(pow(decelerationPerSecond, Double(dt)))

        // Stop when velocity is negligible
        if abs(inertiaVelocity) < 5 {
            stopInertia()
            return
        }

        let deltaPoints = inertiaVelocity * CGFloat(dt)
        let proposedOffset = accumulatedOffset + TimeInterval(deltaPoints / Self.pointsPerDay) * 86400
        let clampedOffset = clampedTotalOffset(proposedOffset)
        accumulatedOffset = clampedOffset

        // Coasting into the edge of the month window stops the fling there
        if clampedOffset != proposedOffset {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            }
            stopInertia()
            return
        }

        checkAndPlayInertiaHapticTick()
    }

    // Lighter haptic while coasting, one tick per quarter day of time change
    // (the same spacing as the drag ticks at this view's scrub scale).
    private func checkAndPlayInertiaHapticTick() {
        guard hapticEnabled else { return }
        let tickInterval: TimeInterval = 21600

        let currentTicks = Int(accumulatedOffset / tickInterval)
        let lastTicks = Int(lastInertiaHapticOffset / tickInterval)

        if currentTicks != lastTicks {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.4)
            lastInertiaHapticOffset = accumulatedOffset
        }
    }

    /// Reset button floating above the scrubber, styled like
    /// ScrollTimeView's reset control.
    private var resetButton: some View {
        Button {
            resetScrub()
        } label: {
            Image(systemName: "arrow.counterclockwise")
                .font(.subheadline.weight(.semibold))
                .frame(width: 20, height: 20)
                .foregroundStyle(.black)
                .padding(.vertical, 5)
                .padding(.horizontal, 15)
                .contentShape(Capsule(style: .continuous))
                .glassEffect(.regular.tint(.white).interactive())
        }
        .buttonStyle(.plain)
    }

    // MARK: Actions

    // Where a one-day step would land; nil when it would leave the month window
    private func stepTarget(byDays days: Int) -> Date? {
        let target = calendar.date(byAdding: .day, value: days, to: displayedDate)
            ?? displayedDate.addingTimeInterval(TimeInterval(days) * 86400)
        return dateRange.contains(target) ? target : nil
    }

    private func step(byDays days: Int) {
        stopInertia()
        // Step through the calendar so DST shifts never skip a day
        guard let target = stepTarget(byDays: days) else { return }
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        withAnimation(.spring()) {
            accumulatedOffset = target.timeIntervalSince(initialDate)
        }
    }

    /// Opens the compass on the time the sheet shows, or closes it.
    private func toggleCompass() {
        stopInertia()
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        let opening = !isCompassMode
        if opening {
            // Off before the moon starts to move, unanimated
            showsMoonGlow = false
        }

        withAnimation(.smooth(duration: Self.compassTransitionDuration)) {
            isCompassMode = opening
        } completion: {
            // Back on once the moon is full size in the middle again, unless
            // the compass was opened again on the way
            if !isCompassMode {
                withAnimation(.smooth(duration: 0.3)) {
                    showsMoonGlow = true
                }
            }
        }
    }

    // Return to the initially opened moment, like ScrollTimeView's reset
    private func resetScrub() {
        stopInertia()

        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }

        withAnimation(.spring()) {
            // Longer the further back, so weeks of phases don't flash past
            rewindAnimation = .smooth(duration: min(0.5 + abs(scrubOffset) / 86400 * 0.03, 1.5))
            rewindCount += 1
            accumulatedOffset = 0
            dragOffset = 0
            lastHapticOffset = 0
            lastInertiaHapticOffset = 0
        }
    }

    private func checkAndPlayHapticTick() {
        guard hapticEnabled else { return }
        let currentTicks = Int(dragOffset / Self.hapticTickPoints)
        let lastTicks = Int(lastHapticOffset / Self.hapticTickPoints)
        if currentTicks != lastTicks {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
            lastHapticOffset = dragOffset
        }
    }

    // Keep MoonPhaseCache warm around the displayed day so the phase name
    // stays consistent with the calendar grid while scrubbing.
    // The age math is cheap enough to run inline, which also means the cache
    // is warm before this sheet's first frame instead of a version bump
    // re-rendering it mid-presentation.
    private func prefetchIfNeeded(force: Bool = false) {
        let displayed = displayedDate
        if !force,
           let anchor = prefetchAnchor,
           abs(displayed.timeIntervalSince(anchor)) < 5 * 86400 {
            return
        }
        prefetchAnchor = displayed

        let cal = calendar
        let dayStart = cal.startOfDay(for: displayed)
        let dates = (-12...12).compactMap { cal.date(byAdding: .day, value: $0, to: dayStart) }
        MoonPhaseCache.shared.prefetch(dates: dates, calendar: cal)
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // The moon's place and the room around it, which the dial
                // fills: at least as tall as the moon and the spacing either
                // side of it, so the moon sits where it did between spacers.
                moonStage
                    .frame(maxWidth: .infinity, minHeight: Self.moonSize + 48, maxHeight: .infinity)

                // Bordered card around the moon data, same corner treatment
                // as the cards in DetailsSheet (20pt continuous)
                VStack(spacing: 0) {
                    infoRow("Illumination", value: illuminationText)

                    Divider()
                        .overlay(.white.opacity(0.10))
                        .blendMode(.plusLighter)
                        .padding(.vertical, 16)

                    infoRow("Distance", value: distanceText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .background {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                        .blendMode(.plusLighter)
                }

                VStack(spacing: 16) {
                    scrubber
                        .overlay(alignment: .top) {
                            // Kept permanently in the hierarchy with property-driven
                            // visibility: inserting it with `if` mid-drag (the first
                            // scrub flips isScrubbed) restructures the pill that owns
                            // the drag gesture and resets it, freezing that drag.
                            resetButton
                                .opacity(isScrubbed ? 1 : 0)
                                .blur(radius: isScrubbed ? 0 : 8)
                                .scaleEffect(isScrubbed ? 1 : 0.8)
                                .offset(y: isScrubbed ? -42 : -34)
                                .allowsHitTesting(isScrubbed)
                                .animation(.spring(), value: isScrubbed)
                        }

                    Text(dateText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .blendMode(.plusLighter)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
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

                ToolbarItem(placement: .principal) {
                    Text(phaseTitle)
                        .font(.headline)
                        .contentTransition(.numericText())
                        .animation(.spring(), value: phaseTitle)
                }

                if coordinate != nil && showsCompassButton {
                    ToolbarItem(placement: .topBarTrailing) {
                        compassButton
                            // Its own quick change, not the moon's
                            .animation(.smooth(duration: 0.3), value: isCompassMode)
                    }
                }
            }
            .presentationDetents([.height(600)])
            // Custom background replaces the default Liquid Glass, avoiding
            // its compositing artifacts during interactive dismissal: solid
            // black on top fading to fully transparent at the bottom.
            .presentationBackground {
                LinearGradient(
                    colors: [.black, .black.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .onReceive(frameDriver.publisher) { dt in
            advanceInertia(dt: dt)
        }
        .onAppear {
            prefetchIfNeeded(force: true)
        }
        .onDisappear {
            stopInertia()
        }
        .onChange(of: displayedDate) { _, _ in
            prefetchIfNeeded()
        }
        .onChange(of: isShowingToday) { _, isShowingToday in
            var update = Transaction()
            update.disablesAnimations = true
            withTransaction(update) {
                showsCompassButton = isShowingToday
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else {
                stopInertia()
                return
            }
            // iOS may purge the NSCache-backed moon data while backgrounded;
            // re-prefetch so the phase title doesn't fall back mid-scrub.
            prefetchIfNeeded(force: true)
        }
    }
}

// MARK: - Scrub Playback

/// Rebuilds its content at every offset on the way as an animation moves the
/// scrub, so a reset takes the moon back through the phases between instead
/// of swapping straight to the last one.
private struct ScrubPlayback<Content: View>: View, Animatable {
    var offset: TimeInterval
    @ViewBuilder let content: (TimeInterval) -> Content

    var animatableData: TimeInterval {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        content(offset)
    }
}
