//
//  ClockFeatureGrid.swift
//  touchtime
//
//  Settings' Clock section: what the clock face can show, as a grid of tiles.
//  Each tile is a close-up of the same part of the face with the tile's
//  feature on it, over Local's sky as it is now.
//

import SwiftUI
import WeatherKit

/// A part of the clock face that Settings turns on or off.
enum ClockFeature: Hashable {
    case arcIndicator
    case sunriseSunsetLines
    case goldenHourLines
    case minuteHand
    case utcHand

    var localizedName: String {
        switch self {
        case .arcIndicator:
            return String(localized: "Arc Indicator")
        case .sunriseSunsetLines:
            return String(localized: "Sunrise & Sunset Lines")
        case .goldenHourLines:
            return String(localized: "Golden Hour Lines")
        case .minuteHand:
            return String(localized: "Minute Hand")
        case .utcHand:
            return String(localized: "UTC Hand")
        }
    }
}

struct ClockFeatureGrid: View {
    struct Option: Identifiable {
        let feature: ClockFeature
        let isOn: Binding<Bool>
        /// Needs Lifetime: the tile shows a lock, and its binding opens the
        /// store rather than turn the feature on.
        var isLocked = false

        var id: ClockFeature { feature }
    }

    let options: [Option]
    let date: Date
    /// Local's weather, for the tiles' sky and the face's weather icon. Nil
    /// without Weather.
    let weatherCondition: WeatherCondition?

    /// Room for three tiles about as wide as the folded iPhone Duo's two: the
    /// open iPhone Duo, either way up, which gets three columns instead of two
    @State private var hasRoomForThreeColumns = false

    private static let spacing: CGFloat = 18
    private static let minimumTileWidth: CGFloat = 150

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: Self.spacing, alignment: .top),
            count: hasRoomForThreeColumns ? 3 : 2
        )
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: Self.spacing) {
            ForEach(options) { option in
                ClockFeatureTile(
                    feature: option.feature,
                    isOn: option.isOn,
                    isLocked: option.isLocked,
                    date: date,
                    weatherCondition: weatherCondition
                )
            }
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= 3 * Self.minimumTileWidth + 2 * Self.spacing
        } action: { hasRoom in
            hasRoomForThreeColumns = hasRoom
        }
    }
}

// MARK: - Tile

private struct ClockFeatureTile: View {
    let feature: ClockFeature
    @Binding var isOn: Bool
    let isLocked: Bool
    let date: Date
    let weatherCondition: WeatherCondition?

    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showSkyDot") private var showSkyDot = true

    private static let aspectRatio: CGFloat = 1.9
    private static let cornerRadius: CGFloat = 14

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
    }

    var body: some View {
        Button {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            isOn.toggle()
        } label: {
            VStack(spacing: 10) {
                preview
                title
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ClockFeatureTileButtonStyle())
        .animation(.spring(), value: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var preview: some View {
        ClockFeaturePreview(feature: feature, weatherCondition: weatherCondition)
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            .background {
                if showSkyDot {
                    ZStack {
                        Color.black
                        SkyBackgroundView(
                            date: date,
                            timeZoneIdentifier: TimeZone.current.identifier,
                            weatherCondition: weatherCondition,
                            appliesCardChrome: false,
                            // As thinly scattered as on the Clock tab
                            starCount: 6
                        )
                    }
                }
            }
            .clipShape(shape)
            .glassEffect(.clear.interactive(), in: shape)
            .overlay {
                ClockFeatureTileRing(isOn: isOn, tileCornerRadius: Self.cornerRadius)
            }
            // The numbers on the face aren't the tile's name
            .accessibilityHidden(true)
    }

    private var title: some View {
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(feature.localizedName)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.footnote.weight(isOn ? .semibold : .medium))
        .foregroundStyle(isOn ? .primary : .secondary)
    }
}

/// The ring around a tile that's on.
private struct ClockFeatureTileRing: View {
    let isOn: Bool
    let tileCornerRadius: CGFloat

    @Environment(\.isClockFeatureTilePressed) private var isPressed

    private static let lineWidth: CGFloat = 2
    /// Between the tile and the ring
    private static let gap: CGFloat = 2

    var body: some View {
        let outset = Self.gap + Self.lineWidth
        // A pressed tile's glass grows past the ring
        let isShown = isOn && !isPressed

        RoundedRectangle(cornerRadius: tileCornerRadius + outset, style: .continuous)
            .strokeBorder(Color.white, lineWidth: Self.lineWidth)
            .padding(-outset)
            .opacity(isShown ? 1 : 0)
            // Out of the glass's way at once, and back when it has settled
            .animation(
                isShown ? .easeOut(duration: 0.2).delay(0.15) : .easeOut(duration: 0.1),
                value: isShown
            )
    }
}

/// Leaves answering a touch to the tile's glass, and tells the tile's ring of
/// it.
private struct ClockFeatureTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isClockFeatureTilePressed, configuration.isPressed)
    }
}

private extension EnvironmentValues {
    @Entry var isClockFeatureTilePressed = false
}

// MARK: - Close-up of the face

/// A close-up of the clock face with `feature` on it. Every tile looks at the
/// same part of the face, below and left of its center, with the feature at
/// made-up times that put it there.
private struct ClockFeaturePreview: View {
    let feature: ClockFeature
    let weatherCondition: WeatherCondition?

