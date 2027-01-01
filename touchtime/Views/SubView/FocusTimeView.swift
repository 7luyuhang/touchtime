//
//  FocusTimeView.swift
//  touchtime
//
//  Full screen from the Tools menu or the time slider's quick actions: the sky
//  on the upper half, the time in the middle of it in Liquid Glass, and on the
//  lower half water that mirrors both. With the iPhone Duo stood half folded,
//  they meet at the fold. A swipe down goes up through the clouds, to the sky
//  over them, and another comes back down to the water: see Climb.swift. A tap
//  on the clouds drives them apart there: see AloftGust.swift.
//

import CoreText
import SwiftUI
import WeatherKit

/// The city whose time and sky Focus Time shows.
struct FocusTimeCity: Identifiable {
    /// Its clock's in the list, or nil for the local time.
    let id: UUID?
    /// Nil for the local time, which goes without a name.
    let name: String?
    let timeZoneIdentifier: String
    /// What the city's place is looked up by, for its sky.
    let cityIdentifier: String

    /// The city of `clock`, or the local time for nil.
    init(_ clock: WorldClock?) {
        id = clock?.id
        name = clock?.localizedCityName
        timeZoneIdentifier = clock?.timeZoneIdentifier ?? TimeZone.current.identifier
        cityIdentifier = clock?.cityIdentifier ?? TimeZone.current.identifier
    }

    /// Tells the city's clouds from another's: by its name, as everywhere
    /// else, so they're the same clouds here.
    var cloudVariation: String {
        name ?? String(localized: "Local")
    }
}

struct FocusTimeView: View {
    /// The cities in the list, for the menu to change to.
    let worldClocks: [WorldClock]
    @State private var city: FocusTimeCity

    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showLocalTime") private var showLocalTime = true
    @AppStorage("showWeather") private var showWeather = false
    @AppStorage("focusTimeShowSeconds") private var showSeconds = false
    @AppStorage("focusTimeItem") private var item: WaterItem?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The middle of the time across the screen, and the middle of the city's
    /// name as the navigation bar places it.
    @State private var timeMiddle: CGFloat?
    @State private var titleMiddle: CGFloat?
    /// Whether the screen has come in.
    @State private var hasComeIn = false
    @State private var media = FocusMedia.shared
    /// The way up through the clouds, and back.
    @State private var climb = Climb()

    /// How far the player is from the screen's sides and bottom.
    private static let playerMargin: CGFloat = 32
    /// How wide it is at the most in the corner it takes in landscape. Any wider,
    /// and on the smallest iPhone what's on the water could drift right behind it.
    private static let playerWidthInCorner: CGFloat = 240

    /// Opens with `city`, which the menu can change.
    init(city: FocusTimeCity, worldClocks: [WorldClock]) {
        self.worldClocks = worldClocks
        _city = State(initialValue: city)
    }

    /// Moves the city's name over the time. The iPhone Duo has a bar down one
    /// side while closed and in landscape, and the navigation bar centers its
    /// title in the width that leaves. In landscape that's not where the time
    /// is.
    private var titleShift: CGFloat {
        guard let timeMiddle, let titleMiddle else { return 0 }
        return timeMiddle - titleMiddle
    }

    /// The city's weather now, which grays its sky, brings clouds over it, and
    /// has it rain onto the water, or snow.
    private var weatherCondition: WeatherCondition? {
        guard showWeather else { return nil }
        return weatherManager.weatherData[city.cityIdentifier]?.condition
    }

    /// What floats on the water. It falls onto that, which the screen's own fade
    /// or slide would hide. With Reduce Motion it doesn't fall, and is there from
    /// the start.
    private var shownItem: WaterItem? {
        hasComeIn || reduceMotion ? item : nil
    }

    /// Whether the player is in a corner: in landscape, other than on the open
    /// iPhone Duo.
    private var isInCorner: Bool {
        verticalSizeClass == .compact
    }

    /// Whether the list has another city to change to.
    private var hasOtherCities: Bool {
        (showLocalTime && city.id != nil) || worldClocks.contains { $0.id != city.id }
    }

