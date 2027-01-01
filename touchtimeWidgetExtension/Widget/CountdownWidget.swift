//
//  CountdownWidget.swift
//  touchtimeWidgetExtension
//
//  Small widget, laid out like City Time: event name on top, the
//  countdown's cover (emoji or photo) in the centre circle (80x80), the
//  time to the event at the bottom, counted in the unit picked in the
//  widget's settings. Every countdown has a cover, and the background
//  follows it the way the app's countdown card does — the emoji's
//  dominant colour, or the photo blurred. In the Clear and Tinted Home
//  Screen modes the cover is desaturated with the rest of the widget, over
//  the system's background, unless the edit-widget toggle keeps it and
//  its background in full colour.
//
//  Show as Full Screen lays the countdown out as its details on Apple Watch,
//  with the count and title along the bottom. A photo cover fills the
//  widget, blurring and fading into its own colour down there; an emoji
//  cover's colour fills it, with the emoji top-left.
//

import WidgetKit
import SwiftUI
import CoreText

// MARK: - Timeline

struct CountdownWidgetEntry: TimelineEntry {
    /// One countdown as it reads at the entry's date.
    struct Countdown {
        let title: String
        /// Rolled forward to the next occurrence for repeating countdowns.
        let targetDate: Date
        /// Set while the countdown is paused: the count holds as of this
        /// date instead of following the entry's date.
        let pausedAt: Date?
        let isRepeating: Bool
        let emoji: String?
        let photoData: Data?
        /// How the photo is framed in the badge; nil shows it centred.
        let photoCrop: CountdownItem.PhotoCrop?
    }

    let date: Date
    /// Nil when the app has no countdowns yet: the widget shows its empty state.
    let countdown: Countdown?
    /// Edit-widget picker: the unit the count is in.
    let unit: CountdownUnit
    /// Edit-widget toggle: keep the cover in colour in the Clear and Tinted
    /// Home Screen modes instead of desaturating it with the rest of the widget.
    let showCoverInFullColor: Bool
    /// Edit-widget toggle: fill the widget with the cover, laid out like the
    /// countdown's details on Apple Watch.
    let showCoverFullScreen: Bool
}

struct CountdownWidgetProvider: AppIntentTimelineProvider {
    // Only honour the configured countdown if it still exists in the app's
    // saved list; otherwise (deleted in the app, or never picked) fall back
    // to the first countdown in widget order.
    private func resolveCountdown(for configuration: CountdownWidgetIntent, now: Date) -> CountdownItem? {
        let saved = SharedWidgetStore.loadCountdowns()
        if let selected = configuration.countdown,
           let match = saved.first(where: { $0.id.uuidString == selected.id }) {
            return match
        }
        return CountdownEntity.widgetOrder(saved, now: now).first
    }

    private func makeEntry(
        for item: CountdownItem?,
        date: Date,
        configuration: CountdownWidgetIntent
    ) -> CountdownWidgetEntry {
        let countdown = item.map {
            CountdownWidgetEntry.Countdown(
                title: $0.title,
                targetDate: $0.effectiveTargetDate(at: date),
                pausedAt: $0.pausedAt,
                isRepeating: $0.repeatFrequency != .never,
                emoji: $0.emoji,
                photoData: $0.photoData,
                photoCrop: $0.photoCrop
            )
        }
        return CountdownWidgetEntry(
            date: date,
            countdown: countdown,
            unit: configuration.unit,
            showCoverInFullColor: configuration.showCoverInFullColor,
            showCoverFullScreen: configuration.showCoverFullScreen
        )
    }

    /// Gallery sample: a countdown to the next New Year's Day.
    private func sampleEntry(date: Date, unit: CountdownUnit) -> CountdownWidgetEntry {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let newYear = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? date
        return CountdownWidgetEntry(
            date: date,
            countdown: CountdownWidgetEntry.Countdown(
                title: String(localized: "New Year"),
                targetDate: newYear,
                pausedAt: nil,
                isRepeating: true,
                emoji: "🎆",
                photoData: nil,
                photoCrop: nil
            ),
            unit: unit,
            showCoverInFullColor: false,
            showCoverFullScreen: false
        )
    }

    func placeholder(in context: Context) -> CountdownWidgetEntry {
        sampleEntry(date: Date(), unit: CountdownWidgetIntent().unit)
    }

