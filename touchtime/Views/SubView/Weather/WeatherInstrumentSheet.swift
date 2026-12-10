//
//  WeatherInstrumentSheet.swift
//  touchtime
//
//  The watch's Wind, UV Index and Pressure, each in a sheet that opens from
//  its card's complication in the details: the wind on a compass, and the UV
//  index and the pressure each on a gauge with the forecast's days around it.
//

import SwiftUI

/// What the wind, UV index and pressure cards' complications open.
enum WeatherInstrument: String, Identifiable {
    case wind
    case uvIndex
    case pressure

    var id: String { rawValue }

    /// As its card names it.
    var title: LocalizedStringKey {
        switch self {
        case .wind: "Wind"
        case .uvIndex: "UV Index"
        case .pressure: "Pressure"
        }
    }
}

struct WeatherInstrumentSheet: View {
    let instrument: WeatherInstrument
    /// The city's time zone, which its days are midnights in.
    let timeZoneIdentifier: String
    /// What the city's weather is looked up by.
    let cityIdentifier: String
    /// Whether the wind's compass and the pressure's barometer go live. Only
    /// Local does, as on the watch: they read where the iPhone is, not the
    /// city.
    let canGoLive: Bool

    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("dateStyle") private var dateStyle = "Relative"
    @AppStorage(WindSpeedUnit.storageKey) private var windSpeedUnit = WindSpeedUnit.kilometersPerHour
    @AppStorage(PressureUnit.storageKey) private var pressureUnit = PressureUnit.millibars
    @Environment(\.dismiss) private var dismiss
    /// How many days after today the UV index's or the pressure's gauge
    /// shows.
    @State private var daysAhead = 0
    /// Whether the wind's compass or the pressure's barometer is live: where
    /// the iPhone is rather than the city.
    @State private var isLive = false
    /// Whether the reset button shows, which follows `showsLaterDay` without
    /// animation, though the reset changes the day in one: removed animated
    /// from the iPhone Duo's vertical bar, the button leaves its glass
    /// behind, empty, at the bottom of the sheet.
    @State private var showsResetButton = false
    /// The room the instrument has with the sheet at its detent, and where
    /// on screen it was. Pulled up past it the sheet stretches, and the
    /// instrument keeps to this room rather than growing with the sheet,
    /// which bent the wind's glass disc out of round until its size settled.
    @State private var instrumentRoom: CGRect?
    /// Where on screen the top of the room there is was last.
    @State private var roomTop: CGFloat?

    private var timeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? .current
    }

    /// Whether the gauge shows a day after today rather than now.
    private var showsLaterDay: Bool {
        !isLive && daysAhead > 0
    }

    var body: some View {
        NavigationStack {
            // Each shows now, whatever time the details are scrolled to.
            TimelineView(.everyMinute) { context in
                Group {
                    // Not until there's room for it: laid out first in none,
                    // up in the corner, its labels came in from there as the
                    // sheet opened.
                    if instrumentRoom != nil {
                        switch instrument {
                        case .wind:
                            WindCompassView(
                                date: context.date,
                                cityIdentifier: cityIdentifier,
                                windSpeedUnit: windSpeedUnit,
                                canGoLive: canGoLive,
                                isLive: $isLive
                            )
                        case .uvIndex:
                            UVIndexGaugeView(
                                date: context.date,
                                timeZone: timeZone,
                                cityIdentifier: cityIdentifier,
                                dateStyle: dateStyle,
                                daysAhead: $daysAhead
                            )
                        case .pressure:
                            PressureGaugeView(
                                date: context.date,
                                timeZone: timeZone,
                                cityIdentifier: cityIdentifier,
                                pressureUnit: pressureUnit,
                                dateStyle: dateStyle,
                                daysAhead: $daysAhead,
                                canGoLive: canGoLive,
                                isLive: $isLive
                            )
                        }
                    }
                }
                // Under the title, however far up the sheet is pulled.
                .frame(width: instrumentRoom?.width, height: instrumentRoom?.height)
                // The room there is, whatever of it the instrument takes:
                // without the minimums, no less than the instrument's.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { room in
                    updateInstrumentRoom(room)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .onChange(of: showsLaterDay) { _, showsLaterDay in
                var update = Transaction()
                update.disablesAnimations = true
                withTransaction(update) {
                    showsResetButton = showsLaterDay
                }
            }
            .navigationBarTitleDisplayMode(.inline)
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
                    Text(instrument.title)
                        .font(.headline)
                }

                // Back to today, as the details' reset is back to now
                if showsResetButton {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            if hapticEnabled {
                                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            }
                            withAnimation(.smooth) {
                                daysAhead = 0
                            }
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .fontWeight(.semibold)
                                .foregroundStyle(.black)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .accessibilityLabel("Reset")
                    }
                }
            }
            .presentationDetents([.medium])
            // As the moon phase's sheet: solid black on top fading to fully
            // transparent at the bottom, in place of the Liquid Glass.
            .presentationBackground {
                LinearGradient(
                    colors: [.black, .black.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    /// Takes `room` for the instrument's, unless it's only moved, or grown
    /// with its top moving, now or just before: pulled up past its detent,
    /// the sheet moves the room's top up and then grows it, and settling
    /// back, moves it down and then shrinks it. Grown with its top held, as
    /// when a bar that came goes again, the room is the sheet's to fit.
    private func updateInstrumentRoom(_ room: CGRect) {
        // As the sheet first lays out, before it has a size.
        guard !room.isEmpty else { return }
        defer { roomTop = room.minY }
        if let instrumentRoom, let roomTop, room.width == instrumentRoom.width {
            if room.height == instrumentRoom.height { return }
            let isTopHeld = abs(room.minY - instrumentRoom.minY) < 0.5 && abs(room.minY - roomTop) < 0.5
            if room.height > instrumentRoom.height, !isTopHeld { return }
        }
        // At once, whatever the change comes with: animated, the
        // instrument's labels travel from where it was laid out before.
        var update = Transaction()
        update.disablesAnimations = true
        withTransaction(update) {
            instrumentRoom = room
        }
    }
}
