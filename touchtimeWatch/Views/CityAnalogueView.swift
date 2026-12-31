//
//  CityAnalogueView.swift
//  touchtimeWatch
//

import SwiftUI

/// The city's time on a watch face as big as the daylight ring with its hours
/// around it: the hours on a glass ring, fading from the city's hour now, or
/// counting the seconds round it once it's tapped, and inside the ring its
/// Additional Time over its day. While the Digital Crown shows another time,
/// the ring keeps to the hours, only that time's lit, and inside the ring that
/// time shows over the watch's own. The hands sweep round rather than tick,
/// and as the Digital Crown moves the time an hour at a time, only the hour
/// hand turns, the minute and second hands blurring out where they are until
/// it's back at now, which it takes the short way round to.
struct CityAnalogueView: View {
    let date: Date
    let timeZone: TimeZone
    /// Whether the city is Local, whose time shift is always empty.
    let isLocal: Bool
    /// While the Digital Crown shows another time, the hands stop at it.
    let isAdjusting: Bool
    /// Now, while the Digital Crown shows another time.
    var referenceDate: Date? = nil

    @Environment(\.locale) private var locale
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @AppStorage(AdditionalTime.storageKey) private var additionalTime: AdditionalTime = .timeShift
    @AppStorage(WatchTimeFormat.use24HourFormatKey) private var use24HourFormat = WatchTimeFormat.systemUses24HourFormat
    /// Whole turns of the hour hand the hands are ahead of the time, or behind
    /// it, from going the short way back to now from the time the Digital
    /// Crown showed rather than back the way the time went.
    @State private var turnsAhead: Double = 0
    /// The time the Digital Crown showed last.
    @State private var lastAdjustedDate: Date?
    /// Whether the ring counts the seconds round it: a tick for each second
    /// round its outer edge, every fifth one longer, and inside them the
    /// seconds in fives, as bright as each other. Never while the Digital
    /// Crown shows another time, which the hours show instead.
    @State private var showsSeconds = false

    /// The city's hour now, 1 to 12, which stays now while the Digital Crown
    /// shows another time, as on the daylight ring's hours.
    private var currentHour: Int {
        dialHour(of: referenceDate ?? date)
    }