    func snapshot(for configuration: CountdownWidgetIntent, in context: Context) async -> CountdownWidgetEntry {
        let now = Date()
        let item = resolveCountdown(for: configuration, now: now)
        // No countdowns yet: the gallery shows the sample, the Home Screen
        // the empty state.
        if item == nil, context.isPreview {
            return sampleEntry(date: now, unit: configuration.unit)
        }
        return makeEntry(for: item, date: now, configuration: configuration)
    }

    func timeline(for configuration: CountdownWidgetIntent, in context: Context) async -> Timeline<CountdownWidgetEntry> {
        let now = Date()
        let item = resolveCountdown(for: configuration, now: now)

        // The count only changes at midnight: one entry now, then one at
        // each of the next seven midnights. The app reloads the timeline
        // whenever a countdown is edited.
        let calendar = Calendar.current
        var dates = [now]
        var day = calendar.startOfDay(for: now)
        for _ in 0..<7 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            dates.append(next)
            day = next
        }

        let entries = dates.map {
            makeEntry(for: item, date: $0, configuration: configuration)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: - View

struct CountdownWidgetView: View {
    var entry: CountdownWidgetEntry

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.redactionReasons) private var redactionReasons

    // Same size as the City Time complication
    private static let badgeSize: CGFloat = 80
    private static let emojiPointSize: CGFloat = 40
    /// Background while loading and in the empty state: a neutral grey
    /// rather than any cover's colour.
    private static let neutralBackground = Color(white: 0.50)

    private var countdown: CountdownWidgetEntry.Countdown? {
        entry.countdown
    }

    /// Decoded cover photo, cut to its framing; nil for emoji covers.
    private var photoImage: UIImage? {
        guard let countdown, let photoData = countdown.photoData,
              let image = UIImage(data: photoData) else { return nil }
        return countdown.photoCrop?.croppedImage(from: image) ?? image
    }

    /// Dominant colour of the cover emoji, the same one the app's card uses.
    private var emojiColor: EmojiDominantColor? {
        countdown?.emoji.flatMap { EmojiDominantColor.cached(for: $0) }
    }

    /// How the cover is handed to the system in the Clear and Tinted Home
    /// Screen modes: desaturated with the rest of the widget, or kept in
    /// colour when the edit-widget toggle is on. Ignored in full-colour mode.
    private var coverRenderingMode: WidgetAccentedRenderingMode {
        entry.showCoverInFullColor ? .fullColor : .desaturated
    }

    /// "in 3 days" / "6 months ago" / "Today", phrased like the app's shared
    /// countdown footer; a hint to add one in the empty state.
    private var countdownString: String {
        guard let countdown else { return String(localized: "Tap to add") }
        // Held at the pause date while paused
        let count = entry.unit.count(from: countdown.pausedAt ?? entry.date, to: countdown.targetDate)
        if count.value == 0 {
            return String(localized: "Today")
        }
        let isOne = abs(count.value) == 1
        let unit = switch count.unit {
        case .years: isOne ? String(localized: "year") : String(localized: "years")
        case .months: isOne ? String(localized: "month") : String(localized: "months")
        case .days: isOne ? String(localized: "day") : String(localized: "days")
        }
        // Count and unit go through the catalog ("%lld %@") so languages
        // that set them solid, like Japanese ("3日"), can drop the space.
        let interval = String(localized: "\(abs(count.value)) \(unit)")
        return count.value < 0
            ? String(format: String(localized: "%@ ago"), interval)
            : String(format: String(localized: "in %@"), interval)
    }

    var body: some View {
        if entry.showCoverFullScreen, !redactionReasons.contains(.placeholder),
           let countdown, let cover = fullScreenCover {
            CountdownFullScreenView(
                countdown: countdown,
                cover: cover,
                date: entry.date,
                unit: entry.unit,
                coverRenderingMode: coverRenderingMode
            )
        } else {
            centredLayout
        }
    }

    /// What fills the widget with Show as Full Screen on; nil for a
    /// countdown without a cover, which keeps the centred layout.
    private var fullScreenCover: CountdownFullScreenView.Cover? {
        if let photoImage {
            return .photo(photoImage)
        }
        if let emoji = countdown?.emoji, let emojiColor {
            return .emoji(emoji, color: emojiColor.color)
        }
        return nil
    }

    /// The title on top, the cover in the centre circle, the count at the
    /// bottom.
    private var centredLayout: some View {
        ZStack {
            Group {
                if redactionReasons.contains(.placeholder) {
                    // Loading/placeholder state
                    Circle()
                        .fill(.white.opacity(0.10))
                } else {
                    badge
                        .overlay {
                            Circle()
                                .strokeBorder(.white.opacity(0.10), lineWidth: 1.50)
                                .blendMode(.plusLighter)
                        }
                }
            }
            .frame(width: Self.badgeSize, height: Self.badgeSize)

            VStack {
                // Keeps any emoji in the title shaded in the Clear and
                // Tinted modes instead of a flattened white blob.
                ColorEmojiText(countdown?.title ?? String(localized: "No Countdowns"))
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 8)

                Spacer(minLength: 0)

                Text(countdownString)
                    .font(.system(size: 15, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // The Clear and Tinted modes put the system's background in place
            // of the container's, so with the toggle on it's drawn over that
            if renderingMode == .accented, entry.showCoverInFullColor {
                background
            }
        }
        .containerBackground(for: .widget) {
            background
        }
    }

    /// The centre circle: the cover photo or emoji, or an hourglass in the
    /// empty state.
    @ViewBuilder
    private var badge: some View {
        if let photoImage {
            Image(uiImage: photoImage)
                .resizable()
                .widgetAccentedRenderingMode(coverRenderingMode)
                .scaledToFill()
                .frame(width: Self.badgeSize, height: Self.badgeSize)
                .clipShape(Circle())
        } else {
            ZStack {
                // Fills the badge frame so the hairline overlay hugs the circle
                Circle()
                    .fill(.clear)

                if let emoji = countdown?.emoji {
                    CoverEmoji(emoji: emoji, size: Self.emojiPointSize, coverRenderingMode: coverRenderingMode)
                } else {
                    // Empty state (and a countdown saved without a cover by
                    // an app version that still allowed that)
                    Image(systemName: "hourglass")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(.white.opacity(0.50))
                }
            }
        }
    }

    /// Background driven by the cover, as on the app's countdown card, in
    /// full colour in every mode.
    @ViewBuilder
    private var background: some View {
        if redactionReasons.contains(.placeholder) {
            ColorFill(Self.neutralBackground)
        } else if let photoImage {
            // Blurred copy of the cover photo, darkened a touch for text contrast
            GeometryReader { geometry in
                Image(uiImage: photoImage)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
                    .blur(radius: 24, opaque: true)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .overlay(ColorFill(.black.opacity(0.25)))
            }
        } else if let emojiColor {
            ColorFill(emojiColor.color)
        } else {
            // Empty state
            ColorFill(Self.neutralBackground)
        }
    }
}

/// A solid colour. In the Clear and Tinted Home Screen modes a colour keeps
/// only its opacity, drawn in the system's light colour, but an image keeps
/// its own, so the colour is handed over as one.
private struct ColorFill: View {
    let color: Color

    init(_ color: Color) {
        self.color = color
    }

    var body: some View {
        Image(uiImage: pixel)
            .resizable()
            .widgetAccentedRenderingMode(.fullColor)
    }

    /// One pixel of the colour, stretched to fill.
    private var pixel: UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { context in
            UIColor(color).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }
}

/// A cover emoji. In the Clear and Tinted Home Screen modes text is
/// flattened to a solid silhouette (a disco ball becomes a white disc), so
/// there the emoji is handed over as an image, which the system treats like
/// the cover photo: desaturated, or in full colour with the toggle on.
private struct CoverEmoji: View {
    let emoji: String
    let size: CGFloat
    let coverRenderingMode: WidgetAccentedRenderingMode

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if renderingMode == .accented, let glyph = rasterised {
            Image(uiImage: glyph)
                .widgetAccentedRenderingMode(coverRenderingMode)
        } else {
            Text(emoji)
                .font(.system(size: size))
        }
    }

    /// The emoji drawn with the same system font `Text` uses, at the
    /// screen's scale so it stays crisp.
    private var rasterised: UIImage? {
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size)]
        let string = emoji as NSString
        let imageSize = string.size(withAttributes: attributes)
        guard imageSize.width > 0, imageSize.height > 0 else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = displayScale
        return UIGraphicsImageRenderer(size: imageSize, format: format).image { _ in
            string.draw(at: .zero, withAttributes: attributes)
        }
    }
}

