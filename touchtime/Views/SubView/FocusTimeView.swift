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
    let id = UUID()
    /// Nil for the local time, which goes without a name.
    let name: String?
    let timeZoneIdentifier: String
    /// What the city's place is looked up by, for its sky.
    let cityIdentifier: String

    static var local: FocusTimeCity {
        FocusTimeCity(
            name: nil,
            timeZoneIdentifier: TimeZone.current.identifier,
            cityIdentifier: TimeZone.current.identifier
        )
    }
}

struct FocusTimeView: View {
    let city: FocusTimeCity

    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showWeather") private var showWeather = false
    @Environment(\.dismiss) private var dismiss

    /// The middle of the screen across it, where the time is, and the middle
    /// of the city's name as the navigation bar places it.
    @State private var screenMiddle: CGFloat?
    @State private var titleMiddle: CGFloat?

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

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let time = DetailsDateFormat(
                    timeZoneIdentifier: city.timeZoneIdentifier,
                    use24HourFormat: use24HourFormat
                ).timeWithoutPeriod(context.date)

                // Not an ArrangementView: half folded it keeps clear of the
                // fold, where the sky is to meet the water, and in landscape
                // it drops the water
                VStack(spacing: 0) {
                    sky(at: context.date, time: time)
                    water(at: context.date, time: time)
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).midX
                } action: { middle in
                    screenMiddle = middle
                }
                .ignoresSafeArea()
            }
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

                if let name = city.name {
                    ToolbarItem(placement: .principal) {
                        Text(name)
                            .font(.headline)
                            .offset(x: titleShift)
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.frame(in: .global).midX
                            } action: { middle in
                                titleMiddle = middle
                            }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .crossFades()
        // A clock left out to look at: the screen stays on while it's up
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        // Up for hours it outlasts the weather it opened with, and with the
        // local time off in the list nothing has asked for the local weather
        .task {
            while showWeather, !Task.isCancelled {
                await weatherManager.getWeather(for: city.cityIdentifier)
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    private func sky(at date: Date, time: String) -> some View {
        SkyBackgroundView(
            date: date,
            timeZoneIdentifier: city.cityIdentifier,
            weatherCondition: weatherCondition,
            // Over the top of the sky, gone by the time below them
            showClouds: true,
            cloudVariation: cloudVariation,
            cloudScale: SunriseSunsetSheet.cloudScale,
            appliesCardChrome: false,
            drawsOverBlack: true,
            starCount: 75,
            starsMotion: StarsView.Motion(timeOffset: 0, timeZoneIdentifier: city.cityIdentifier)
        )
        .overlay {
            FocusDigits(time: time) { digit in
                Color.clear
                    .glassEffect(.clear, in: digit)
            }
        }
    }

    /// The water below that sky. It's given the sky again, at the same size,
    /// to mirror: glass would come out opaque in what a shader is given, so
    /// the digits are plain light there.
    private func water(at date: Date, time: String) -> some View {
        let gradient = SkyColorGradient(
            date: date,
            timeZoneIdentifier: city.cityIdentifier,
            weatherCondition: weatherCondition
        )
        let colors = gradient.colorsOverBlack(opacity: SkyBackgroundView.skyOpacity)
        let night = Self.night(atSolarAltitude: gradient.solarAltitude)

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
                FocusDigits(time: time) { digit in
                    // Glass is only a faint light in a dark sky, and what's
                    // mirrored of it shouldn't outshine it
                    digit.fill(.white.opacity(0.6 - 0.28 * night))
                }
            }
            .waterSurface(
                zenith: colors.first ?? .black,
                horizon: colors.last ?? .black,
                starlight: 0.05 * night
            )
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

/// The time in the middle of its half of the screen, each of its digits drawn
/// by `content`.
private struct FocusDigits<Content: View>: View {
    let time: String
    @ViewBuilder let content: (FocusDigit) -> Content

    var body: some View {
        GeometryReader { proxy in
            // By the screen's shorter side, so it's as large either way up: in
            // portrait the time is a little over half as wide as the screen
            let font = Self.font(size: 0.2 * min(proxy.size.width, proxy.size.height * 2))

            // The text only takes up the room and reads the time out. What
            // shows is drawn in the shape of each of its digits, and one that
            // changes shrinks away as the next grows in its place, as glass
            // doesn't fade.
            Text(time)
                .font(Font(font))
                .foregroundStyle(.clear)
                .overlay {
                    ZStack {
                        ForEach(FocusDigit.digits(of: time, font: font)) { digit in
                            content(digit)
                                .transition(.scale(0, anchor: digit.middle))
                        }
                    }
                }
                .animation(.spring(), value: time)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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

/// The outline of one digit of a time, or of its colon, where the line of
/// text sets it: placed as `Text` places that line in the rect it's given.
private struct FocusDigit: Shape, Identifiable {
    /// Where in the line it is and which glyph, so that a digit that changes
    /// is a new one.
    let id: String
    /// Its middle within the line, for it to grow and shrink about.
    let middle: UnitPoint
    private let outline: Path
    private let lineWidth: CGFloat
    private let ascent: CGFloat
    private let descent: CGFloat

    func path(in rect: CGRect) -> Path {
        // The line centered, its baseline as far below its top as it rises
        let baseline = rect.midY - (ascent + descent) / 2 + ascent
        return outline.offsetBy(dx: rect.midX - lineWidth / 2, dy: baseline)
    }

    static func digits(of time: String, font: UIFont) -> [FocusDigit] {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: time, attributes: [.font: font])
        )
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))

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
                    a: 1, b: 0, c: 0, d: -1,
                    tx: positions[index].x, ty: -positions[index].y
                ))
                let bounds = outline.boundingRect
                digits.append(FocusDigit(
                    id: "\(indices[index])-\(glyphs[index])",
                    middle: UnitPoint(
                        x: bounds.midX / lineWidth,
                        y: (ascent + bounds.midY) / (ascent + descent)
                    ),
                    outline: outline,
                    lineWidth: lineWidth,
                    ascent: ascent,
                    descent: descent
                ))
            }
        }
        return digits
    }
}
