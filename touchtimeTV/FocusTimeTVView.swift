//
//  FocusTimeTVView.swift
//  touchtimeTV
//
//  Focus Time on a TV: the same sky, water and glass digits as on the iPhone,
//  for the local time, with nothing else over them. A press on the remote brings
//  up what the iPhone has in its menu, but for the cities and the music.
//

import SwiftUI
import WeatherKit

struct FocusTimeTVView: View {
    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("focusTimeItem") private var item: WaterItem?
    @AppStorage("focusTimeShowSeconds") private var showSeconds = false
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("showWeather") private var showWeather = false
    /// Whether the controls have come up by themselves, which they do once.
    @AppStorage("hasSeenFocusTimeControls") private var hasSeenControls = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase

    /// Whether the screen has come in.
    @State private var hasComeIn = false
    @State private var showsControls = false
    @FocusState private var focusedControl: Control?

    private enum Control {
        case items
        case settings
    }

    /// How large what's measured in points is, next to an iPhone. A TV has twice
    /// as many of them across as an iPhone on its side, and from across the room
    /// it looks no larger than that.
    private static let scale: CGFloat = 2
    /// How much light the glass gives off in the dark. There's next to none that
    /// comes through it then, and from across the room it couldn't be read. It's
    /// kept low: much more than this is too bright for the night.
    private static let glow = 0.18
    /// Seconds until the controls go by themselves.
    private static let controlsTimeout: TimeInterval = 8

    /// The local time.
    private var city: FocusTimeCity { FocusTimeCity(nil) }

    private var weatherCondition: WeatherCondition? {
        #if DEBUG
        // To see it in any weather: -focusTimeWeather rain
        if let name = UserDefaults.standard.string(forKey: "focusTimeWeather") {
            return WeatherCondition(rawValue: name)
        }
        #endif
        guard showWeather else { return nil }
        return weatherManager.weatherData[city.cityIdentifier]?.condition
    }

    /// What floats on the water. It falls onto that once the screen is there.
    private var shownItem: WaterItem? {
        hasComeIn || reduceMotion ? item : nil
    }

    private var itemName: String {
        switch item {
        case nil: String(localized: "None")
        case .paperBoat: String(localized: "Paper Boat")
        case .lantern: String(localized: "Lantern")
        case .duck: String(localized: "Rubber Duck")
        case .ball: String(localized: "Rainbow Beach Ball")
        }
    }

