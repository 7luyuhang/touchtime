//
//  SunCompassView.swift
//  touchtime
//
//  The sun over a city on a compass, north up, over the city's sky: the sun
//  on the dial's track where it is in the sky, and in the middle the watch's
//  Sun Compass triangle casting its shadow. Tapping the triangle goes live
//  for Local, as on the watch: the sun now, on a dial that turns with the
//  iPhone like the Compass app, and the iPhone's heading before the azimuths
//  in the cards. For another city, tapping it says so and offers to switch
//  to Local, live.
//  The moon button in the toolbar brings the moon in, on a track of its own
//  opening inside the sun's, with its moonrise and moonset, and its card a
//  swipe from the sun's.
//  The pill at the bottom scrubs through time, as in the moon details.
//  Opens full screen from the details' toolbar, or from the list's on the
//  open iPhone Duo in landscape, with the details beside the list.
//

import SwiftUI
import WeatherKit

struct SunCompassView: View {
    let cityName: String
    /// The city's time zone, which the date and time show in.
    let timeZoneIdentifier: String
    /// What the sun over the city is looked up by.
    let cityIdentifier: String
    /// The time scrolled to in the main view, which scrubbing starts from.
    let timeOffset: TimeInterval
    /// Whether tapping the triangle goes live. Only Local does, as on the
    /// watch: turning the iPhone finds the sun over where it is, not the city's.
    let canGoLive: Bool

    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showWeather") private var showWeather = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    // The committed scrub (seconds) plus the live drag translation, as in
    // the moon details
    @State private var accumulatedOffset: TimeInterval = 0
    @State private var dragOffset: CGFloat = 0
    @State private var lastHapticOffset: CGFloat = 0
    /// Whether a finger is on the pill. Not `dragOffset != 0`, which a drag
    /// passes through on its way back over where it started.
    @GestureState private var isDragging = false

    // Inertia scrolling, the fling's velocity decaying per display frame
    @State private var inertiaVelocity: CGFloat = 0
    @State private var inertiaActive = false
    @State private var lastInertiaHapticOffset: TimeInterval = 0
    @State private var frameDriver = ScrollTimeFrameDriver()
    /// Where a tapped sunrise or sunset springs the scrub to, rather than it
    /// slowing to a stop. Through the hours between, a frame at a time:
    /// animated, the sun would take the shorter way round, which can cut back
    /// across the night.
    @State private var inertiaTarget: TimeInterval?

    /// The top of the dial, in global coordinates, which the sky's clouds
    /// give out at. Nil until the dial is first laid out.
    @State private var dialTop: CGFloat?
    /// Whether the dial turns with the iPhone, which tapping the triangle
    /// turns on and off, and switching to Local turns on. Live is now, as on
    /// the watch, and the pill rests with its time for afterwards, as the
    /// moon details' does while its compass is open.
    @State private var isLive = false
    /// Which way the iPhone faces, which the stage turns the dial by and the
    /// cards show before the sun's and the moon's azimuths. Made the first
    /// time the view goes live, which asks for location access.
    @State private var liveHeading: LiveHeading?
    /// Whether the alert another city's triangle shows has switched the
    /// compass to Local.
    @State private var showsLocal = false
    /// Whether the moon's track is open inside the sun's, and its card a
    /// swipe from the sun's, which the moon button toggles. Left open, it's
    /// open again the next time the compass opens.
    @State private var showsMoon = UserDefaults.standard.bool(forKey: Self.showsMoonKey)
    /// Whether the moon is on the dial: while its track is open, and until
    /// it has closed again after `showsMoon`.
    @State private var isMoonOnDial = UserDefaults.standard.bool(forKey: Self.showsMoonKey)
    /// The moon button's taps so far, so only the last one's animation takes
    /// the moon off the dial.
    @State private var moonTaps = 0
    /// The card swiped to, the sun's unless the moon's is.
    @State private var scrolledCard: Card? = .sun

    /// An hour of scrubbing per 15 points of drag, as in the main view.
    private static let pointsPerHour: CGFloat = 15
    /// Haptic tick every hour of dragging.
    private static let hapticTickPoints: CGFloat = 15
    /// How the time springs to a tapped sunrise, sunset, moonrise or moonset.
    private static let jumpSpring = Spring.smooth(duration: 0.8)
    /// How long the moon's track takes to open or close.
    private static let moonTrackDuration = 0.5
    /// Keeps `showsMoon` for the next time the compass opens.
    private static let showsMoonKey = "sunCompassShowsMoon"
    /// At regular width (the unfolded iPhone Duo) the card and the pill keep
    /// to Slide to Adjust's width in the list's phone-wide column.
    private static let maxControlsWidth: CGFloat = 398
    /// Beside the content, with the cards' dots in it on the right.
    private static let margin: CGFloat = 24
    /// Of the border the cards scroll inside.
    private nonisolated static let cardCornerRadius: CGFloat = 20

