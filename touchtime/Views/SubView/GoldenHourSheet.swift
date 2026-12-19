//
//  GoldenHourSheet.swift
//  touchtime
//
//  Created on 18/12/2026.
//

import SwiftUI
import Combine

/// The city's evening golden hour, laid out as the Daylight sheet: a glass
/// bar that fills up while the golden hour lasts, and how long it lasts.
struct GoldenHourSheet: View {
    let timeZoneIdentifier: String
    /// What the sun over the city is looked up by.
    let cityIdentifier: String
    let timeOffset: TimeInterval

    @Environment(\.dismiss) private var dismiss
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @State private var currentDate: Date = Date()

    // Timer to keep the bar's fill and the time left live
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var adjustedDate: Date {
        currentDate.addingTimeInterval(timeOffset)
    }

    /// The day's evening golden hour, or nil on a day the sun doesn't go
    /// down through it.
    private var goldenHour: DateInterval? {
        guard let coords = TimeZoneCoordinates.getCoordinate(for: cityIdentifier) else {
            return nil
        }
        let events = SolarCalculator.events(
            latitude: coords.latitude,
            longitude: coords.longitude,
            date: adjustedDate,
            timeZone: TimeZone(identifier: timeZoneIdentifier) ?? .current
        )
        guard events.eveningGoldenHourEnd > events.eveningGoldenHourStart else { return nil }
        return DateInterval(start: events.eveningGoldenHourStart, end: events.eveningGoldenHourEnd)
    }

    /// How long the golden hour lasts, or while it's on, how long it has left.
    private func statusText(for goldenHour: DateInterval) -> String {
        let now = adjustedDate
        if now >= goldenHour.start && now < goldenHour.end {
            return String(
                format: String(localized: "Golden hour ends in %@"),
                DaylightSheet.formatCountdown(Self.shownTimeLeft(until: goldenHour.end, from: now))
            )
        }
        return String(
            format: String(localized: "Golden hour lasts %@"),
            DaylightSheet.formatCountdown(Self.shownDuration(of: goldenHour))
        )
    }

    /// From the current minute to the minute the golden hour ends, so the time
    /// left agrees with the clock and the end time on the Golden Hour card.
    /// Never under a minute: the golden hour runs a few seconds into the
    /// minute it ends.
    private static func shownTimeLeft(until end: Date, from now: Date) -> TimeInterval {
        max(wholeMinutes(end) - wholeMinutes(now), 1) * 60
    }

    /// From the minute the golden hour starts to the minute it ends, so the
    /// length agrees with the times on the Golden Hour card.
    private static func shownDuration(of goldenHour: DateInterval) -> TimeInterval {
        (wholeMinutes(goldenHour.end) - wholeMinutes(goldenHour.start)) * 60
    }

    private static func wholeMinutes(_ date: Date) -> TimeInterval {
        (date.timeIntervalSinceReferenceDate / 60).rounded(.down)
    }

    var body: some View {
        let goldenHour = self.goldenHour

        NavigationStack {
            VStack(spacing: 24) {
                GoldenHourBar(date: adjustedDate, goldenHour: goldenHour)

                if let goldenHour {
                    let status = statusText(for: goldenHour)
                    Text(status)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.spring(), value: status)
                }
            }
            .padding(.horizontal, 24)
            .frame(maxHeight: .infinity, alignment: .center)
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
                    Text("Golden Hour")
                        .font(.headline)
                }
            }
            .onReceive(timer) { now in
                let calendar = Calendar.current
                if calendar.component(.minute, from: now) != calendar.component(.minute, from: currentDate) {
                    currentDate = now
                }
            }
            .presentationDetents([.height(200)])
        }
    }
}

/// The golden hour on glass, its start at the leading edge and its end at the
/// trailing edge, filling up from the leading edge while it lasts, as the
/// Golden Hour card does. The fill brightens toward the current moment.
private struct GoldenHourBar: View {
    let date: Date
    /// Nil on a day the sun doesn't go down through the golden hour.
    let goldenHour: DateInterval?

    private static let barHeight: CGFloat = 36
    private static let barShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    private var isInGoldenHour: Bool {
        goldenHour?.contains(date) ?? false
    }

    private var isBeforeGoldenHour: Bool {
        guard let goldenHour else { return false }
        return date < goldenHour.start
    }

    private var isAfterGoldenHour: Bool {
        guard let goldenHour else { return false }
        return date > goldenHour.end
    }

    private var fillProgress: Double {
        guard let goldenHour, goldenHour.duration > 0 else { return 0 }
        let fraction = date.timeIntervalSince(goldenHour.start) / goldenHour.duration
        return min(max(fraction, 0), 1)
    }

    var body: some View {
        GeometryReader { geometry in
            LinearGradient(
                colors: [.white.opacity(0), .white.opacity(0.5)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .blendMode(.plusLighter)
            .frame(width: geometry.size.width * CGFloat(fillProgress))
            .opacity(isInGoldenHour ? 1 : 0)
            .frame(width: geometry.size.width, height: Self.barHeight, alignment: .leading)
            .overlay {
                ZStack {
                    Text("Not started yet")
                        .opacity(isBeforeGoldenHour ? 1 : 0)
                        .animation(.spring(), value: isBeforeGoldenHour)
                    Text("Already ended")
                        .opacity(isAfterGoldenHour ? 1 : 0)
                        .animation(.spring(), value: isAfterGoldenHour)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)
            }
            .clipShape(Self.barShape)
            .glassEffect(.clear, in: Self.barShape)
        }
        .frame(height: Self.barHeight)
    }
}