    /// `date`'s hour on the city's clock, 1 to 12.
    private func dialHour(of date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date) % 12
        return hour == 0 ? 12 : hour
    }

    /// The hands' time on `timeZone`'s clock as VoiceOver reads a clock's
    /// digits, with AM or PM.
    private func spokenTime(in timeZone: TimeZone) -> String {
        let time = WatchTimeFormat.time(date, in: timeZone, use24HourFormat: use24HourFormat)
        return [time.digits, time.period].compactMap { $0 }.joined(separator: " ")
    }

    /// How far the city is from the watch's time zone, or from UTC, or while
    /// the Digital Crown shows another time, that time, which the hands show
    /// only to the hour. Local's time shift gives way to its location, as in
    /// the list.
    @ViewBuilder
    private var additionalTimeLabel: some View {
        if isLocal && additionalTime == .timeShift && !isAdjusting {
            Image(systemName: "location.fill")
                .accessibilityHidden(true)
                .transition(.blurReplace)
        } else {
            let text = isAdjusting
                ? WatchTimeFormat.time(date, in: timeZone, use24HourFormat: use24HourFormat).digits
                : additionalTime.text(for: timeZone, at: date)

            // One text for both, so that it rolls from one to the other.
            Text(text)
                // Read first already, as the hands' time.
                .accessibilityHidden(isAdjusting)
                .transition(.blurReplace)
        }
    }

    /// The day of the week and of the month, as a watch face's date shows them,
    /// or while the Digital Crown shows another time, the watch's own time then
    /// after its location. Only the time, even where the watch's day is another.
    private var dayLabel: some View {
        let day = date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated).day())
        let localTime = WatchTimeFormat.time(date, in: .autoupdatingCurrent, use24HourFormat: use24HourFormat)

        return HStack(spacing: 2) {
            if isAdjusting {
                Image(systemName: "location.fill")
                    .font(.footnote)
                    .accessibilityLabel("Local")
                    .transition(.blurReplace)
            }

            // One text for both, so that it rolls from one to the other.
            Text(isAdjusting ? localTime.digits : day)
                .textCase(.uppercase)
                .accessibilityLabel(isAdjusting ? spokenTime(in: .autoupdatingCurrent) : day)
        }
    }

    /// On the way back to now, the turns ahead with those from now round to
    /// the time the Digital Crown showed last, so that the hour hand goes no
    /// more than half way round.
    private var handTurnsAhead: Double {
        guard !isAdjusting, let lastAdjustedDate else { return turnsAhead }
        return turnsAhead + DialTime(lastAdjustedDate, in: timeZone).turns(from: DialTime(date, in: timeZone))
    }

    var body: some View {
        GeometryReader { geometry in
            // As big as the border around the daylight ring's hours.
            let layout = AnalogueDialLayout(diameter: max(0, min(geometry.size.width - 16, geometry.size.height)))
            let turns = handTurnsAhead

            ZStack {
                ZStack {
                    glassRing(layout: layout)
                        .accessibilityHidden(true)

                    // Clear of the middle by as much above as below.
                    ZStack {
                        additionalTimeLabel
                            .frame(width: layout.textWidth)
                            .position(x: layout.center.x, y: layout.center.y - layout.textOffset)

                        dayLabel
                            .frame(width: layout.textWidth)
                            .position(x: layout.center.x, y: layout.center.y + layout.textOffset)
                    }
                    .font(.system(.body, design: .rounded, weight: .medium))
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    // Any larger and they run into the hands' middle.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel { label in
                        Text(spokenTime(in: timeZone))
                        label
                    }
                }
                // Cut out inside the hands' bars, which the sky shows in.
                .mask {
                    TimelineView(.animation(paused: isAdjusting || isLuminanceReduced)) { context in
                        hands(at: context.date, turns: turns, layout: layout, isCutout: true)
                    }
                }

                // Not while the hands stop at the time the Digital Crown
                // shows, nor once the screen dims with the wrist down.
                TimelineView(.animation(paused: isAdjusting || isLuminanceReduced)) { context in
                    hands(at: context.date, turns: turns, layout: layout)
                }
                .accessibilityHidden(true)
                // Taps on the ring under them reach it.
                .allowsHitTesting(false)
            }
            .frame(width: layout.diameter, height: layout.diameter)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        // The circle's narrow top fits between the toolbar controls, as the
        // daylight ring's does.
        .padding(.top, -20)
        .padding(.bottom, 8)
        .onChange(of: date, initial: true) {
            if isAdjusting {
                lastAdjustedDate = date
            }
        }
        .onChange(of: isAdjusting) {
            if isAdjusting {
                withAnimation(.smooth) {
                    showsSeconds = false
                }
            } else {
                // Kept, so that the hands count on from the turn they went
                // back to.
                turnsAhead = handTurnsAhead
                lastAdjustedDate = nil
            }
        }
    }

    /// The hands as they are at `timelineDate`, their timeline's date, or the
    /// cutout of their bars that the dial under them is masked to.
    private func hands(
        at timelineDate: Date,
        turns: Double,
        layout: AnalogueDialLayout,
        isCutout: Bool = false
    ) -> AnalogueHands {
        AnalogueHands(
            // With the wrist down the hands keep to the minute, but never
            // back from where they stopped.
            now: DialTime(isLuminanceReduced ? max(timelineDate, date) : timelineDate, in: timeZone)
                .turned(by: turns),
            shown: DialTime(date, in: timeZone).turned(by: turns),
            adjustment: isAdjusting ? 1 : 0,
            showsMinuteHand: !isAdjusting,
            showsSecondHand: !isAdjusting && !isLuminanceReduced,
            layout: layout,
            isCutout: isCutout
        )
    }

    /// The hours upright around the glass ring, fading from the city's hour
    /// now, or the seconds in fives inside a tick for each second round its
    /// edge, which tapping the ring brings in and takes away.
    private func glassRing(layout: AnalogueDialLayout) -> some View {
        ZStack {
            ForEach(0..<60, id: \.self) { second in
                let length = showsSeconds ? (second % 5 == 0 ? layout.majorTickLength : layout.tickLength) : 0

                // Turned round the ring's middle rather than in a frame of
                // its own, whose edges would round to whole pixels, leaving
                // some ticks a pixel wider or longer than others.
                RadialBar(start: layout.tickOuterRadius - length, end: layout.tickOuterRadius, width: layout.tickWidth)
                    .fill(.white.opacity(second % 5 == 0 ? 1 : 0.25))
                    .opacity(showsSeconds ? 1 : 0)
                    .blendMode(.plusLighter)
                    .rotationEffect(.degrees(Double(second) * 6))
                    .animation(tickAnimation(second: second), value: showsSeconds)
            }

            ForEach(1...12, id: \.self) { hour in
                let number = showsSeconds ? hour * 5 : hour

                Text(verbatim: String(number))
                    .font(.system(size: layout.hourFontSize, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText(value: Double(number)))
                    .scaleEffect(showsSeconds ? layout.secondNumberScale : 1)
                    .foregroundStyle(.white.opacity(showsSeconds ? 1 : opacity(ofHour: hour)))
                    .blendMode(.plusLighter)
                    .position(layout.point(
                        atHour: hour,
                        radius: showsSeconds ? layout.secondNumberRadius : layout.hourRadius
                    ))
            }
        }
        // The brightness moves along to the next hour.
        .animation(.smooth, value: currentHour)
        .frame(width: layout.diameter, height: layout.diameter)
        .glassEffect(.regular.interactive(), in: layout.ring)
        .contentShape(layout.ring)
        .onTapGesture {
            withAnimation(.smooth) {
                showsSeconds.toggle()
            }
        }
        // Not while the Digital Crown shows another time, glass and all.
        .allowsHitTesting(!isAdjusting)
        // Felt for taps, not as the Digital Crown takes the seconds away with
        // clicks of its own.
        .sensoryFeedback(.impact(flexibility: .soft), trigger: showsSeconds) { _, _ in !isAdjusting }
    }

    /// The ticks come in one after another round from the top, and go back
    /// the other way, quicker.
    private func tickAnimation(second: Int) -> Animation {
        showsSeconds
            ? .smooth(duration: 0.35).delay(Double(second) / 60 * 0.4)
            : .smooth(duration: 0.25).delay(Double(59 - second) / 60 * 0.2)
    }

    /// The city's hour now at full brightness, each hour after it round the
    /// dial a step dimmer, down to a quarter for the hour before it, or while
    /// the Digital Crown shows another time, its hour at full brightness and
    /// every other at a fifth.
    private func opacity(ofHour hour: Int) -> Double {
        guard !isAdjusting else { return hour == dialHour(of: date) ? 1 : 0.2 }
        return AnalogueDialLayout.opacity(ofHour: hour, currentHour: currentHour)
    }
}

#Preview {
    NavigationStack {
        CityAnalogueView(date: .now, timeZone: .current, isLocal: true, isAdjusting: false)
            .ignoresSafeArea(edges: .bottom)
            .containerBackground(for: .navigation) {
                CitySkyBackground(date: .now, timeZone: .current)
            }
    }
}
