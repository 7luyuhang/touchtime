//
//  LifetimeStoreView.swift
//  touchtime
//
//  Created on 01/03/2026.
//

import SwiftUI
import StoreKit
import UIKit
import Combine
import WeatherKit

struct LifetimeStoreView: View {
    /// The widest iPhone's width, for the store's column on wider screens.
    private static let maximumColumnWidth: CGFloat = 440

    /// Closes the store as soon as Lifetime is unlocked. Off when an owner
    /// opens it from About, so it stays and thanks them instead.
    private let dismissesWhenUnlocked: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("analogClockShowScale") private var analogClockShowScale = false
    @AppStorage("showWeather") private var showWeather = false
    @ObservedObject private var weatherManager = WeatherManager.shared
    @State private var currentDate = Date()
    /// Runs from 0 to 1 as the app icon emblem comes in.
    @State private var emblemEntrance: Double = 0
    /// The top of what the sky's clouds stop at, in the store's scrolling
    /// content, which scrolling doesn't change: the showcase, or the emblem
    /// over it on the open iPhone Duo in portrait. Nil until it's first laid
    /// out.
    @State private var cloudsStopOffset: CGFloat?
    /// The top of the store's scroll view, in global coordinates: below the
    /// navigation bar, where its content rests.
    @State private var scrollViewTop: CGFloat?
    /// Whether the store has been scrolled up under the navigation bar.
    @State private var isScrolledUnderBar = false
    /// Whether the iPhone Duo has been turned with the store open.
    @State private var hasTurned = false

    nonisolated private static let scrollContentCoordinateSpaceName = "lifetime-store-scroll-content"

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(dismissesWhenUnlocked: Bool = true) {
        self.dismissesWhenUnlocked = dismissesWhenUnlocked
    }

    private enum ShowcaseComplication: Int, CaseIterable, Identifiable {
        case analogClock
        case sunElevation
        case sunAzimuth
        case sunriseSunset
        case solarCurve
        case daylight
        case moonAzimuth
        case moonSunAzimuth
        case weatherCondition
        case temperature
        case temperatureRange
        case uvIndex
        case windDirection
        case windSpeed
        case pressure

        var id: Int { rawValue }
    }

    /// On the open iPhone Duo in landscape the emblem and the store sit side
    /// by side, instead of the emblem heading the store.
    ///
    /// Goes by the store's own shape. The window's, from the app's
    /// environment, gets here in a layout of its own, where the emblem would
    /// jump from one place to the other rather than move.
    private func usesSplitLayout(in geometry: GeometryProxy) -> Bool {
        guard #available(iOS 27.1, *), horizontalSizeClass == .regular else { return false }
        let insets = geometry.safeAreaInsets
        return geometry.size.width + insets.leading + insets.trailing
            > geometry.size.height + insets.top + insets.bottom
    }

    /// On a wide screen (the unfolded iPhone Duo, either way up) the store
    /// keeps to a phone-wide column.
    private var usesPhoneColumn: Bool {
        horizontalSizeClass == .regular
    }

    /// For what only changes after the layout that comes with the iPhone
    /// Duo's turn, and so isn't animated along with it. Nil until it's turned,
    /// as the same things change while the store opens.
    private var turnAnimation: Animation? {
        hasTurned ? .smooth(duration: 0.35) : nil
    }