    private var cityBinding: Binding<UUID?> {
        Binding(
            get: { city.id },
            set: { newValue in
                // It can go from day to night: the stars come in with the sky
                withAnimation(.easeInOut(duration: 0.5)) {
                    city = FocusTimeCity(worldClocks.first { $0.id == newValue })
                }
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        )
    }

    private var showSecondsBinding: Binding<Bool> {
        Binding(
            get: { showSeconds },
            set: { newValue in
                showSeconds = newValue
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        )
    }

    /// Turning it on asks for access to Apple Music the first time, and it
    /// stays off without that.
    private var showMediaBinding: Binding<Bool> {
        Binding(
            get: { media.isConnected },
            set: { newValue in
                if newValue {
                    Task {
                        await media.connect()
                    }
                } else {
                    media.disconnect()
                }
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        )
    }

    private var itemBinding: Binding<WaterItem?> {
        Binding(
            get: { item },
            set: { newValue in
                item = newValue
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            GeometryReader { safeArea in
                let insets = safeArea.safeAreaInsets
                let screen = CGSize(
                    width: safeArea.size.width + insets.leading + insets.trailing,
                    height: safeArea.size.height + insets.top + insets.bottom
                )
                // The sky fills one, and the water the other
                let pane = CGSize(width: screen.width, height: screen.height / 2)
                // What the time keeps clear of: in portrait the bar down the
                // side of the closed iPhone Duo, which is right beside it. In
                // landscape there's room to spare, and the time is in the
                // middle of the screen
                let timeInsets = screen.width < screen.height
                    ? EdgeInsets(top: 0, leading: insets.leading, bottom: 0, trailing: insets.trailing)
                    : EdgeInsets()

                TimelineView(.everyMinute) { context in
                    // Not an ArrangementView: half folded it keeps clear of the
                    // fold, where the sky is to meet the water, and in landscape
                    // it drops the water
                    VStack(spacing: 0) {
                        sky(at: context.date, filling: pane)
                            // Falls behind the glass of the time
                            .overlay {
                                SnowFallView(
                                    sky: SkyColorGradient(
                                        date: context.date,
                                        timeZoneIdentifier: city.cityIdentifier,
                                        weatherCondition: weatherCondition
                                    )
                                )
                            }
                        // It's given the sky again, at the same size, to
                        // mirror
                        FocusTimeWater(
                            city: city,
                            date: context.date,
                            weatherCondition: weatherCondition,
                            pane: pane,
                            timeInsets: timeInsets,
                            item: shownItem,
                            lens: climb.lens
                        )
                    }
                    // Hidden, but there all along: the stars would be others
                    // when it came back
                    .weatherPaused(climb.lens.isAway)
                    .opacity(climb.lens.isAway ? 0 : 1)
                    .overlay {
                        if climb.showsClouds {
                            AloftScene(
                                climb: climb,
                                screen: screen,
                                city: city,
                                date: context.date,
                                weatherCondition: weatherCondition
                            )
                        }
                    }
                    // Over both, for the rain to fall behind the glass: it
                    // comes with the water, but falls out of the sky
                    .overlay(alignment: .top) {
                        glassTime(in: pane, timeInsets: timeInsets)
                    }
                }
                .contentShape(Rectangle())
                // Under the player, which has its own use for a finger
                .gesture(ClimbGesture(climb: climb))
                .simultaneousGesture(
                    SpatialTapGesture(coordinateSpace: .global).onEnded { tap in
                        climb.blow(at: tap.location, on: screen)
                    },
                    isEnabled: climb.isUp
                )
                // In landscape there's so little water that the player would
                // cover what floats on it, and makes room for that in a corner
                .overlay(alignment: isInCorner ? .bottomLeading : .bottom) {
                    if media.isConnected {
                        FocusMediaPlayer(media: media)
                            .frame(maxWidth: isInCorner ? Self.playerWidthInCorner : nil)
                            .padding([.horizontal, .bottom], Self.playerMargin)
                            .padding(timeInsets)
                            .transition(.blurReplace)
                    }
                }
                .ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if hapticEnabled {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        close()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }

                // As wide as the bar has room for, with or without a name, so
                // one blurs into the next in the middle of it. Only as wide as
                // the name, the last one would jump to the next one's left edge
                ToolbarItem(placement: .principal) {
                    ZStack {
                        // A line high from the start: the bar makes no room
                        // for a name that comes later, and VoiceOver misses it
                        Text(" ")
                            .hidden()
                        if let name = city.name {
                            Text(name)
                                .id(city.id)
                                .transition(.blurReplace)
                        }
                    }
                    .font(.headline)
                    .frame(idealWidth: 400, maxWidth: .infinity)
                    // As high as the bar, which doesn't let a finger through to
                    // what's under it: a swipe can start here as well
                    .frame(height: 44)
                    .offset(x: titleShift)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).midX
                    } action: { middle in
                        titleMiddle = middle
                    }
                    .contentShape(Rectangle())
                    .gesture(ClimbGesture(climb: climb))
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if hasOtherCities {
                            Picker(selection: cityBinding) {
                                // Also where the list goes without it, while
                                // it's the one shown
                                if showLocalTime || city.id == nil {
                                    Text("Local")
                                        .tag(UUID?.none)
                                }
                                ForEach(worldClocks) { clock in
                                    Text(clock.localizedCityName)
                                        .tag(UUID?.some(clock.id))
                                }
                            } label: {
                                Label(String(localized: "Cities"), systemImage: "globe.desk")
                            }
                            .pickerStyle(.menu)
                        }

                        Picker(selection: itemBinding) {
                            Text("None")
                                .tag(WaterItem?.none)
                            Text("Paper Boat")
                                .tag(WaterItem?.some(.paperBoat))
                            Text("Lantern")
                                .tag(WaterItem?.some(.lantern))
                            Text("Rubber Duck")
                                .tag(WaterItem?.some(.duck))
                            Text("Rainbow Beach Ball")
                                .tag(WaterItem?.some(.ball))
                        } label: {
                            Label(String(localized: "Items"), systemImage: "fossil.shell")
                        }
                        .pickerStyle(.menu)

                        Section(String(localized: "Settings")) {
                            Toggle(isOn: showSecondsBinding) {
                                Label(String(localized: "Show Seconds"), systemImage: "clock")
                            }

                            Toggle(isOn: showMediaBinding) {
                                Label(String(localized: "Show Media"), systemImage: "music.note")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .crossFades()
        .focusMediaAlert(media)
        .background {
            ScreenArrival {
                hasComeIn = true
            } completion: {
                // From here on it turns to landscape with the iPhone, where the
                // rest of the app stays in portrait. Any sooner, and with the
                // iPhone already on its side it would turn without an animation
                QuickActionsSceneDelegate.turnsToLandscape = true
            }
        }
        .turnsWithoutMainScreen()
        // A clock left out to look at: the screen stays on while it's up
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            QuickActionsSceneDelegate.turnsToLandscape = false
        }
        .onChange(of: reduceMotion, initial: true) {
            climb.isStill = reduceMotion
        }
        .onChange(of: hapticEnabled, initial: true) {
            climb.isFelt = hapticEnabled
        }
        // The clouds take a moment to make. That's out of the way once there's
        // nothing else to get ready
        .task(id: hasComeIn) {
            guard hasComeIn else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await climb.prepare()
        }
        // Up for hours it outlasts the weather it opened with, and a city the
        // list doesn't show has none yet
        .task(id: city.cityIdentifier) {
            while showWeather, !Task.isCancelled {
                await weatherManager.getWeather(for: city.cityIdentifier)
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    /// Closes it, in landscape once the screen is back in portrait. Turning
    /// while this goes, the screen would go back and forth, and turning after,
    /// the city list or the clock would show in landscape. The open iPhone Duo,
    /// with its height regular either way up, doesn't turn.
    private func close() {
        QuickActionsSceneDelegate.turnsToLandscape = false
        guard verticalSizeClass == .compact else {
            dismiss()
            return
        }
        Task {
            // The turn takes 0.3 seconds
            try? await Task.sleep(for: .seconds(0.4))
            dismiss()
        }
    }

    /// The time in the sky that fills `pane`, in the middle of what
    /// `timeInsets` leave of that.
    private func glassTime(in pane: CGSize, timeInsets: EdgeInsets) -> some View {
        FocusGlassTime(city: city, pane: pane)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .global).midX
            } action: { middle in
                timeMiddle = middle
            }
            .padding(timeInsets)
            .frame(width: pane.width, height: pane.height)
    }

    /// The sky, as wide as the screen is along its longer side: like the water
    /// it runs on past the sides of `pane`, for when the screen turns. Its
    /// clouds and its stars would be cut off otherwise.
    private func sky(at date: Date, filling pane: CGSize) -> some View {
        let width = max(pane.width, 2 * pane.height)

        return SkyBackgroundView(
            date: date,
            timeZoneIdentifier: city.cityIdentifier,
            weatherCondition: weatherCondition,
            // Over the top of the sky, gone by the time below them
            showClouds: true,
            cloudVariation: city.cloudVariation,
            cloudScale: SunriseSunsetSheet.cloudScale,
            appliesCardChrome: false,
            drawsOverBlack: true,
            // Of which 75 are on the screen
            starCount: pane.width > 0 ? Int(75 * width / pane.width) : 75,
            starsMotion: StarsView.Motion(timeOffset: 0, timeZoneIdentifier: city.cityIdentifier)
        )
        // A pixel down under the water: while the screen turns, a hairline
        // between the two would show black
        .frame(width: width, height: pane.height + 1 / displayScale)
        .frame(width: pane.width, height: pane.height, alignment: .top)
    }
}

/// The lower half of Focus Time: water that fills `pane`, from the horizon at
/// its top edge, and mirrors a city's sky with the time in the middle of it.
struct FocusTimeWater: View {
    let city: FocusTimeCity
    let date: Date
    let weatherCondition: WeatherCondition?
    let pane: CGSize
    /// What the time keeps clear of.
    var timeInsets = EdgeInsets()
    /// What floats on it.
    let item: WaterItem?
    /// Whether only what's around that is shown of `pane`, and the time isn't
    /// mirrored.
    var isCloseUp = false
    /// What it's looked at with, where that can leave the water.
    var lens: WaterLens?

    var body: some View {
        let gradient = SkyColorGradient(
            date: date,
            timeZoneIdentifier: city.cityIdentifier,
            weatherCondition: weatherCondition
        )
        let colors = gradient.colorsOverBlack(opacity: SkyBackgroundView.skyOpacity)
        let night = Self.night(atSolarAltitude: gradient.solarAltitude)
        // Glass is only a faint light in a dark sky, and what's mirrored of it
        // shouldn't outshine it
        let light = 0.6 - 0.28 * night

        LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            .overlay {
                // The same clouds as over the water, which go by the clock and
                // keep in step
                SkyCloudsView(
                    gradient: gradient,
                    skyOpacity: SkyBackgroundView.skyOpacity,
                    variation: city.cloudVariation,
                    scale: SunriseSunsetSheet.cloudScale
                )
            }
            // Along with the sky above
            .animation(.easeInOut(duration: 0.5), value: gradient.animationValue)
            .overlay {
                if !isCloseUp {
                    // Glass would come out opaque in what a shader is given, so
                    // the digits are plain light here
                    FocusDigits(city: city, light: light, pane: pane) { digit in
                        digit.fill(.white.opacity(light))
                    }
                    .padding(timeInsets)
                    // Cut out of the sky, which is how the water tells them from
                    // it: it mirrors them the fainter the nearer the eye. As one,
                    // or what's blurred would be added to the sky instead
                    .compositingGroup()
                    .blendMode(.destinationOut)
                }
            }
            .waterSurface(
                filling: pane,
                zenith: colors.first ?? .black,
                horizon: colors.last ?? .black,
                starlight: 0.05 * night,
                dimness: Self.dimness(atSolarAltitude: gradient.solarAltitude),
                rain: Double(weatherCondition?.rainIntensity ?? 0),
                item: item,
                isCloseUp: isCloseUp,
                lens: lens
            )
            // And the water along with what it mirrors
            .animation(.easeInOut(duration: 0.5), value: gradient.animationValue)
            .accessibilityHidden(true)
    }

    /// How far the night has come: 0 until dusk, and 1 once the twilight has
    /// gone.
    static func night(atSolarAltitude altitude: Double) -> Double {
        min(max((-6 - altitude) / 8, 0), 1)
    }

    /// How well the light of a candle shows: 0 while the sun is well up, and 1
    /// late in the dusk, when there's little light besides.
    private static func dimness(atSolarAltitude altitude: Double) -> Double {
        let daylight = min(max((altitude + 9) / 21, 0), 1)
        return 1 - daylight * daylight * (3 - 2 * daylight)
    }
}

private extension View {
    /// Fades in over what it covers, where the system can: before iOS 27 it
    /// slides up.
    @ViewBuilder
    func crossFades() -> some View {
        if #available(iOS 27.0, *) {
            navigationTransition(.crossFade)
        } else {
            self
        }
    }
}

/// Tells when the screen it's on has nearly come in, its fade or slide nine
/// tenths done. That's a while after `onAppear`, and longer the first time,
/// when the water takes a moment to be ready. `viewDidAppear` only comes a
/// quarter of a second later, once the last of it is done.
struct ScreenArrival: UIViewControllerRepresentable {
    let action: () -> Void
    /// Called once it has come in all the way.
    var completion: () -> Void = {}

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.action = action
        controller.completion = completion
    }

    final class Controller: UIViewController {
        var action: () -> Void = {}
        var completion: () -> Void = {}
        private var link: CADisplayLink?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            link?.invalidate()
            link = CADisplayLink(target: self, selector: #selector(look))
            link?.add(to: .main, forMode: .common)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            arrive()
            completion()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            link?.invalidate()
            link = nil
        }

        /// Looks how far in the screen is, as it's shown this frame.
        @objc private func look() {
            guard let window = view.window,
                  let shown = view.layer.presentation(),
                  let screen = window.layer.presentation()
            else { return }
            var opacity: Float = 1
            var layer: CALayer? = view.layer
            while let current = layer {
                opacity *= (current.presentation() ?? current).opacity
                layer = current.superlayer
            }
            let place = window.layer.convert(CGPoint.zero, from: view.layer)
            let now = screen.convert(CGPoint.zero, from: shown)
            let away = max(
                abs(now.x - place.x) / window.bounds.width,
                abs(now.y - place.y) / window.bounds.height
            )
            if opacity >= 0.9, away <= 0.1 {
                arrive()
            }
        }

        private func arrive() {
            link?.invalidate()
            link = nil
            action()
        }
    }
}

/// The time in a city in Liquid Glass.
struct FocusGlassTime: View {
    let city: FocusTimeCity
    /// The size of what it's in, which changes as the screen turns.
    let pane: CGSize

    var body: some View {
        FocusDigits(city: city, light: 0.15, pane: pane) { digit in
            // Glass bends light by a share of its whole size: in a digit, up
            // to three times the width of a stroke. That would bring patches
            // of the next digit's edge into the strokes, or of what's beside
            // the digit. In a container all glass goes by the narrowest in it,
            // which is what the hairline is for. Each digit has a container to
            // itself: in one around the time, those that roll in would show at
            // full size from the start.
            GlassEffectContainer(spacing: 0) {
                ZStack {
                    Color.clear
                        .glassEffect(.clear, in: digit)
                    Color.clear
                        .glassEffect(.clear, in: digit.hairline)
                }
            }
        }
    }
}

/// The time in a city, each of its digits drawn by `content`.
private struct FocusDigits<Content: View>: View {
    let city: FocusTimeCity
    /// How bright a digit is as it blurs, in white, to look like `content`.
    let light: Double
    /// The size of what it's in, which changes as the screen turns.
    let pane: CGSize
    @ViewBuilder let content: (FocusDigit) -> Content

    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("focusTimeShowSeconds") private var showsSeconds = false

    /// The time it stays at while the screen turns. The system moves the
    /// digits along with it, but one that came in meanwhile would be where
    /// it's to end up from the start, out of line with the others.
    @State private var heldDate: Date?

    var body: some View {
        let format = DetailsDateFormat(
            timeZoneIdentifier: city.timeZoneIdentifier,
            use24HourFormat: use24HourFormat
        )
        // By the screen's shorter side, so it's as large either way up: in
        // portrait the time is a little over half as wide as the screen. With
        // the seconds its digits are smaller, so that it still is: the closed
        // iPhone Duo has the buttons right beside it.
        let font = Self.font(size: (showsSeconds ? 0.14 : 0.2) * min(pane.width, 2 * pane.height))

        // A timeline of its own, from the start of a minute: the seconds only
        // change the digits, while the sky and the water still go by the
        // minute
        TimelineView(.periodic(
            from: Date(timeIntervalSinceReferenceDate: 0),
            by: showsSeconds ? 1 : 60
        )) { context in
            let date = heldDate ?? context.date
            let time = format.timeWithoutPeriod(date, showsSeconds: showsSeconds)
            let digits = FocusDigit.digits(of: time, font: font)

            // The text only takes up the room and reads the time out. What
            // shows is drawn in the shape of each of its digits, where
            // `numericText` does nothing: it only rolls a text's own glyphs.
            Text(time)
                .font(Font(font))
                .foregroundStyle(.clear)
                .overlay {
                    ZStack {
                        ForEach(digits) { digit in
                            ZStack {
                                content(digit)
                                    .id(digit.glyph)
                                    .transition(DigitRoll(digit: digit, light: light))
                            }
                            // Those that change together do so from left to
                            // right. Not on a spring: that's still settling
                            // long after it looks done, every second
                            .animation(
                                .easeOut(duration: 0.3).delay(0.08 * Double(digit.placesCarried)),
                                value: digit.glyph
                            )
                            .transition(DigitFade(digit: digit, light: light))
                        }
                    }
                }
                // As the seconds come and go, and as the hour gets longer
                .animation(.spring(), value: digits.count)
                .accessibilityAddTraits(showsSeconds ? .updatesFrequently : [])
                .onChange(of: pane) {
                    heldDate = date
                }
                .task(id: pane) {
                    // A turn takes 0.3 s
                    try? await Task.sleep(for: .seconds(0.35))
                    guard !Task.isCancelled else { return }
                    heldDate = nil
                }
        }
    }

    /// SF Pro Rounded, its digits all as wide. Medium, for strokes wide
    /// enough that the glass in them shows.
    private static func font(size: CGFloat) -> UIFont {
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        guard let rounded = font.fontDescriptor.withDesign(.rounded) else { return font }
        return UIFont(descriptor: rounded, size: size)
    }
}

/// A digit rolling over to the next the way `numericText` has it: the old one
/// blurs and shrinks away upward, and the new one comes up from below.
private struct DigitRoll: Transition {
    let digit: FocusDigit
    let light: Double

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .modifier(DigitBlur(digit: digit, light: light, amount: abs(phase.value)))
            .scaleEffect(phase.isIdentity ? 1 : 0.5, anchor: digit.center)
            .offset(y: -0.4 * digit.size * phase.value)
    }
}

/// A digit coming into the time or leaving it, as the seconds do: out of a
/// blur, and back into one.
private struct DigitFade: Transition {
    let digit: FocusDigit
    let light: Double

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .modifier(DigitBlur(digit: digit, light: light, amount: abs(phase.value)))
    }
}

/// Blurs a digit until it's gone. It's not the digit that's blurred, but light
/// in its shape that takes its place: blurred glass is black while the screen
/// turns.
private struct DigitBlur: ViewModifier, Animatable {
    let digit: FocusDigit
    /// How bright that light is, to look like the digit.
    let light: Double
    /// How far it's gone: not at all at 0, and altogether at 1.
    var amount: Double

    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func body(content: Content) -> some View {
        // Faint only toward the end: blurred and faint at once, there'd be
        // little of the blur to see
        let opacity = 1 - amount * amount
        let blurred = min(amount / 0.35, 1)
        // On the way neither is ever quite gone: one that came in while the
        // screen turns would be out of line
        let least = amount > 0 ? 0.01 : 0

        content
            .opacity(max(opacity * (1 - blurred), least))
            .overlay {
                digit.fill(.white.opacity(light))
                    .blur(radius: 0.17 * digit.size * amount)
                    .opacity(max(opacity * blurred, least))
                    // Lights up what's behind it, as glass does, where plain
                    // white would gray it
                    .blendMode(.plusLighter)
            }
    }
}

/// The outline of one digit of a time, or of its colon, where the line of
/// text sets it: placed as `Text` places that line in the rect it's given.
private struct FocusDigit: Shape, Identifiable {
    /// Its place in the line, from the first colon on: that's where the rest
    /// of the time stays put as the hour gets longer.
    let id: Int
    let glyph: CGGlyph
    /// How many places to the left of it the time last changed, at the most:
    /// 0 for a digit that changed on its own.
    let placesCarried: Int
    /// The middle of it, in the rect.
    let center: UnitPoint
    /// The size of the font. The rest is as at a size of 1.
    private(set) var size: CGFloat
    /// How far to the right of the line's middle it starts.
    private var start: CGFloat
    private let ascent: CGFloat
    private let descent: CGFloat
    private var outline: Path

    /// As the seconds come and go, and as the hour gets longer, the line
    /// changes its size and its width, and the digits in it move along.
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(size, start) }
        set {
            size = newValue.first
            start = newValue.second
        }
    }

    /// A hairline in the middle of it, as wide and as high as a dot of the
    /// colon. It has no area, so it doesn't show.
    var hairline: FocusDigit {
        let bounds = outline.boundingRect
        var hairline = self
        hairline.outline = Path { path in
            path.move(to: CGPoint(x: bounds.midX - 0.064, y: bounds.midY - 0.064))
            path.addLine(to: CGPoint(x: bounds.midX + 0.064, y: bounds.midY + 0.064))
        }
        return hairline
    }

    func path(in rect: CGRect) -> Path {
        // The line centered, its baseline as far below its top as it rises
        outline.applying(CGAffineTransform(
            a: size, b: 0, c: 0, d: size,
            tx: rect.midX + size * start,
            ty: rect.midY + size * (ascent - descent) / 2
        ))
    }

    static func digits(of time: String, font: UIFont) -> [FocusDigit] {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: time, attributes: [.font: font])
        )
        let unit = 1 / font.pointSize
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let lineWidth = unit * CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        ascent *= unit
        descent *= unit

        let characters = Array(time)
        let colon = characters.firstIndex(of: ":") ?? 0
        // A time that moves on changes in the zeros at its end, and in the
        // digit before them
        let firstChanged = characters.lastIndex { $0 != "0" && $0 != ":" } ?? 0

        var digits: [FocusDigit] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            CTRunGetStringIndices(run, CFRange(), &indices)
            for index in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) else { continue }
                // Core Text draws up from the baseline, SwiftUI down
                let outline = Path(glyph).applying(CGAffineTransform(
                    a: unit, b: 0, c: 0, d: -unit,
                    tx: 0, ty: -unit * positions[index].y
                ))
                let x = unit * positions[index].x
                let bounds = outline.boundingRect
                digits.append(FocusDigit(
                    id: indices[index] - colon,
                    glyph: glyphs[index],
                    placesCarried: max(indices[index] - firstChanged, 0),
                    center: UnitPoint(
                        x: (x + bounds.midX) / lineWidth,
                        y: (ascent + bounds.midY) / (ascent + descent)
                    ),
                    size: font.pointSize,
                    start: x - lineWidth / 2,
                    ascent: ascent,
                    descent: descent,
                    outline: outline
                ))
            }
        }
        return digits
    }
}