    /// The face is laid out as on a folded iPhone Duo, where it's at its
    /// smallest: a tile takes in a good part of it at a little under its real
    /// size
    private static let faceSize: CGFloat = 288
    /// How much of the face's width shows across a tile
    private static let visibleWidth: CGFloat = 200
    /// The point of the face in the middle of every tile, which takes in the
    /// rim on its left, 5 round to 12 and the weather icon. The tile's edges
    /// run between the numbers, not through them: 6 is just above, 11 just to
    /// the right, and 12 clear of the rounded corner below it.
    private static let focus = CGPoint(x: faceSize / 2 - 83, y: faceSize / 2 + 69.5)

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / Self.visibleWidth

            face
                .scaleEffect(scale, anchor: .topLeading)
                .offset(
                    x: proxy.size.width / 2 - Self.focus.x * scale,
                    y: proxy.size.height / 2 - Self.focus.y * scale
                )
        }
        // Any larger and the face's numbers crowd the close-up
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // The tile is the button
        .allowsHitTesting(false)
    }

    /// The Clock tab's face, in the same order back to front, with only
    /// `feature` of the features Settings turns on and off. What a tile never
    /// takes in, the moon and the center, is left out.
    private var face: some View {
        let size = Self.faceSize

        return ZStack {
            faceDisc(diameter: size - 24)

            if feature == .arcIndicator {
                TimeOffsetArcView(
                    timeOffset: SampleTimes.scrolledBy,
                    currentDate: SampleTimes.date,
                    timeZone: .gmt,
                    size: size
                )
            }

            HourNumbersView(size: size, isFolded: true)

            if feature == .goldenHourLines {
                GoldenHourArcView(
                    startAngle: SampleTimes.goldenHourStartAngle,
                    endAngle: SampleTimes.goldenHourEndAngle,
                    size: size
                )
                GoldenHourLineView(angle: SampleTimes.goldenHourStartAngle, size: size)
                GoldenHourLineView(angle: SampleTimes.goldenHourEndAngle, size: size)
            }

            if feature == .sunriseSunsetLines {
                DaylightArcView(
                    sunriseAngle: SampleTimes.sunriseAngle,
                    sunsetAngle: SampleTimes.sunsetAngle,
                    size: size
                )
                SunriseSunsetLineView(angle: SampleTimes.sunriseAngle, size: size, isSunrise: true)
                SunriseSunsetLineView(angle: SampleTimes.sunsetAngle, size: size, isSunrise: false)
            }

            if feature == .minuteHand {
                MinuteTickMarksView(size: size)
            }

            // Sun/Weather icon
            faceIcon(weatherCondition?.icon ?? "sun.max.fill")
                .position(x: size / 2, y: size / 2 + (size / 2 - 64))

            if feature == .minuteHand {
                MinuteHandView(minute: SampleTimes.minute, second: SampleTimes.second, size: size)
            }

            if feature == .utcHand {
                // The tile's glass lightens each shape on it into what's
                // behind, so the hand is one red shape: as a line and a dot,
                // its line shows through its dot
                Color.red
                    .mask {
                        UTCClockHandView(hour: SampleTimes.utcHour, minute: SampleTimes.utcMinute, size: size)
                    }
            }
        }
        .frame(width: size, height: size)
    }

    /// The disc behind the face. It's glass from iOS 27, the same cutoff as
    /// the preview's complications: before that, glass inside a tile's glass
    /// doesn't show the tile's sky through it. It doesn't answer touches: it
    /// reaches well past its tile, which only clips how it looks, and would
    /// light up under a finger on the tiles around.
    @ViewBuilder
    private func faceDisc(diameter: CGFloat) -> some View {
        if #available(iOS 27.0, *) {
            ClockFaceGlass(diameter: diameter, isInteractive: false)
        } else {
            Circle()
                .fill(Color.black.opacity(0.25))
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5)
                        .blendMode(.plusLighter)
                }
                .frame(width: diameter, height: diameter)
        }
    }

    private func faceIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.callout.weight(.semibold))
            .foregroundStyle(.tertiary)
            .blendMode(.plusLighter)
    }
}

/// Made-up afternoon times that put each feature where the tiles look.
/// Angles are where on the 24-hour face a time is, in degrees clockwise from
/// the top.
private enum SampleTimes {
    /// 3:15 pm in GMT, scrolled on to 4:45 for the Arc Indicator
    static let date = Date(timeIntervalSince1970: (15 * 60 + 15) * 60)
    static let scrolledBy: TimeInterval = 90 * 60

    static let sunriseAngle = angle(hour: 8, minute: 0)
    static let sunsetAngle = angle(hour: 15, minute: 30)
    static let goldenHourStartAngle = angle(hour: 14, minute: 30)
    static let goldenHourEndAngle = angle(hour: 16, minute: 30)

    // The hands point between 3 and 4, clear of the numbers
    static let minute = 38
    static let second = 45
    static let utcHour = 15
    static let utcMinute = 30

    private static func angle(hour: Int, minute: Int) -> Double {
        Double(hour) * 15 + Double(minute) * 0.25
    }
}