    var body: some View {
        ZStack {
            ParticleView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .opacity(0.75)
                .blendMode(.plusLighter)

            GeometryReader { geometry in
                let isSplit = usesSplitLayout(in: geometry)

                arrangedStore(isSplit: isSplit)
                    .overlayPreferenceValue(EmblemPlaceKey.self) { place in
                        emblem(over: place)
                    }
                    .overlay {
                        if isSplit {
                            barBlur(height: geometry.safeAreaInsets.top)
                        }
                    }
                    // The bars only move over to the side, or back, once the
                    // store has been laid out
                    .animationIfStill(turnAnimation, value: geometry.safeAreaInsets)
                    .onChange(of: isSplit) {
                        hasTurned = true
                    }
            }

            // Square darkening gradient at the top of the screen, in landscape
            // no taller than the screen
            GeometryReader { geometry in
                LinearGradient(
                    colors: [.black.opacity(0.10), .black.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .blendMode(.plusDarker)
                .frame(height: min(geometry.size.width, geometry.size.height))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
        .background {
            GeometryReader { geometry in
                StoreSky(
                    date: skyBackgroundDate,
                    weatherCondition: weatherConditionForSky,
                    cloudsBottom: cloudsBottom,
                    // As wide as in landscape either way up, so they still
                    // reach across as the iPhone Duo is turned
                    cloudsWidth: usesPhoneColumn ? max(geometry.size.width, geometry.size.height) : nil
                )
                .animationIfStill(turnAnimation, value: cloudsBottom)
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
        }
        .onReceive(timer) { _ in
            currentDate = Date()
        }
        .navigationTitle("Lifetime")
        .navigationBarTitleDisplayMode(.inline)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .keepsSafeAreaAsNavigationBarMinimizes()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if hapticEnabled {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .fontWeight(.semibold)
                }
            }

            // Redeem Code
            if !hasLifetimeAccess {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if hapticEnabled {
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        }
                        Task { @MainActor in
                            await presentOfferCodeRedeemSheet()
                        }
                    } label: {
                        Image(systemName: "infinity")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text("Redeem Code"))
                }
            }
        }
        .turnsWithoutMainScreen()
    }

    // MARK: - Arrangement

    /// The store, with the emblem beside it in the split layout.
    ///
    /// Where it doesn't split, the arrangement keeps only the first of its
    /// views, so that's the store, and it's mirrored to still have the emblem
    /// on the left. As one arrangement throughout, turning the iPhone moves
    /// the store instead of building it anew, with the purchase button loading
    /// all over again.
    @ViewBuilder
    private func arrangedStore(isSplit: Bool) -> some View {
        if #available(iOS 27.1, *) {
            ArrangementView {
                storeColumn(isSplit: isSplit)
                    .environment(\.layoutDirection, .leftToRight)
            } secondary: {
                emblemPane(isSplit: isSplit)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .arrangementViewStyle(.split.axes(isSplit ? .horizontal : Axis.Set()))
            .environment(\.layoutDirection, .rightToLeft)
        } else {
            storeColumn(isSplit: isSplit)
        }
    }

    /// The split layout's left pane: the emblem in the middle of the screen's
    /// height.
    private func emblemPane(isSplit: Bool) -> some View {
        ZStack {
            if isSplit {
                emblemPlace
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .vertical)
    }

    /// The showcase, under the emblem unless that's beside it, scrolling
    /// behind the purchase button.
    private func storeColumn(isSplit: Bool) -> some View {
        // The open iPhone Duo is so tall and wide in portrait that clouds down
        // to the showcase would be too many. There they stay above the emblem,
        // about level with the List and Clock tabs'.
        let stopsCloudsAtEmblem = usesPhoneColumn && !isSplit

        return ZStack {
            GeometryReader { geometry in
                let columnWidth = usesPhoneColumn
                    ? min(geometry.size.width, Self.maximumColumnWidth)
                    : geometry.size.width

                ScrollView {
                    VStack(spacing: 24) {
                        if !isSplit {
                            // Optically centered in the space between the
                            // navigation bar and the showcase (see
                            // `Alignment.opticalCenter`)
                            emblemPlace
                                .onGeometryChange(for: CGFloat?.self) { proxy in
                                    stopsCloudsAtEmblem ? Self.restingTop(of: proxy) : nil
                                } action: { top in
                                    if let top { cloudsStopOffset = top }
                                }
                                .frame(maxHeight: .infinity, alignment: .opticalCenter)
                        }

                        VStack(spacing: 24) {
                            complicationShowcaseRow(cardWidth: columnWidth - 48)

                            Text("And more features")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .blendMode(.plusLighter)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }
                        .onGeometryChange(for: CGFloat?.self) { proxy in
                            stopsCloudsAtEmblem ? nil : Self.restingTop(of: proxy)
                        } action: { top in
                            if let top { cloudsStopOffset = top }
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: usesPhoneColumn ? Self.maximumColumnWidth : nil)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geometry.size.height, alignment: isSplit ? .center : .bottom)
                    .coordinateSpace(name: Self.scrollContentCoordinateSpaceName)
                }
                .scrollIndicators(.hidden)
                // Beside the emblem its top edge effect would stop at the
                // store's pane, leaving the bar over the emblem clear:
                // `barBlur(height:)` takes over
                .scrollEdgeEffectHidden(isSplit, for: .top)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > 0
                } action: { _, isScrolled in
                    isScrolledUnderBar = isScrolled
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).minY
                } action: { top in
                    scrollViewTop = top
                }
            }

            // Progressive blur behind the bottom actions
            GeometryReader { geometry in
                VariableBlurView(maxRadius: 10, edge: .bottom)
                    .frame(height: geometry.safeAreaInsets.bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .bottom) {
            bottomActions
        }
    }

    /// In the split layout, a progressive blur behind the navigation bar
    /// across both panes, in place of the store's own top edge effect, while
    /// the store is scrolled up under the bar.
    private func barBlur(height: CGFloat) -> some View {
        VariableBlurView(maxRadius: isScrolledUnderBar ? 10 : 0, edge: .top)
            .frame(height: height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .animation(.smooth(duration: 0.25), value: isScrolledUnderBar)
    }

    // MARK: - App Icon Emblem

    /// The emblem where it goes in the layout, or on the open iPhone Duo just
    /// the room for it.
    ///
    /// There it has a place in either pane, and turning the iPhone would take
    /// it out of one and put another in the other. So it's drawn over both of
    /// them instead, to move from one place to the other.
    @ViewBuilder
    private var emblemPlace: some View {
        if usesPhoneColumn {
            Color.clear
                .frame(width: AppIconEmblem.size, height: AppIconEmblem.size)
                .anchorPreference(key: EmblemPlaceKey.self, value: .center) { $0 }
        } else {
            appIconEmblem
        }
    }

    @ViewBuilder
    private func emblem(over place: Anchor<CGPoint>?) -> some View {
        if let place {
            GeometryReader { geometry in
                appIconEmblem
                    .position(geometry[place])
            }
            .allowsHitTesting(false)
        }
    }

    /// Before purchase the emblem enters as the store opens. Lifetime owners
    /// get the continuous chromatic orbit used by AboutView instead.
    @ViewBuilder
    private var appIconEmblem: some View {
        if hasLifetimeAccess {
            AppIconEmblem()
                .chromaticOrbit(rim: AppIconEmblem.plate)
                .accessibilityElement()
                .accessibilityLabel(Text("Lifetime"))
        } else {
            AppIconEmblem()
                .chromaticEntrance(progress: emblemEntrance, rim: AppIconEmblem.plate)
                .onAppear {
                    // As the store finishes sliding up
                    withAnimation(.smooth(duration: 1.0).delay(0.25)) {
                        emblemEntrance = 1
                    }
                }
        }
    }

    // MARK: - Complication Showcase

    private func complicationShowcaseRow(cardWidth: CGFloat) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 16, alignment: .center),
                GridItem(.flexible(), spacing: 16, alignment: .center)
            ],
            spacing: 16
        ) {
            complicationShowcase

            ShowcaseStepCaption(
                number: 1,
                title: String(localized: "Unlock the experience with all complications")
            )

            availableTimeShowcase(cardWidth: cardWidth)

            ShowcaseStepCaption(
                number: 2,
                title: String(localized: "Compare available time across cities")
            )

            googleMeetShowcase

            ShowcaseStepCaption(
                number: 3,
                title: String(localized: "Add Google Meet Link to new events")
            )
        }
    }

    // MARK: - Google Meet Showcase

    private var googleMeetShowcase: some View {
        let circleSize: CGFloat = 64

        return ZStack {
            Circle()
                .fill(.clear)
                .background(
                    Circle()
                        .fill(Color.black.opacity(0.10))
                        .glassEffect(.clear)
                )
            Image(systemName: "video.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
        }
        .frame(width: circleSize, height: circleSize)
        .overlay(
            Circle()
                .stroke(.white.opacity(0.1), lineWidth: 1)
                .blendMode(.plusLighter)
        )
        .frame(height: showcaseHeight)
        .frame(maxWidth: .infinity)
        .skyBackgroundCardChrome(cornerRadius: 20)
    }

    // MARK: - Available Time Showcase

    // Fixed-height container (matching the complication showcase) with the
    // real-width local-time card overlaid on top. The card overflows the
    // trailing edge (big time, date, end label) and the top/bottom, and the
    // container's rounded rectangle masks the overflow, leaving a gray inset on
    // the leading edge.
    private func availableTimeShowcase(cardWidth: CGFloat) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: showcaseHeight)
            .overlay(alignment: .leading) {
                LocalAvailableTimePreview(
                    date: previewDate,
                    skyDate: currentDate,
                    skyWeatherCondition: weatherConditionForSky
                )
                .frame(width: cardWidth, alignment: .leading)
                .padding(.leading, 24)
                .padding(.bottom, 56)
            }
            .skyBackgroundCardChrome(cornerRadius: 20)
    }

    // Fixed 09:00 local time for the time label and availability indicator, so
    // they stay stable while the sky gradient follows the real current time.
    private var previewDate: Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: currentDate) ?? currentDate
    }

    // Minute-quantized like HomeView's sky backgrounds, so the full-screen sky
    // only re-renders when the displayed minute changes rather than every second.
    private var skyBackgroundDate: Date {
        let interval = currentDate.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (interval / 60).rounded(.down) * 60)
    }

    /// The top of a view in the store's scrolling content, wherever that's
    /// scrolled to.
    nonisolated private static func restingTop(of proxy: GeometryProxy) -> CGFloat {
        proxy.frame(in: .named(scrollContentCoordinateSpaceName)).minY
    }

    /// Where the sky's clouds give out: the top of what they stop at as it
    /// rests, in global coordinates, from measurements that scrolling doesn't
    /// change. The clouds hold still as the store scrolls over them, as the
    /// sky does: moved, the edge would reshape them, as they break up toward
    /// it.
    private var cloudsBottom: CGFloat? {
        guard let cloudsStopOffset, let scrollViewTop else { return nil }
        return scrollViewTop + cloudsStopOffset
    }

    private var weatherConditionForSky: WeatherCondition? {
        guard showWeather else { return nil }
        return weatherManager.weatherData[TimeZone.current.identifier]?.condition
    }

    private var complicationShowcase: some View {
        GeometryReader { geometry in
            let itemWidth = geometry.size.width / 2

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(ShowcaseComplication.allCases) { complication in
                        complicationView(for: complication, size: 64)
                            .frame(width: 64, height: 64)
                            .overlay(
                                Circle()
                                    .stroke(.white.opacity(0.1), lineWidth: 1)
                                    .blendMode(.plusLighter)
                            )
                            .frame(width: itemWidth, height: geometry.size.height)
                    }
                }
            }
            .scrollTargetBehavior(CenteredComplicationScrollBehavior(itemWidth: itemWidth))
            .defaultScrollAnchor(showcaseInitialAnchor)
            .environmentObject(weatherManager)
        }
        .frame(height: showcaseHeight)
        .frame(maxWidth: .infinity)
        .skyBackgroundCardChrome(cornerRadius: 20)
    }

    private var showcaseHeight: CGFloat { 96 }

    // Rests the carousel on the 2nd complication (1st-half | 2nd-full | 3rd-half),
    // since each item spans half the viewport width.
    private var showcaseInitialAnchor: UnitPoint {
        let count = ShowcaseComplication.allCases.count
        guard count > 2 else { return .leading }
        return UnitPoint(x: 0.5 / Double(count - 2), y: 0.5)
    }

    @ViewBuilder
    private func complicationView(for complication: ShowcaseComplication, size: CGFloat) -> some View {
        switch complication {
        case .analogClock:
            AnalogClockView(
                date: currentDate,
                size: size,
                timeZone: .current,
                useMaterialBackground: false,
                showScale: analogClockShowScale
            )
        case .sunElevation:
            SunPositionIndicator(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .sunAzimuth:
            SunAzimuthIndicator(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .sunriseSunset:
            SunriseSunsetIndicator(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .solarCurve:
            SolarCurve(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .daylight:
            DaylightIndicator(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .moonAzimuth:
            MoonAzimuthIndicator(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .moonSunAzimuth:
            MoonSunAzimuthIndicator(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .weatherCondition:
            WeatherConditionView(
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .temperature:
            TemperatureIndicator(
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .temperatureRange:
            TemperatureRangeIndicator(
                date: currentDate,
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .uvIndex:
            UVIndexIndicator(
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .windDirection:
            WindDirectionIndicator(
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .windSpeed:
            WindSpeedIndicator(
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        case .pressure:
            PressureIndicator(
                timeZone: .current,
                size: size,
                useMaterialBackground: false
            )
        }
    }

    private var bottomActions: some View {
        LifetimePurchaseActions {
            if dismissesWhenUnlocked {
                dismiss()
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: usesPhoneColumn ? Self.maximumColumnWidth : nil)
    }

    // MARK: - Offer Code Redemption

    @MainActor
    private var activeWindowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }

        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    // Redeemed transactions arrive through `Transaction.updates`, which the
    // bottom actions watch to refresh the lifetime status and dismiss the store.
    @MainActor
    private func presentOfferCodeRedeemSheet() async {
        guard let windowScene = activeWindowScene else {
            print("Unable to find active window scene for offer code redemption.")
            return
        }

        do {
            try await AppStore.presentOfferCodeRedeemSheet(in: windowScene)
        } catch {
            print("Failed to present offer code redemption sheet: \(error)")
        }
    }
}

// MARK: - Emblem Place

/// The middle of where the emblem goes, from whichever pane has it.
private struct EmblemPlaceKey: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil

    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        value = value ?? nextValue()
    }
}

// MARK: - Animation

private extension View {
    /// `animation(_:value:)` for what isn't being animated already.
    func animationIfStill(_ animation: Animation?, value: some Equatable) -> some View {
        transaction(value: value) { transaction in
            if transaction.animation == nil {
                transaction.animation = animation
            }
        }
    }
}

// MARK: - Sky

/// The local sky over the whole store, with clouds across its top that give
/// out at `cloudsBottom`, in global coordinates. Animates that edge, which
/// the clouds break up toward, so they gather and clear as the iPhone Duo is
/// turned rather than be others at once.
private struct StoreSky: View, Animatable {
    let date: Date
    let weatherCondition: WeatherCondition?
    /// Nil leaves the clouds out until it's known.
    var cloudsBottom: CGFloat?
    /// How wide the clouds are drawn, if wider than the sky.
    let cloudsWidth: CGFloat?

    var animatableData: CGFloat {
        get { cloudsBottom ?? 0 }
        set {
            guard cloudsBottom != nil else { return }
            cloudsBottom = newValue
        }
    }

    var body: some View {
        ZStack {
            Color.black

            SkyBackgroundView(
                date: date,
                timeZoneIdentifier: TimeZone.current.identifier,
                weatherCondition: weatherCondition,
                showClouds: cloudsBottom != nil,
                // Local's clouds, as over its details
                cloudVariation: String(localized: "Local"),
                cloudScale: SunriseSunsetSheet.cloudScale,
                cloudsBottom: cloudsBottom,
                cloudsWidth: cloudsWidth,
                appliesCardChrome: false
            )
        }
    }
}

// MARK: - Optical Center Alignment

/// Vertical guide at 40% of a view's height. Aligning a view inside a taller
/// frame on this guide leaves 40% of the free space above it and 60% below,
/// so it reads as centered: the eye places the middle of a space a little
/// above its geometric middle.
private struct OpticalCenterAlignment: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat {
        context.height * 0.4
    }
}

private extension Alignment {
    /// Horizontally centered, vertically on the `OpticalCenterAlignment` guide.
    static let opticalCenter = Alignment(
        horizontal: .center,
        vertical: VerticalAlignment(OpticalCenterAlignment.self)
    )
}

// MARK: - Navigation Bar Minimization

private extension View {
    /// From iOS 27 the navigation bar can minimize as the store is scrolled,
    /// and the safe area would shrink with it, moving where the store's
    /// content rests, and with it where the sky's clouds give out.
    @ViewBuilder
    func keepsSafeAreaAsNavigationBarMinimizes() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationSafeAreaAdjustment(.disabled, for: .navigationBar)
        } else {
            self
        }
    }
}

// MARK: - Centered Complication Scroll Behavior

/// Keeps the complication carousel resting on a centered complication, with half
/// of each neighbour peeking on the sides (half · full · half). Snapping is
/// clamped so the first and last complications can never become the centered
/// slot; they're only the edge-half at rest and only show fully while dragging.
private struct CenteredComplicationScrollBehavior: ScrollTargetBehavior {
    /// Width of a single carousel slot (half the viewport width).
    let itemWidth: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard itemWidth > 0 else { return }

        // Resting offsets sit a slot's center on the viewport's leading edge,
        // producing the half · full · half layout: firstSnap + n · itemWidth.
        let firstSnap = itemWidth / 2
        let maxOffset = max(0, context.contentSize.width - context.containerSize.width)
        let maxIndex = max(0, ((maxOffset - firstSnap) / itemWidth).rounded(.down))

        let proposedIndex = ((target.rect.minX - firstSnap) / itemWidth).rounded()
        let clampedIndex = min(max(proposedIndex, 0), maxIndex)

        target.rect.origin.x = firstSnap + clampedIndex * itemWidth
    }
}

// MARK: - Showcase Step Caption

private struct ShowcaseStepCaption: View {
    let number: Int
    let title: String

    var body: some View {
        VStack(alignment: .leading) {
            Image(systemName: "\(number).circle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tertiary)
                .blendMode(.plusLighter)

            Spacer(minLength: 8)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .truncationMode(.tail)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Local Time + Available Time Preview

/// Recreates the `HomeView` local-time row (with the available-time indicator)
/// at its native sizes so it can be showcased inside the store.
private struct LocalAvailableTimePreview: View {
    /// Drives the time label, date label, and availability indicator (kept fixed).
    let date: Date
    /// Drives only the sky gradient so it can follow the real current time.
    let skyDate: Date
    /// The local weather the sky shows; nil keeps it clear.
    let skyWeatherCondition: WeatherCondition?

    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("dateStyle") private var dateStyle = "Relative"
    @AppStorage("showSkyDot") private var showSkyDot = true

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = use24HourFormat ? "HH:mm" : "h:mm"
        return formatter.string(from: date)
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Top row: "Local" indicator icon and date
            HStack {
                Image(systemName: "location.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .blendMode(.plusLighter)

                Spacer()

                Text(date.formattedDate(
                    style: dateStyle,
                    timeZoneIdentifier: TimeZone.current.identifier
                ))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)
            }

            // Bottom row: Location and Time (baseline aligned)
            HStack(alignment: .lastTextBaseline) {
                Text(String(localized: "City"))
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer()

                Text(timeText)
                    .font(.system(size: 36))
                    .fontWeight(.light)
                    .fontDesign(.rounded)
                    .monospacedDigit()
            }
            .padding(.bottom, -4)

            // Available Time Display with Progress Indicator
            AvailableTimeIndicator(
                currentDate: date,
                timeOffset: 0,
                availableStartTime: "09:00",
                availableEndTime: "17:00",
                use24HourFormat: use24HourFormat,
                availableWeekdays: "1,2,3,4,5,6,7"
            )
        }
        .padding()
        .padding(.bottom, -4)
    }

    var body: some View {
        if showSkyDot {
            cardContent
                .background(
                    ZStack {
                        Color.black
                        SkyBackgroundView(
                            date: skyDate,
                            timeZoneIdentifier: TimeZone.current.identifier,
                            weatherCondition: skyWeatherCondition,
                            showWeatherEffects: true
                        )
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .glassEffect(
                    .clear.interactive(),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous)
                )
        } else {
            cardContent
                .background(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(Color.black.opacity(0.1))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(.white.opacity(0.1), lineWidth: 1)
                        .blendMode(.plusLighter)
                )
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}