// MARK: - Full Screen

/// Show as Full Screen, laid out as the countdown's details are on Apple
/// Watch: the cover fills the widget, and the count runs along the bottom
/// above the title, with the arrow back or ahead, or the repeat or pause
/// symbol, at its end. Down there a photo blurs and fades into its own
/// colour, which the text reads on.
private struct CountdownFullScreenView: View {
    /// What fills the widget.
    enum Cover {
        case photo(UIImage)
        /// The emoji's colour, as behind the app's countdown card, with the
        /// emoji in the top-left corner.
        case emoji(String, color: Color)
    }

    let countdown: CountdownWidgetEntry.Countdown
    let cover: Cover
    let date: Date
    let unit: CountdownUnit
    let coverRenderingMode: WidgetAccentedRenderingMode

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.fontResolutionContext) private var fontResolutionContext

    private static let digitsFont = Font.system(size: 32, design: .rounded)
    private static let unitSize: CGFloat = 18
    private static let unitFont = Font.system(size: unitSize, weight: .medium, design: .rounded)
    private static let unitSpacing: CGFloat = 2
    private static let cornerEmojiSize: CGFloat = 36

    /// The photo blurs in by steps, each radius over its stretch down the
    /// widget, so it's smooth by the time it fades out.
    private static let blurSteps: [(radius: CGFloat, start: CGFloat, end: CGFloat)] = [
        (2, 0.36, 0.52),
        (5, 0.42, 0.6),
        (12, 0.5, 0.7),
        (28, 0.6, 0.82),
    ]
    /// Where down the widget the photo fades into its colour: some of it is
    /// left under the count, and next to none under the title.
    private static let fadeStart: CGFloat = 0.4
    private static let fadeEnd: CGFloat = 0.92
    /// The most light the colour the photo fades into gives off, as relative
    /// luminance: white text keeps a contrast of at least 5.25:1 on it.
    private static let maxFadeLuminance = 0.15

    /// Held at the pause date while paused.
    private var count: CountdownCount {
        unit.count(from: countdown.pausedAt ?? date, to: countdown.targetDate)
    }

    /// Whether the photo's colour and shading show with it: in the Clear and
    /// Tinted modes only when the toggle keeps its colours.
    private var keepsColors: Bool {
        renderingMode == .fullColor || coverRenderingMode == .fullColor
    }

    var body: some View {
        switch cover {
        case .photo(let photo):
            let fade = Self.fade(of: photo)
            details(cornerEmoji: nil)
                .background {
                    photoLayers(of: photo, fadingInto: fade.color, darkening: fade.darkening)
                }
                // Swapped for the system's own in the Clear and Tinted
                // modes, where the photo fades into that or, with the
                // toggle on, into the colour drawn over it
                .containerBackground(for: .widget) {
                    fade.color
                }
        case .emoji(let emoji, let color):
            details(cornerEmoji: emoji)
                .background {
                    // The Clear and Tinted modes put the system's background
                    // in place of the container's, so with the toggle on the
                    // colour is drawn over that
                    if renderingMode == .accented, coverRenderingMode == .fullColor {
                        ColorFill(color)
                    }
                }
                .containerBackground(for: .widget) {
                    color
                }
        }
    }

    /// The count above the title along the bottom, with `cornerEmoji` in
    /// the top-left corner if there is one.
    private func details(cornerEmoji: String?) -> some View {
        let count = self.count
        return VStack(alignment: .leading, spacing: 0) {
            if let cornerEmoji {
                CoverEmoji(emoji: cornerEmoji, size: Self.cornerEmojiSize, coverRenderingMode: coverRenderingMode)
            }

            Spacer(minLength: 0)

            countText(count)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                // Keeps any emoji in the title shaded in the Clear and
                // Tinted modes instead of a flattened white blob.
                ColorEmojiText(countdown.title)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                statusSymbol(for: count)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The years, months or days to go, or gone, with the unit after them;
    /// Today on the day itself.
    @ViewBuilder
    private func countText(_ count: CountdownCount) -> some View {
        if count.value == 0 {
            Text("Today")
                .font(Self.digitsFont)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        } else {
            let digits = "\(abs(count.value))"
            let unit = Self.unitSymbol(for: count.unit)
            let inkInset = leadingInkInset(of: digits, before: unit)
            HStack(alignment: .lastTextBaseline, spacing: Self.unitSpacing) {
                Text(verbatim: digits)
                    .font(Self.digitsFont)
                Text(unit)
                    .font(Self.unitFont)
                    // Ideographs sink about a tenth of their size below the
                    // Latin baseline, so a CJK unit is lifted onto the
                    // digits' as a Latin one sits
                    .baselineOffset(unit.unicodeScalars.contains { $0.properties.isIdeographic } ? Self.unitSize * 0.09 : 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            // The first digit's ink, rather than its box, starts at the
            // leading edge, in line with the title; a share of the width, as
            // the count can shrink to fit
            .visualEffect { content, geometry in
                content.offset(x: -inkInset * geometry.size.width)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.spokenCount(count))
        }
    }

    /// The repeat symbol for a repeating countdown, pause while paused,
    /// otherwise the arrow back once the event has happened, or ahead to it.
    private func statusSymbol(for count: CountdownCount) -> some View {
        let status: (symbolName: String, label: LocalizedStringKey) =
            if countdown.isRepeating {
                ("repeat", "Repeat")
            } else if countdown.pausedAt != nil {
                ("pause", "Paused")
            } else if count.value < 0 {
                ("arrow.left", "Happened")
            } else {
                ("arrow.right", "Happening")
            }
        return Image(systemName: status.symbolName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .blendMode(.plusLighter)
            .accessibilityLabel(Text(status.label))
    }

    /// The photo sharp at the top, blurring in and then fading out towards
    /// the bottom into `fadeColor`, darkening by `darkening` as it goes.
    private func photoLayers(of photo: UIImage, fadingInto fadeColor: Color, darkening: Double) -> some View {
        ZStack {
            // The system lightens the container background a touch, which
            // would set the colour apart from the photo. The Clear and Tinted
            // modes swap it for their own, which shows instead unless the
            // toggle keeps the photo's colours
            if keepsColors {
                ColorFill(fadeColor)
            }

            ZStack {
                filled(photoView(photo))

                ForEach(Self.blurSteps.indices, id: \.self) { index in
                    let step = Self.blurSteps[index]
                    filled(photoView(photo).blur(radius: step.radius, opaque: true))
                        .mask {
                            Self.easedGradient(from: 0, to: 1, between: step.start, and: step.end)
                        }
                }

                // Darkens it as it fades to the colour's brightness, for the
                // text over it
                if keepsColors {
                    ColorFill(.black)
                        .mask {
                            Self.easedGradient(from: 0, to: darkening, between: Self.fadeStart, and: 0.82)
                        }
                }
            }
            // The widget masks each layer on its own otherwise, and the
            // stacked copies of the photo add up to more of it than the mask
            // leaves
            .compositingGroup()
            .mask {
                Self.easedGradient(from: 1, to: 0, between: Self.fadeStart, and: Self.fadeEnd)
            }
        }
    }

    /// Black going from `startOpacity` at `start` down the widget to
    /// `endOpacity` at `end`, eased in and out: a straight gradient shows an
    /// edge where it starts and ends.
    private static func easedGradient(
        from startOpacity: Double,
        to endOpacity: Double,
        between start: CGFloat,
        and end: CGFloat
    ) -> LinearGradient {
        let segments = 10
        let stops = (0...segments).map { segment in
            let progress = Double(segment) / Double(segments)
            return Gradient.Stop(
                color: .black.opacity(startOpacity + (endOpacity - startOpacity) * eased(progress)),
                location: start + (end - start) * progress
            )
        }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    /// `progress` from 0 to 1, eased in and out.
    private static func eased(_ progress: Double) -> Double {
        progress * progress * (3 - 2 * progress)
    }

    private func photoView(_ photo: UIImage) -> some View {
        Image(uiImage: photo)
            .resizable()
            .widgetAccentedRenderingMode(coverRenderingMode)
            .scaledToFill()
    }

    /// `content` filling the widget, cut to it whatever the photo's shape.
    private func filled(_ content: some View) -> some View {
        Color.clear
            .overlay { content }
            .clipped()
    }

    /// What the photo fades into: the average colour of the part of it in
    /// the widget's lower half, a quarter darker, as the app's cards darken
    /// their photo for white text, and a light one darker still. With it,
    /// the share of that average's light it takes away.
    private static func fade(of photo: UIImage) -> (color: Color, darkening: Double) {
        let lowerHalf = CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        guard let blocks = colors(of: photo, in: lowerHalf, columns: 8, rows: 4) else { return (.black, 1) }
        let red = blocks.reduce(0) { $0 + $1.red } / Double(blocks.count)
        let green = blocks.reduce(0) { $0 + $1.green } / Double(blocks.count)
        let blue = blocks.reduce(0) { $0 + $1.blue } / Double(blocks.count)

        var scale = 0.75
        let fadeLuminance = luminance(red * scale, green * scale, blue * scale)
        if fadeLuminance > maxFadeLuminance {
            scale *= pow(maxFadeLuminance / fadeLuminance, 1 / 2.2)
        }
        return (Color(.sRGB, red: red * scale, green: green * scale, blue: blue * scale), 1 - scale)
    }

    /// The photo's colours over `area` of its middle square, which the
    /// square widget shows, squeezed down to `columns` by `rows` blocks:
    /// sRGB components from 0 to 1, a row at a time from the top.
    private static func colors(
        of photo: UIImage,
        in area: CGRect,
        columns: Int,
        rows: Int
    ) -> [(red: Double, green: Double, blue: Double)]? {
        guard let image = photo.cgImage else { return nil }
        let side = CGFloat(min(image.width, image.height))
        let region = CGRect(
            x: (CGFloat(image.width) - side) / 2 + area.minX * side,
            y: (CGFloat(image.height) - side) / 2 + area.minY * side,
            width: area.width * side,
            height: area.height * side
        )
        guard let cropped = image.cropping(to: region.integral),
              let context = CGContext(
                  data: nil,
                  width: columns,
                  height: rows,
                  bitsPerComponent: 8,
                  bytesPerRow: columns * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        return (0..<(columns * rows)).map { block in
            (
                red: Double(pixels[block * 4]) / 255,
                green: Double(pixels[block * 4 + 1]) / 255,
                blue: Double(pixels[block * 4 + 2]) / 255
            )
        }
    }

    /// The relative luminance of an sRGB colour.
    private static func luminance(_ red: Double, _ green: Double, _ blue: Double) -> Double {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// How far in from the leading edge the ink of `digits` starts, as a share
    /// of the count's width, with `unit` after them.
    private func leadingInkInset(of digits: String, before unit: String) -> CGFloat {
        let digitsMetrics = Self.digitsFont.resolve(in: fontResolutionContext).metrics(of: digits)
        let unitWidth = Self.unitFont.resolve(in: fontResolutionContext).metrics(of: unit).width
        return digitsMetrics.leadingInkInset / (digitsMetrics.width + Self.unitSpacing + unitWidth)
    }

    /// Localized compact unit after the count: "y", "mo" or "d" in English,
    /// "年", "个月" or "天" in Chinese.
    private static func unitSymbol(for unit: CountdownUnit) -> String {
        switch unit {
        case .years: String(localized: "y")
        case .months: String(localized: "mo")
        case .days: String(localized: "d")
        }
    }

    /// The count in words, e.g. "6 months".
    private static func spokenCount(_ count: CountdownCount) -> String {
        var components = DateComponents()
        switch count.unit {
        case .years: components.year = abs(count.value)
        case .months: components.month = abs(count.value)
        case .days: components.day = abs(count.value)
        }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        // Its words are in its calendar's language
        var calendar = Calendar.current
        calendar.locale = .current
        formatter.calendar = calendar
        return formatter.string(from: components) ?? ""
    }
}

private extension Font.Resolved {
    /// How wide `text` is in this font, and how far in from its leading edge
    /// its ink starts.
    func metrics(of text: String) -> (width: CGFloat, leadingInkInset: CGFloat) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: ctFont]))
        return (CTLineGetBoundsWithOptions(line, []).width, CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).minX)
    }
}

// MARK: - Widget

struct CountdownWidget: Widget {
    let kind: String = SharedWidgetStore.countdownWidgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: CountdownWidgetIntent.self,
            provider: CountdownWidgetProvider()
        ) { entry in
            CountdownWidgetView(entry: entry)
                .widgetURL(.widgetTap)
                .widgetLanguage()
        }
        .configurationDisplayName("Countdown")
        .description("Shows the time to an event.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}