    /// The cards under the dial.
    private enum Card {
        case sun
        case moon
    }

    private var scrubOffset: TimeInterval {
        accumulatedOffset + TimeInterval(dragOffset / Self.pointsPerHour) * 3600
    }

    /// Scrubbed from the time the view opened on, and not live, when the
    /// resting pill has no reset.
    private var isScrubbed: Bool {
        !isLive && (accumulatedOffset != 0 || dragOffset != 0)
    }

    /// While the time follows the finger, coasts, or springs to a tapped
    /// sunrise or sunset, which everything showing it keeps up with rather
    /// than easing after.
    private var isScrubbing: Bool {
        isDragging || inertiaActive
    }

    /// The city opened on, or Local once the alert has switched to it.
    private var city: (name: String, timeZoneIdentifier: String, cityIdentifier: String) {
        if showsLocal {
            return (String(localized: "Local"), TimeZone.current.identifier, TimeZone.current.identifier)
        }
        return (cityName, timeZoneIdentifier, cityIdentifier)
    }

    /// The city's weather now, which grays its sky and brings its clouds, as
    /// in the details sheet.
    private var weatherCondition: WeatherCondition? {
        guard showWeather else { return nil }
        return weatherManager.weatherData[city.cityIdentifier]?.condition
    }

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let date = isLive ? context.date : context.date.addingTimeInterval(timeOffset + scrubOffset)
                let position = sunPosition(at: date)
                let moon = isMoonOnDial
                    ? SunCompassMoon(latitude: coordinate.latitude, longitude: coordinate.longitude, date: date)
                    : nil
                let dateText = isLive ? String(localized: "Now") : dateText(for: date)

