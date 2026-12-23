//
//  FocusTimeView.swift
//  touchtime
//
//  Full screen from the Tools menu: the sky on the upper half, the time in
//  the middle of it in Liquid Glass, and on the lower half water that mirrors
//  both. With the iPhone Duo stood half folded, they meet at the fold.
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
}

/// How far Focus Time has come in. The sky and the water do along with the
/// screen, the time after them, and last what floats on the water.
private enum FocusEntrance: Equatable {
    case sky
    /// The time is on its way, and there by that date.
    case time(by: Date)
    case all
}

struct FocusTimeView: View {
    /// The cities in the list, for the menu to change to.
    let worldClocks: [WorldClock]
    @State private var city: FocusTimeCity

    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showLocalTime") private var showLocalTime = true
    @AppStorage("showWeather") private var showWeather = false
    @AppStorage("focusTimeShowSeconds") private var showSeconds = false
    @AppStorage("focusTimeItem") private var item: WaterItem?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hasHinge) private var hasHinge
    @Environment(\.isWindowLandscape) private var isWindowLandscape
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The middle of the screen across it, where the time is, and the middle
    /// of the city's name as the navigation bar places it.
    @State private var screenMiddle: CGFloat?
    @State private var titleMiddle: CGFloat?
    @State private var entrance = FocusEntrance.sky

    /// What shows of it by now. With Reduce Motion it all comes at once.
    private var shown: FocusEntrance {
        reduceMotion ? .all : entrance
    }

    /// Opens with `city`, which the menu can change.
    init(city: FocusTimeCity, worldClocks: [WorldClock]) {
        self.worldClocks = worldClocks
        _city = State(initialValue: city)
    }

    /// Moves the city's name over the time. The iPhone Duo has a bar down one
    /// side while closed and in landscape, and the navigation bar centers its
    /// title in the width that leaves.
    private var titleShift: CGFloat {
        guard let screenMiddle, let titleMiddle else { return 0 }
        return screenMiddle - titleMiddle
    }

    /// The city's weather now, which grays its sky and brings clouds over it.
    private var weatherCondition: WeatherCondition? {
        guard showWeather else { return nil }
        return weatherManager.weatherData[city.cityIdentifier]?.condition
    }

    /// Tells the city's clouds from another's: by its name, as everywhere
    /// else, so they're the same clouds here.
    private var cloudVariation: String {
        city.name ?? String(localized: "Local")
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
            GeometryReader { screen in
                // The sky fills one, and the water the other
                let pane = CGSize(width: screen.size.width, height: screen.size.height / 2)

                TimelineView(.everyMinute) { context in
                    // Not an ArrangementView: half folded it keeps clear of the
                    // fold, where the sky is to meet the water, and in landscape
                    // it drops the water
                    VStack(spacing: 0) {
                        sky(at: context.date, filling: pane)
                        water(at: context.date, filling: pane)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .global).midX
            } action: { middle in
                screenMiddle = middle
            }
            .ignoresSafeArea()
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
                // one fades into the next in the middle of it. Only as wide as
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
                                .transition(.opacity)
                        }
                    }
                    .font(.headline)
                    .frame(idealWidth: 400, maxWidth: .infinity)
                    .offset(x: titleShift)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).midX
                    } action: { middle in
                        titleMiddle = middle
                    }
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
                                    Divider()
                                }
                                ForEach(worldClocks) { clock in
                                    Text(clock.localizedCityName)
                                        .tag(UUID?.some(clock.id))
                                }
                            } label: {
                                Label(String(localized: "City"), systemImage: "globe.desk")
                            }
                            .pickerStyle(.menu)
                        }

                        Section(String(localized: "Settings")) {
                            Toggle(isOn: showSecondsBinding) {
                                Label(String(localized: "Show Seconds"), systemImage: "clock")
                            }

                            Picker(selection: itemBinding) {
                                Text("Paper Boat")
                                    .tag(WaterItem?.some(.paperBoat))
                                Divider()
                                Text("None")
                                    .tag(WaterItem?.none)
                            } label: {
                                Label(String(localized: "Items"), systemImage: "water.waves")
                            }
                            .pickerStyle(.menu)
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
        .background {
            ScreenArrival {
                guard entrance == .sky else { return }
                entrance = .time(by: Date().addingTimeInterval(0.9))
            }
        }
        .task(id: entrance) {
            guard case .time(let date) = entrance else { return }
            try? await Task.sleep(for: .seconds(date.timeIntervalSinceNow))
            entrance = .all
        }
        // A clock left out to look at: the screen stays on while it's up, and
        // turns to landscape on the closed iPhone Duo, too, where the rest of
        // the app stays in portrait
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            QuickActionsSceneDelegate.turnsToLandscape = hasHinge
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            QuickActionsSceneDelegate.turnsToLandscape = false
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

    /// Closes it, in landscape on the closed iPhone Duo once the screen is back
    /// in portrait. Turning while this goes, the screen would go back and forth,
    /// and turning after, the city list or the clock would show in landscape.
    private func close() {
        QuickActionsSceneDelegate.turnsToLandscape = false
        guard horizontalSizeClass == .compact, isWindowLandscape else {
            dismiss()
            return
        }
        Task {
            // The turn takes 0.3 seconds
            try? await Task.sleep(for: .seconds(0.4))
            dismiss()
        }
    }

    /// The city's time in the middle of `pane`, each of its digits drawn by
    /// `content`, and as white light as bright as `light` while it blurs.
    private func digits<Content: View>(
        in pane: CGSize,
        light: Double,
        @ViewBuilder content: @escaping (FocusDigit) -> Content
    ) -> some View {
        FocusDigits(
            format: DetailsDateFormat(
                timeZoneIdentifier: city.timeZoneIdentifier,
                use24HourFormat: use24HourFormat
            ),
            // By the screen's shorter side, so it's as large either way up: in
            // portrait the time is a little over half as wide as the screen.
            // With the seconds its digits are smaller, so that it still is:
            // the closed iPhone Duo has the buttons right beside it.
            size: (showSeconds ? 0.14 : 0.2) * min(pane.width, 2 * pane.height),
            showsSeconds: showSeconds,
            light: light,
            pane: pane,
            entrance: shown,
            content: content
        )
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
            cloudVariation: cloudVariation,
            cloudScale: SunriseSunsetSheet.cloudScale,
            appliesCardChrome: false,
            drawsOverBlack: true,
            // Of which 75 are on the screen
            starCount: pane.width > 0 ? Int(75 * width / pane.width) : 75,
            starsMotion: StarsView.Motion(timeOffset: 0, timeZoneIdentifier: city.cityIdentifier)
        )
        .overlay {
            digits(in: pane, light: 0.15) { digit in
                Color.clear
                    .glassEffect(.clear, in: digit)
            }
        }
        // A pixel down under the water: while the screen turns, a hairline
        // between the two would show black
        .frame(width: width, height: pane.height + 1 / displayScale)
        .frame(width: pane.width, height: pane.height, alignment: .top)
    }

    /// The water below that sky. It's given the sky again, at the same size,
    /// to mirror: glass would come out opaque in what a shader is given, so
    /// the digits are plain light there.
    private func water(at date: Date, filling pane: CGSize) -> some View {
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

        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            .overlay {
                // The same clouds, which go by the clock and keep in step
                SkyCloudsView(
                    gradient: gradient,
                    skyOpacity: SkyBackgroundView.skyOpacity,
                    variation: cloudVariation,
                    scale: SunriseSunsetSheet.cloudScale
                )
            }
            // Along with the sky above
            .animation(.easeInOut(duration: 0.5), value: gradient.animationValue)
            .overlay {
                digits(in: pane, light: light) { digit in
                    digit.fill(.white.opacity(light))
                }
                // Cut out of the sky, which is how the water tells them from
                // it: it mirrors them the fainter the nearer the eye. As one,
                // or what's blurred would be added to the sky instead
                .compositingGroup()
                .blendMode(.destinationOut)
            }
            .waterSurface(
                filling: pane,
                zenith: colors.first ?? .black,
                horizon: colors.last ?? .black,
                starlight: 0.05 * night,
                item: shown == .all ? item : nil
            )
            // And the water along with what it mirrors
            .animation(.easeInOut(duration: 0.5), value: gradient.animationValue)
            .accessibilityHidden(true)
    }

    /// How far the night has come: 0 until dusk, and 1 once the twilight has
    /// gone.
    private static func night(atSolarAltitude altitude: Double) -> Double {
        min(max((-6 - altitude) / 8, 0), 1)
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

/// Tells when the screen it's on has come in. That's a while after `onAppear`,
/// and longer the first time, when the water takes a moment to be ready.
private struct ScreenArrival: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.action = action
    }

    final class Controller: UIViewController {
        var action: () -> Void = {}

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            action()
        }
    }
}

