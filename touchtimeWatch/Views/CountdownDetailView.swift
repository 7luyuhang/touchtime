//
//  CountdownDetailView.swift
//  touchtimeWatch
//

import SwiftUI
import UIKit

/// A countdown laid out like a city's World Time: its cover in glass, as in
/// the middle of its card on iPhone, where the map is, its count where the
/// time is, and its title along the bottom, with the arrow back or ahead,
/// or the repeat or pause symbol, after it, and its date at the top, over
/// the background its row is filled with. A tap on a cover photo grows it
/// into a square down to near the bottom of the screen as the count and
/// title blur away, and another tap shrinks it back.
struct CountdownDetailView: View {
    let countdown: WatchCountdown

    @Environment(WatchCityStore.self) private var cityStore
    /// The unit a tap on the count switched it to, or nil for the one the
    /// list counts in. Not kept: the details open in that one again.
    @State private var unit: CountdownUnit?
    /// Whether a tap has grown the cover photo into a square in the count's
    /// and title's place. Not kept either.
    @State private var isPhotoExpanded = false

    var body: some View {
        // Each minute, so the count turns over at midnight, and a
        // repeating countdown's date moves on once it passes
        TimelineView(.everyMinute) { context in
            let targetDate = countdown.effectiveTargetDate(at: context.date)
            let photo = self.photo
            // Not once the iPhone takes the photo away, which would leave
            // nothing to tap to bring the count back
            let showsLargePhoto = isPhotoExpanded && photo != nil

            VStack(spacing: 0) {
                CountdownCover(countdown: countdown, photo: photo, isExpanded: showsLargePhoto) {
                    withAnimation(.spring(duration: 0.5, bounce: 0.2)) {
                        isPhotoExpanded.toggle()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, showsLargePhoto ? 14 : 4)
                // Over the count and title as they blur away
                .zIndex(1)

                if !showsLargePhoto {
                    CountdownDays(countdown: countdown, now: context.date, size: .large, unit: unit ?? cityStore.countdownUnit)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // The digits can shrink to fit, so the stack would
                        // otherwise squeeze them to make room for the cover
                        .fixedSize(horizontal: false, vertical: true)
                        .scenePadding(.navigationBar, edges: .horizontal)
                        .contentShape(.rect)
                        .onTapGesture {
                            switchUnit(at: context.date)
                        }
                        .sensoryFeedback(.impact(flexibility: .soft), trigger: unit)
                        .transition(.blurReplace)
                }

                // Blurring within the stack keeps the blend mode outside the
                // blur, which would otherwise grey the title as it comes and goes
                ZStack {
                    if !showsLargePhoto {
                        HStack(alignment: .firstTextBaseline) {
                            MarqueeText(countdown.title, alignment: .leading)
                                .foregroundStyle(.secondary)

                            CountdownStatusSymbol(countdown: countdown, now: context.date)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .scenePadding(.navigationBar, edges: .horizontal)
                        .padding(.bottom, 14)
                        .transition(.blurReplace)
                    }
                }
                .blendMode(.plusLighter)
            }
            // As in World Time, the count and title sit low enough to
            // leave the cover room above them
            .ignoresSafeArea(edges: .bottom)
            .accessibilityElement(children: .combine)
            .accessibilityAction {
                switchUnit(at: context.date)
            }
            .navigationTitle(Text(targetDate, format: .dateTime.year().month().day()))
        }
        // Behind the content rather than as the navigation's container
        // background, which watchOS dims, darker towards the bottom: the
        // details grow out of their row and shrink back into it, so they're
        // filled as brightly as it is
        .background {
            if let background = countdown.background {
                CountdownBackground(background: background)
                    .ignoresSafeArea()
            }
        }
        .toolbarForegroundStyle(.primary, for: .navigationBar)
    }

    /// As the list's toolbar goes, from days to months to years and round
    /// again, past a unit without a whole one to go, or gone: less than a
    /// month off, there's only days.
    private func switchUnit(at now: Date) {
        let shownUnit = CountdownDays.count(of: countdown, in: unit ?? cityStore.countdownUnit, now: now).unit
        let laterUnits = [shownUnit.next, shownUnit.next.next]
        guard let nextUnit = laterUnits.first(where: {
            CountdownDays.count(of: countdown, in: $0, now: now).unit != shownUnit
        }) else { return }
        withAnimation(.smooth) {
            unit = nextUnit
        }
    }

    /// The cover photo, or the few pixels of it behind the row when it was
    /// too much to send.
    private var photo: UIImage? {
        if let coverPhoto = countdown.coverPhoto {
            return Self.decodedPhoto(from: coverPhoto)
        }
        if case .photo(let thumbnail) = countdown.background {
            return Self.decodedPhoto(from: thumbnail)
        }
        return nil
    }

    /// The photo decoded last, memoised: decoded again as it grows or
    /// shrinks, the same photo would cross-fade with its old self.
    private static var lastPhoto: (data: Data, image: UIImage?)?

    private static func decodedPhoto(from data: Data) -> UIImage? {
        if let lastPhoto, lastPhoto.data == data {
            return lastPhoto.image
        }
        let image = UIImage(data: data)
        lastPhoto = (data, image)
        return image
    }
}

/// A countdown's cover photo, or its emoji, in a glass circle. Every
/// countdown has one on the iPhone; as in the Countdown widget, an
/// hourglass stands in for one the watch hasn't been sent: before the
/// iPhone first sends covers, or for a photo too big to send with no emoji
/// under it. A photo can grow into a square as big as the cover's room.
private struct CountdownCover: View {
    let countdown: WatchCountdown
    /// The cover photo, or nil for the emoji or the hourglass.
    let photo: UIImage?
    /// Whether the photo has grown into a square as big as the cover's room.
    let isExpanded: Bool
    let onPhotoTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let diameter: CGFloat = 88
    private static let expandedCornerRadius: CGFloat = 32

    var body: some View {
        Group {
            if let photo {
                // The circle is the square rounded by half its side, so one
                // grows into the other
                let shape = RoundedRectangle(cornerRadius: isExpanded ? Self.expandedCornerRadius : Self.diameter / 2)
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    // In an overlay, so the photo fills the square without
                    // sizing it
                    .overlay {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipShape(shape)
                    .glassEffect(.clear.interactive(), in: shape)
                    .contentShape(shape)
                    .onTapGesture(perform: onPhotoTap)
                    .frame(
                        minWidth: isExpanded ? 0 : Self.diameter,
                        maxWidth: isExpanded ? .infinity : Self.diameter,
                        minHeight: isExpanded ? 0 : Self.diameter,
                        maxHeight: isExpanded ? .infinity : Self.diameter
                    )
                    // With Reduce Motion, the circle and the square cross-fade
                    // rather than one growing into the other
                    .id(reduceMotion ? isExpanded : nil)
            } else {
                ZStack {
                    if let emoji = countdown.emoji {
                        Text(emoji)
                            .font(.system(size: 50))
                    } else {
                        Image(systemName: "hourglass")
                            .font(.system(size: 35, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: Self.diameter, height: Self.diameter)
                .glassEffect(.clear.interactive(), in: .circle)
            }
        }
        .accessibilityHidden(true)
    }
}