                VStack(spacing: 24) {
                    SunCompassStage(
                        position: position,
                        sunriseAzimuth: SolarCalculator.sunriseAzimuth(latitude: coordinate.latitude, date: date),
                        sunPassesSouth: coordinate.latitude > SolarCalculator.subsolarPoint(date: date).latitude,
                        showsMoon: showsMoon,
                        moon: moon,
                        isScrubbing: isScrubbing,
                        canGoLive: canGoLive || showsLocal,
                        isLive: $isLive,
                        liveHeading: $liveHeading,
                        onTapHorizon: { crossing in
                            jump(to: crossing, now: context.date)
                        },
                        onSwitchToLocal: switchToLocal
                    ) { top in
                        dialTop = top
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    infoCards(sun: position, moon: showsMoon ? moon : nil)
                        .frame(maxWidth: horizontalSizeClass == .regular ? Self.maxControlsWidth : nil)

                    VStack(spacing: 16) {
                        scrubber
                            .overlay(alignment: .top) {
                                // Always in the hierarchy: inserted with `if`
                                // by the first scrub, it would restructure the
                                // pill and reset the drag under way.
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
                            .animation(isScrubbing ? nil : .spring(), value: dateText)
                            // Untracked, as the card's values are, so it stays
                            // centered mid-drag
                            .transaction { $0.tracksVelocity = false }
                            .blendMode(.plusLighter)
                    }
                    .frame(maxWidth: horizontalSizeClass == .regular ? Self.maxControlsWidth : nil)
                }
                .padding(.horizontal, Self.margin)
                .padding(.top, 16)
                .background {
                    // The clouds over the top, down to the dial, sized like the
                    // details' so a city's clouds are the same here. None until
                    // the dial is laid out, as they'd reach down across it, and
                    // no rain, which would cross it.
                    SkyBackgroundView(
                        date: date,
                        timeZoneIdentifier: city.cityIdentifier,
                        weatherCondition: weatherCondition,
                        showClouds: dialTop != nil,
                        cloudVariation: city.name,
                        cloudScale: SunriseSunsetSheet.cloudScale,
                        cloudsBottom: dialTop,
                        appliesCardChrome: false,
                        drawsOverBlack: true
                    )
                    .ignoresSafeArea()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .keepsNavigationBarAsCardsScroll()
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
                    Text(city.name)
                        .font(.headline)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    moonButton
                        // Its own quick change, not the track's
                        .animation(.smooth(duration: 0.3), value: showsMoon)
                }
            }
        }
        .onReceive(frameDriver.publisher) { dt in
            advanceInertia(dt: dt)
        }
        .onDisappear {
            stopInertia()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                stopInertia()
            }
        }
        .onChange(of: isLive) { _, isLive in
            if isLive {
                stopInertia()
            }
        }
        // Local's weather, once switched to, may not have been asked for yet
        .task(id: city.cityIdentifier) {
            guard showWeather else { return }
            await weatherManager.getWeather(for: city.cityIdentifier)
        }
    }

    /// The sun's card, and with the moon brought in, the moon's a swipe up
    /// from it in the same border, the sun's titles then naming the sun, and
    /// dots beside the border for which is showing. Bordered like the moon
    /// details' card.
    private func infoCards(sun position: SolarCalculator.Position, moon: SunCompassMoon?) -> some View {
        let sunCard = infoCard(
            azimuthTitle: moon == nil ? "Azimuth" : "Sun Azimuth",
            azimuth: position.azimuth,
            altitudeTitle: moon == nil ? "Altitude" : "Sun Altitude",
            altitude: sunAltitudeText(for: position.altitude)
        )
        let moonCard = moon.map { moon in
            infoCard(
                azimuthTitle: "Moon Azimuth",
                azimuth: moon.position.azimuth,
                altitudeTitle: "Moon Altitude",
                altitude: moonAltitudeText(for: moon)
            )
        }

        // Unseen, making the border as tall as the taller card, which the
        // cards then scroll through a page at a time
        return ZStack {
            sunCard
            moonCard
        }
        .hidden()
        .overlay {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    sunCard
                        .containerRelativeFrame(.vertical)
                        .overlay {
                            if moonCard != nil {
                                cardsDivider
                            }
                        }
                        .id(Card.sun)

                    if let moonCard {
                        moonCard
                            .containerRelativeFrame(.vertical)
                            .id(Card.moon)
                            .transition(.opacity)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            // The one more than half in, so the dots change halfway through
            // a swipe
            .scrollPosition(id: $scrolledCard, anchor: .center)
            .scrollIndicators(.hidden)
            // Still while the sun's card is alone
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            // Within the border's corners, which the divider between the
            // cards would otherwise cross
            .clipShape(RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous))
        }
        .background {
            RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                .blendMode(.plusLighter)
        }
        .overlay(alignment: .trailing) {
            if moon != nil {
                cardDots
                    // In the margin beside the border
                    .frame(width: Self.margin)
                    .offset(x: Self.margin)
                    .transition(.blurReplace)
            }
        }
        .onChange(of: scrolledCard) { _, card in
            // Swiped to, rather than back to the sun's as the moon's goes
            if card != nil, showsMoon, hapticEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    /// A direction and height.
    private func infoCard(
        azimuthTitle: LocalizedStringKey,
        azimuth: Double,
        altitudeTitle: LocalizedStringKey,
        altitude: String
    ) -> some View {
        VStack(spacing: 0) {
            infoRow(azimuthTitle) {
                AzimuthValue(azimuth: azimuth, liveHeading: isLive ? liveHeading : nil, isScrubbing: isScrubbing)
            }

            cardDivider
                .padding(.vertical, 16)

            infoRow(altitudeTitle) {
                InfoValue(text: altitude, isScrubbing: isScrubbing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
    }

    private var cardDivider: some View {
        Divider()
            .overlay(.white.opacity(0.10))
            .blendMode(.plusLighter)
    }

    /// Under the sun's card, from border to border, between it and the
    /// moon's as they scroll. Faded out within a corner's radius of the
    /// border's top and bottom, where it would lie along the border as
    /// either card comes to rest.
    private var cardsDivider: some View {
        Color.clear
            .overlay(alignment: .bottom) {
                cardDivider
            }
            .visualEffect { content, proxy in
                // The sun's card's frame, the divider along its bottom
                let card = proxy.frame(in: .scrollView(axis: .vertical))
                let fromBorder = min(-card.minY, card.maxY)
                return content.opacity(min(max(fromBorder / Self.cardCornerRadius, 0), 1))
            }
    }

    /// Which card is showing, the sun's above the moon's as they scroll.
    private var cardDots: some View {
        VStack(spacing: 8) {
            cardDot(isShowing: scrolledCard != .moon)
            cardDot(isShowing: scrolledCard == .moon)
        }
        .animation(.smooth(duration: 0.2), value: scrolledCard)
    }

    private func cardDot(isShowing: Bool) -> some View {
        Circle()
            .fill(.white.opacity(isShowing ? 1 : 0.3))
            .frame(width: 6, height: 6)
            .blendMode(.plusLighter)
    }

    private func infoRow(_ title: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)
                // The sun's, as the moon comes and goes
                .contentTransition(.numericText())

            Spacer()

            value()
        }
    }

    private func sunAltitudeText(for altitude: Double) -> String {
        guard altitude > SolarCalculator.horizonAltitude else {
            return String(localized: "Below Horizon")
        }
        return degreesText(max(0, SolarCalculator.apparentAltitude(geometric: altitude)))
    }

    /// Below the horizon by the same measure as its moonrise and moonset, as
    /// in the moon details.
    private func moonAltitudeText(for moon: SunCompassMoon) -> String {
        guard moon.position.altitude > MoonAstronomy.riseSetAltitude else {
            return String(localized: "Below Horizon")
        }
        return degreesText(max(0, moon.apparentAltitude))
    }

    private var scrubber: some View {
        // The chevrons are plain images with tap gestures, not Buttons: a drag
        // that starts on a Button gets captured by it and never reaches the
        // pill's drag gesture, while a tap gesture fails as soon as the finger
        // moves and lets the drag through.
        // Resting, dimmed, while live
        HStack {
            Image(systemName: "chevron.left")
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .opacity(isLive ? 0.3 : 1)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
                .onTapGesture {
                    step(byHours: -1)
                }

            Spacer(minLength: 0)

            // Moves 1:1 with the finger
            ScrollTimeDotsIndicator(
                scrollOffset: dragOffset + CGFloat(accumulatedOffset / 3600) * Self.pointsPerHour
            )
            .opacity(isLive ? 0.3 : 1)

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .opacity(isLive ? 0.3 : 1)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
                .onTapGesture {
                    step(byHours: 1)
                }
        }
        .padding(.horizontal, 12)
        .font(.subheadline)
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        // Before the glass, so the border follows the interactive glass as it
        // deforms
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
        .contentShape(Capsule(style: .continuous))
        .glassEffect(.regular.interactive())
        .gesture(scrubGesture)
        .allowsHitTesting(!isLive)
    }

    private var scrubGesture: some Gesture {
        DragGesture()
            .updating($isDragging) { _, isDragging, _ in
                isDragging = true
            }
            .onChanged { value in
                stopInertia()
                dragOffset = value.translation.width
                checkAndPlayHapticTick()
            }
            .onEnded { value in
                // The sum stays the same, so nothing on screen jumps
                accumulatedOffset += TimeInterval(dragOffset / Self.pointsPerHour) * 3600
                dragOffset = 0
                lastHapticOffset = 0

                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }

                startInertiaScroll(velocity: value.velocity.width)
            }
    }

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

    private var moonButton: some View {
        // One button whose tint changes, as the moon details' compass button
        Button(action: toggleMoon) {
            Image(systemName: "moon.fill")
                .foregroundStyle(showsMoon ? Color.black : Color.white)
        }
        .buttonStyle(.borderedProminent)
        .tint(showsMoon ? Color.white : Color.clear)
        .accessibilityLabel("Moon")
        .accessibilityAddTraits(showsMoon ? .isSelected : [])
    }

    private func toggleMoon() {
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        let opening = !showsMoon
        UserDefaults.standard.set(opening, forKey: Self.showsMoonKey)
        if opening {
            isMoonOnDial = true
        }
        moonTaps += 1
        let tap = moonTaps
        withAnimation(.smooth(duration: Self.moonTrackDuration)) {
            showsMoon = opening
            if !opening {
                // Back from the moon's card as it goes
                scrolledCard = .sun
            }
        } completion: {
            // Off once the track has closed. An earlier tap's animation
            // counts as done when it would have ended, though a later one may
            // still be moving the track
            if !opening, tap == moonTaps {
                isMoonOnDial = false
            }
        }
    }

    private func step(byHours hours: Int) {
        stopInertia()
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        withAnimation(.spring()) {
            accumulatedOffset += TimeInterval(hours) * 3600
        }
    }

    /// Local in place of the city, live, as if its own triangle had been
    /// tapped.
    private func switchToLocal() {
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        withAnimation(.smooth) {
            showsLocal = true
            isLive = true
        }
    }

    /// To the sunrise or sunset of the day showing, or the moonrise or
    /// moonset of the moon's way across the sky showing, springing there
    /// through the hours between.
    private func jump(to crossing: HorizonCrossing, now: Date) {
        let date = now.addingTimeInterval(timeOffset + scrubOffset)
        let target: Date
        switch crossing {
        case .sunrise, .sunset:
            let events = SolarCalculator.events(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                date: date,
                timeZone: TimeZone(identifier: city.timeZoneIdentifier) ?? .current
            )
            target = crossing == .sunrise ? events.sunrise : events.sunset
        case .moonrise, .moonset:
            guard let pass = MoonAstronomy.pass(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                around: date
            ) else { return }
            target = crossing == .moonrise ? pass.moonrise : pass.moonset
        }

        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        // Not stopping the inertia first, so a tap mid-fling or mid-spring
        // carries on from its speed
        inertiaTarget = accumulatedOffset + target.timeIntervalSince(date)
        inertiaActive = true
        frameDriver.start()
    }

    /// Back to the time the view opened on.
    private func resetScrub() {
        stopInertia()

        if hapticEnabled {
            let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }

        withAnimation(.spring()) {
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

    // MARK: Inertia Scroll

    private func stopInertia() {
        inertiaActive = false
        inertiaVelocity = 0
        inertiaTarget = nil
        frameDriver.stop()
    }

    private func startInertiaScroll(velocity: CGFloat) {
        guard abs(velocity) > 200 else { return }

        let maxVelocity: CGFloat = 1000
        inertiaVelocity = min(max(velocity, -maxVelocity), maxVelocity)

        lastInertiaHapticOffset = accumulatedOffset
        inertiaActive = true
        frameDriver.start()
    }

    // In real time, so the 0.96-per-frame-at-60fps feel is the same on 60 Hz
    // and 120 Hz displays
    private func advanceInertia(dt: CFTimeInterval) {
        guard inertiaActive else {
            frameDriver.stop()
            return
        }

        if let inertiaTarget {
            // The pill's points per second, as seconds of time per second
            var velocity = TimeInterval(inertiaVelocity / Self.pointsPerHour) * 3600
            Self.jumpSpring.update(value: &accumulatedOffset, velocity: &velocity, target: inertiaTarget, deltaTime: dt)
            inertiaVelocity = CGFloat(velocity / 3600) * Self.pointsPerHour
            // Within half a minute and all but still: the rest is too little to see
            if abs(inertiaTarget - accumulatedOffset) < 30, abs(velocity) < 600 {
                accumulatedOffset = inertiaTarget
                stopInertia()
            }
            return
        }

        let decelerationPerSecond = pow(0.96, 60.0)
        inertiaVelocity *= CGFloat(pow(decelerationPerSecond, Double(dt)))

        if abs(inertiaVelocity) < 5 {
            stopInertia()
            return
        }

        accumulatedOffset += TimeInterval(inertiaVelocity * CGFloat(dt) / Self.pointsPerHour) * 3600
        checkAndPlayInertiaHapticTick()
    }

    // Lighter while coasting, one tick per hour, the same spacing as the drag's
    private func checkAndPlayInertiaHapticTick() {
        guard hapticEnabled else { return }
        let tickInterval = TimeInterval(Self.hapticTickPoints / Self.pointsPerHour) * 3600
        let currentTicks = Int(accumulatedOffset / tickInterval)
        let lastTicks = Int(lastInertiaHapticOffset / tickInterval)
        if currentTicks != lastTicks {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.4)
            lastInertiaHapticOffset = accumulatedOffset
        }
    }

    /// e.g. "Dec 1 · 4:11 pm", in the city's time zone.
    private func dateText(for date: Date) -> String {
        let format = DetailsDateFormat(timeZoneIdentifier: city.timeZoneIdentifier, use24HourFormat: use24HourFormat)
        return "\(format.monthDay(date)) · \(format.time(date))"
    }

    private var coordinate: (latitude: Double, longitude: Double) {
        TimeZoneCoordinates.getCoordinate(for: city.cityIdentifier) ?? (latitude: 51.5074, longitude: -0.1278)
    }

    private func sunPosition(at date: Date) -> SolarCalculator.Position {
        SolarCalculator.position(latitude: coordinate.latitude, longitude: coordinate.longitude, date: date)
    }
}

// MARK: - Card

/// The sun's or the moon's azimuth, and live, once the iPhone's heading is
/// known, the heading before it, with the azimuth grayed like the card's
/// titles. A view of its own, so only it redraws as the iPhone turns.
private struct AzimuthValue: View {
    let azimuth: Double
    /// Nil unless live.
    let liveHeading: LiveHeading?
    let isScrubbing: Bool

    var body: some View {
        let heading = liveHeading?.heading

        HStack(spacing: 8) {
            if let heading {
                let bearing = CompassDial.bearing(heading)
                InfoValue(text: bearing, isScrubbing: isScrubbing)
                    .accessibilityLabel(Text("Heading \(bearing)"))
                    .transition(.blurReplace)
            }

            InfoValue(text: CompassDial.bearing(azimuth), isScrubbing: isScrubbing)
                .foregroundStyle(heading == nil ? .primary : .secondary)
                .blendMode(.plusLighter)
                // Read right after its title, before the heading in front of it
                .accessibilitySortPriority(1)
        }
        .accessibilityElement(children: .contain)
        // The compass's first heading comes in unanimated.
        .animation(.smooth, value: heading == nil)
    }
}

/// A value in the card, counting along as it changes.
private struct InfoValue: View {
    let text: String
    /// Whether the time is following the finger, which the value keeps up
    /// with rather than easing after.
    let isScrubbing: Bool

    var body: some View {
        Text(text)
            .font(.body)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(isScrubbing ? nil : .spring(), value: text)
            // Untracked: a drag's velocity tracking holds the text where
            // its last width put it until the drag slows, so a longer
            // value runs out of the card
            .transaction { $0.tracksVelocity = false }
    }
}

// MARK: - Stage

/// The dial, north up, with the sun on it and the triangle in its middle, in
/// the optical middle between the title and the card, and with the moon
/// brought in, the moon on its own track inside the sun's. Tapping the
/// triangle goes live for Local, as on the watch: the dial turns with the
/// iPhone like a compass, under the triangle pointing where the iPhone faces.
/// Apart from the rest of the view, which only changes by the minute or while
/// scrubbed, as the heading changes many times a second.
private struct SunCompassStage: View {
    /// The watch's Sun Compass color: the triangle's tint and the sun's color
    /// while live.
    private static let liveColor = Color.yellow
    private static let maxDialDiameter: CGFloat = 380
    /// How much of the room around the dial goes above it: a little less than
    /// half, as the middle looks low.
    private static let roomAbove: CGFloat = 0.42
    /// Degrees between the dial's labels, each felt as the iPhone turns past.
    private static let labelSpacing = 30.0

    let position: SolarCalculator.Position
    /// Degrees clockwise from north that the sun rises at that day, and sets
    /// as far round the other way. Nil through a polar day or night.
    let sunriseAzimuth: Double?
    /// Whether the sun goes round clockwise that day, passing south of
    /// overhead, rather than counterclockwise by the north.
    let sunPassesSouth: Bool
    /// Whether the moon's track is open inside the sun's, which the tracks
    /// follow.
    let showsMoon: Bool
    /// The moon, from its track starting to open until it has closed again.
    let moon: SunCompassMoon?
    /// Whether the time is following the finger, which the sun and the moon
    /// keep up with rather than easing after.
    let isScrubbing: Bool
    /// Whether tapping the triangle goes live, or says only Local can.
    let canGoLive: Bool
    /// Whether the dial turns with the iPhone, which tapping the triangle
    /// turns on and off.
    @Binding var isLive: Bool
    /// Which way the iPhone faces, made the first time the view goes live.
    @Binding var liveHeading: LiveHeading?
    /// Called with the sunrise, sunset, moonrise or moonset dot tapped.
    let onTapHorizon: (HorizonCrossing) -> Void
    /// Called from the alert that says only Local can go live, to switch to
    /// Local and go live there.
    let onSwitchToLocal: () -> Void
    /// Called with the top of the dial, in global coordinates, whenever it
    /// moves.
    let onDialTopChanged: (CGFloat) -> Void

    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsSunCompassAlert = false

    /// How far the dial is turned against the iPhone's heading, counting
    /// whole turns so it always turns the shorter way. A whole number of
    /// turns with north up.
    @State private var displayedHeading: Double = 0
    @State private var flippedLabels = CompassDial.flippedLabels(atHeading: 0)
    /// The sun's azimuth, counting whole turns like `displayedHeading`, so
    /// it moves the shorter way round.
    @State private var displayedAzimuth: Double?
    /// The moon's, likewise, while it's on the dial.
    @State private var displayedMoonAzimuth: Double?
    /// The dial label the heading last passed, in labels from north counting
    /// whole turns. Felt once until the heading is well away from it, however
    /// it wavers over it.
    @State private var lastPassedLabel: Int?

    /// Degrees clockwise from north that the top of the iPhone faces, while live.
    private var heading: Double? {
        isLive ? liveHeading?.heading : nil
    }

    var body: some View {
        // Where the sun is around the dial, turned with it.
        let sunAzimuth = (displayedAzimuth ?? position.azimuth) - displayedHeading

        GeometryReader { geometry in
            let diameter = max(min(geometry.size.width, geometry.size.height, Self.maxDialDiameter), 0)
            let layout = CompassDialLayout(diameter: diameter)

            ZStack {
                MoonTrackLayout(diameter: diameter, moonTrackProgress: showsMoon ? 1 : 0) { layout in
                    ZStack {
                        sunDial(layout: layout, sunAzimuth: sunAzimuth)

                        // Not there at all while the track is shut
                        if let moon, layout.moonTrackProgress > 0 {
                            moonTrack(moon, layout: layout)
                        }
                    }
                }

                SunCompassTriangle(
                    sunAzimuth: sunAzimuth,
                    sunAltitude: position.altitude,
                    isLive: isLive,
                    liveColor: Self.liveColor,
                    layout: layout,
                    onTap: tapTriangle
                )
            }
            .animation(isScrubbing ? nil : .smooth, value: displayedAzimuth)
            .frame(width: diameter, height: diameter)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .global).minY
            } action: { top in
                onDialTopChanged(top)
            }
            .position(
                x: geometry.size.width / 2,
                y: (geometry.size.height - diameter) * Self.roomAbove + diameter / 2
            )
        }
        .onChange(of: isLive) { _, isLive in
            if isLive {
                startCompass()
            } else {
                liveHeading?.stop()
            }
        }
        // Only while it's on screen.
        .onChange(of: scenePhase) { _, phase in
            guard isLive else { return }
            if phase == .active {
                startCompass()
            } else {
                liveHeading?.stop()
            }
        }
        .onDisappear {
            liveHeading?.stop()
        }
        .onChange(of: heading) { oldHeading, heading in
            if let heading {
                turnDial(to: heading, feelsLabels: oldHeading != nil)
            } else {
                // Back to north up by the nearer way.
                withAnimation(.smooth) {
                    displayedHeading = (displayedHeading / 360).rounded() * 360
                    flippedLabels = CompassDial.flippedLabels(atHeading: displayedHeading)
                }
                lastPassedLabel = nil
            }
        }
        .onChange(of: position.azimuth, initial: true) { oldAzimuth, newAzimuth in
            // At most half a turn either way.
            let turn = (newAzimuth - oldAzimuth + 540).truncatingRemainder(dividingBy: 360) - 180
            displayedAzimuth = (displayedAzimuth ?? oldAzimuth) + turn
        }
        .onChange(of: moon?.position.azimuth, initial: true) { oldAzimuth, newAzimuth in
            guard let oldAzimuth, let newAzimuth, let displayedMoonAzimuth else {
                // Straight there, coming onto the dial
                displayedMoonAzimuth = newAzimuth
                return
            }
            let turn = (newAzimuth - oldAzimuth + 540).truncatingRemainder(dividingBy: 360) - 180
            self.displayedMoonAzimuth = displayedMoonAzimuth + turn
        }
        // Untitled, as on the watch. Verbatim, so the string catalog doesn't
        // gain an empty key
        .alert(Text(verbatim: ""), isPresented: $showsSunCompassAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Switch to Local", action: onSwitchToLocal)
        } message: {
            Text("Sun Compass is only available for Local.")
        }
    }

    /// The dial, with the sun on its track and its way across the sky lit
    /// between its sunrise and sunset dots, read out as one.
    private func sunDial(layout: CompassDialLayout, sunAzimuth: Double) -> some View {
        ZStack {
            CompassDial(layout: layout, heading: displayedHeading, flippedLabels: flippedLabels)

            if let sunriseAzimuth {
                RiseSetGlow(
                    riseAzimuth: sunriseAzimuth,
                    // It sets as far round the other way as it rises
                    way: sunPassesSouth ? 360 - 2 * sunriseAzimuth : -2 * sunriseAzimuth,
                    heading: displayedHeading,
                    track: layout.sunTrack,
                    layout: layout
                )
                .transition(.opacity)

                HorizonDots(
                    riseAzimuth: sunriseAzimuth,
                    setAzimuth: 360 - sunriseAzimuth,
                    heading: displayedHeading,
                    discAzimuth: sunAzimuth,
                    discDiameter: layout.sunDiameter,
                    track: layout.sunTrack,
                    rising: .sunrise,
                    setting: .sunset,
                    layout: layout,
                    onTap: onTapHorizon
                )
                // Resting while live, as the pill does
                .allowsHitTesting(!isLive)
                .transition(.opacity)
            }

            SunOrbit(
                azimuth: sunAzimuth,
                isFilled: position.altitude > SolarCalculator.civilTwilightAltitude,
                isLive: isLive,
                liveColor: Self.liveColor,
                layout: layout
            )
            // Over a horizon dot, taps go through to it
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sun Position")
        .accessibilityValue(accessibilityValue)
        .accessibilityActions {
            if sunriseAzimuth != nil && !isLive {
                Button("Sunrise") {
                    onTapHorizon(.sunrise)
                }
                Button("Sunset") {
                    onTapHorizon(.sunset)
                }
            }
        }
    }

    /// The moon on its track, with its way across the sky lit between its
    /// moonrise and moonset dots as the sun's is, read out as the sun is.
    private func moonTrack(_ moon: SunCompassMoon, layout: CompassDialLayout) -> some View {
        ZStack {
            // Where the moon is around the dial, turned with it.
            let moonAzimuth = (displayedMoonAzimuth ?? moon.position.azimuth) - displayedHeading

            if let pass = moon.pass {
                RiseSetGlow(
                    riseAzimuth: pass.riseAzimuth,
                    way: pass.way,
                    heading: displayedHeading,
                    track: layout.moonTrack,
                    layout: layout
                )
                .transition(.opacity)

                HorizonDots(
                    riseAzimuth: pass.riseAzimuth,
                    setAzimuth: pass.setAzimuth,
                    heading: displayedHeading,
                    discAzimuth: moonAzimuth,
                    discDiameter: MoonOrbit.diameter(in: layout),
                    track: layout.moonTrack,
                    dotScale: layout.moonTrackProgress,
                    rising: .moonrise,
                    setting: .moonset,
                    layout: layout,
                    onTap: onTapHorizon
                )
                .allowsHitTesting(!isLive)
                .transition(.opacity)
            }

            MoonOrbit(
                azimuth: moonAzimuth,
                imageName: moon.imageName,
                layout: layout
            )
            .allowsHitTesting(false)
        }
        .animation(isScrubbing ? nil : .smooth, value: displayedMoonAzimuth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Moon Position")
        .accessibilityValue(String(
            format: String(localized: "Azimuth %@, altitude %@"),
            degreesText(moon.position.azimuth),
            degreesText(moon.apparentAltitude)
        ))
        .accessibilityActions {
            if moon.pass != nil && !isLive {
                Button("Moonrise") {
                    onTapHorizon(.moonrise)
                }
                Button("Moonset") {
                    onTapHorizon(.moonset)
                }
            }
        }
    }

    private func tapTriangle() {
        guard canGoLive else {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            showsSunCompassAlert = true
            return
        }
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        withAnimation(.smooth) {
            isLive.toggle()
        }
    }

    private func startCompass() {
        if liveHeading == nil {
            liveHeading = LiveHeading()
        }
        liveHeading?.start()
    }

    /// The sun's azimuth and altitude, as the moon compass reads its moon's.
    private var accessibilityValue: String {
        String(
            format: String(localized: "Azimuth %@, altitude %@"),
            degreesText(position.azimuth),
            degreesText(SolarCalculator.apparentAltitude(geometric: position.altitude))
        )
    }

    private func turnDial(to heading: Double, feelsLabels: Bool) {
        let target = displayedHeading + (heading - displayedHeading).remainder(dividingBy: 360)
        if feelsLabels {
            feelLabels(from: displayedHeading, to: target)
        }
        withAnimation(.smooth(duration: 0.3)) {
            displayedHeading = target
            flippedLabels = CompassDial.flippedLabels(atHeading: target, from: flippedLabels)
        }
    }

    /// A tick for each of the dial's labels the top of the iPhone turns past.
    private func feelLabels(from oldHeading: Double, to newHeading: Double) {
        if let lastPassedLabel, abs(newHeading - Double(lastPassedLabel) * Self.labelSpacing) > 5 {
            self.lastPassedLabel = nil
        }
        let oldLabel = Int((oldHeading / Self.labelSpacing).rounded(.down))
        let newLabel = Int((newHeading / Self.labelSpacing).rounded(.down))
        guard oldLabel != newLabel else { return }
        // Turning clockwise passes the label turned onto, and back the one
        // turned off.
        let passedLabel = newHeading > oldHeading ? newLabel : oldLabel
        guard passedLabel != lastPassedLabel else { return }
        lastPassedLabel = passedLabel
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        }
    }
}

/// Lays the dial out afresh each frame as the moon's track opens or closes,
/// so the rings, the glows, the dots, the sun and the moon all move together.
private struct MoonTrackLayout<Content: View>: View, Animatable {
    let diameter: CGFloat
    var moonTrackProgress: CGFloat
    @ViewBuilder let content: (CompassDialLayout) -> Content

    var animatableData: CGFloat {
        get { moonTrackProgress }
        set { moonTrackProgress = newValue }
    }

    var body: some View {
        content(CompassDialLayout(diameter: diameter, moonTrackProgress: moonTrackProgress))
    }
}

/// e.g. "34°", in whole degrees.
private func degreesText(_ degrees: Double) -> String {
    Measurement(value: degrees, unit: UnitAngle.degrees).formatted(.measurement(
        width: .narrow,
        usage: .asProvided,
        numberFormatStyle: .number.precision(.fractionLength(0))
    ))
}

// MARK: - Navigation Bar Minimization

private extension View {
    /// From iOS 27 the navigation bar can minimize as a scroll view scrolls,
    /// the cards' here as they're swiped to the moon's, taking the title with
    /// it and giving the dial the height.
    @ViewBuilder
    func keepsNavigationBarAsCardsScroll() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}