    var body: some View {
        ZStack {
            scene
                .ignoresSafeArea()

            RemotePresses(
                isActive: !showsControls,
                label: {
                    DetailsDateFormat(
                        timeZoneIdentifier: city.timeZoneIdentifier, use24HourFormat: use24HourFormat
                    )
                    .time(.now)
                },
                onSelect: { showControls(true) }
            )
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            if showsControls {
                controls
                    .transition(.blurReplace)
                    .onAppear { focusedControl = .items }
            }
        }
        // With nothing to put away, the back button leaves the app
        .onExitCommand(perform: showsControls ? { showControls(false) } : nil)
        .onChange(of: showsControls || scenePhase != .active) { _, isElsewhere in
            RemoteTouch.shared.isOnWater = !isElsewhere
        }
        // While a menu is up none of them has the focus, and they stay
        .task(id: focusedControl) {
            guard focusedControl != nil else { return }
            try? await Task.sleep(for: .seconds(Self.controlsTimeout))
            guard !Task.isCancelled else { return }
            showControls(false)
        }
        .task {
            // A moment for the app to come in, or it wouldn't be seen to fall
            try? await Task.sleep(for: .seconds(1))
            hasComeIn = true
            // The first time, or nothing would tell that there are controls
            if !hasSeenControls {
                hasSeenControls = true
                showControls(true)
            }
        }
        .task(id: showWeather) {
            while showWeather, !Task.isCancelled {
                await weatherManager.getWeather(for: city.cityIdentifier)
                try? await Task.sleep(for: .seconds(600))
            }
        }
        // A clock left out to look at: no screen saver comes over it
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    // MARK: - The scene

    private var scene: some View {
        GeometryReader { proxy in
            // The sky fills one half, and the water the other
            let pane = CGSize(width: proxy.size.width, height: proxy.size.height / 2)

            TimelineView(.everyMinute) { context in
                VStack(spacing: 0) {
                    sky(at: context.date, filling: pane)
                    water(at: context.date, filling: pane)
                }
                // Over both, for the rain to fall behind the glass
                .overlay(alignment: .top) {
                    glassTime(at: context.date, in: pane)
                }
            }
        }
    }

    private func sky(at date: Date, filling pane: CGSize) -> some View {
        SkyBackgroundView(
            date: date,
            timeZoneIdentifier: city.cityIdentifier,
            weatherCondition: weatherCondition,
            showClouds: true,
            cloudVariation: city.cloudVariation,
            cloudScale: Self.scale * FocusTimeWater.cloudScale,
            appliesCardChrome: false,
            drawsOverBlack: true,
            starCount: 110,
            starScale: Self.scale,
            starsMotion: StarsView.Motion(timeOffset: 0, timeZoneIdentifier: city.cityIdentifier)
        )
        .frame(width: pane.width, height: pane.height)
    }

    /// A 4K screen only takes a quarter of its pixels to draw the water, which is
    /// laid out as on an iPhone, and enlarged. There's no telling from across the
    /// room. There would be on a screen with no more than those to begin with.
    private func water(at date: Date, filling pane: CGSize) -> some View {
        let enlargement = displayScale > 1 ? Self.scale : 1

        return FocusTimeWater(
            city: city,
            date: date,
            weatherCondition: weatherCondition,
            pane: CGSize(width: pane.width / enlargement, height: pane.height / enlargement),
            item: shownItem,
            scale: Self.scale / enlargement,
            enlargement: enlargement
        )
        .scaleEffect(enlargement)
        .frame(width: pane.width, height: pane.height)
    }

    private func glassTime(at date: Date, in pane: CGSize) -> some View {
        let gradient = SkyColorGradient(
            date: date,
            timeZoneIdentifier: city.cityIdentifier,
            weatherCondition: weatherCondition
        )
        // By how light the sky is in the middle, where the time is. It's at 0.72
        // on a clear day, and at half of that by dusk
        let darkness = min(max((0.72 - gradient.oklabStops[2].x) / 0.35, 0), 1)

        return FocusGlassTime(city: city, pane: pane, glow: Self.glow * darkness)
            .frame(width: pane.width, height: pane.height)
    }

    // MARK: - The controls

    /// What the iPhone has in its menu, next to each other.
    private var controls: some View {
        GlassEffectContainer(spacing: 24) {
            HStack(spacing: 24) {
                Menu {
                    Picker(String(localized: "Items"), selection: $item) {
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
                    }
                } label: {
                    Label(itemName, systemImage: "fossil.shell")
                }
                .focused($focusedControl, equals: .items)

                Menu {
                    Toggle(isOn: $showSeconds) {
                        Label(String(localized: "Show Seconds"), systemImage: "clock")
                    }
                    Toggle(isOn: $use24HourFormat) {
                        Label(String(localized: "24-Hour Format"), systemImage: "24.circle")
                    }
                    Toggle(isOn: $showWeather) {
                        Label(String(localized: "Weather"), systemImage: "cloud.sun")
                    }
                } label: {
                    Label(String(localized: "Settings"), systemImage: "ellipsis")
                }
                .focused($focusedControl, equals: .settings)
            }
            // Or the names would be cut short
            .fixedSize()
        }
        .buttonStyle(.glass)
        .focusSection()
    }

    private func showControls(_ shows: Bool) {
        withAnimation(.smooth) {
            showsControls = shows
        }
    }
}