/// The time, each of its digits drawn by `content`.
private struct FocusDigits<Content: View>: View {
    let format: DetailsDateFormat
    /// The size of the font.
    let size: CGFloat
    let showsSeconds: Bool
    /// How bright a digit is as it blurs, in white, to look like `content`.
    let light: Double
    /// What it's in the middle of.
    let pane: CGSize
    let entrance: FocusEntrance
    @ViewBuilder let content: (FocusDigit) -> Content

    /// The time it stays at while the screen turns. The system moves the
    /// digits along with it, but one that came in meanwhile would be where
    /// it's to end up from the start, out of line with the others.
    @State private var heldDate: Date?

    /// The time it comes in as: what it'll be once it's there, so that no
    /// digit changes on the way.
    private var arrivalDate: Date? {
        if case .time(let date) = entrance { date } else { nil }
    }

    var body: some View {
        let font = Self.font(size: size)
        let isShown = entrance != .sky

        // A timeline of its own, from the start of a minute: the seconds only
        // change the digits, while the sky and the water still go by the
        // minute
        TimelineView(.periodic(
            from: Date(timeIntervalSinceReferenceDate: 0),
            by: showsSeconds ? 1 : 60
        )) { context in
            let date = heldDate ?? arrivalDate ?? context.date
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
                            .modifier(DigitBlur(digit: digit, light: light, amount: isShown ? 0 : 1))
                            .transition(DigitFade(digit: digit, light: light))
                        }
                    }
                    // As it comes in: up from below, out of a blur. All as one,
                    // or a digit that changes right then would be up already
                    .geometryGroup()
                    .offset(y: isShown ? 0 : 0.8 * size)
                    .animation(.smooth(duration: 1.2), value: isShown)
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
    private let outline: Path

    /// As the seconds come and go, and as the hour gets longer, the line
    /// changes its size and its width, and the digits in it move along.
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(size, start) }
        set {
            size = newValue.first
            start = newValue.second
        }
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
