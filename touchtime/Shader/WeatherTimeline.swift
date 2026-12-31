//
//  WeatherTimeline.swift
//  touchtime
//
//  When the weather's shaders, the rain and the clouds, draw a new frame,
//  and when they hold still instead.
//

import SwiftUI

/// The frames the rain and the clouds are drawn in: the same ones for every
/// view of either, whenever it came on screen, as they fall on beats counted
/// from a date they all share. A frame in which any of them changes has the
/// whole screen put together again, so the fewer frames they change in
/// between them, the less they cost.
nonisolated struct WeatherFrameSchedule: TimelineSchedule {
    /// Seconds between frames. The clouds move about a pixel in that time;
    /// it's the rain's falling drops that more frames would smooth.
    static let frameInterval: TimeInterval = 1.0 / 15.0

    /// Stops at the frame it starts on.
    let paused: Bool
    /// How many frames there are to each of the rain's and the clouds', for
    /// what takes more of them to move smoothly.
    var rate = 1.0

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> LazyMapSequence<UnfoldFirstSequence<Double>, Date> {
        sequence(first: Self.frame(at: startDate)) { [paused, rate] frame in
            paused ? nil : frame + 1 / rate
        }
        .lazy
        .map(Self.date(ofFrame:))
    }

    /// When the frame on screen at `date` was due.
    static func frameDate(at date: Date) -> Date {
        Self.date(ofFrame: frame(at: date))
    }

    /// The frame on screen at `date`, the latest one due by then, as its
    /// number counted from the reference date.
    private static func frame(at date: Date) -> Double {
        let seconds = date.timeIntervalSinceReferenceDate
        let frame = (seconds / frameInterval).rounded(.down)
        // However the division rounds
        return frame * frameInterval > seconds ? frame - 1 : frame
    }

    private static func date(ofFrame frame: Double) -> Date {
        Date(timeIntervalSinceReferenceDate: frame * frameInterval)
    }
}

extension EnvironmentValues {
    /// Whether the rain and the clouds hold still here, as under a sheet or
    /// a full-screen cover: a view stays on screen under one, and nothing
    /// tells it that it's out of sight.
    @Entry var isWeatherPaused = false
}

extension View {
    /// Holds the rain and the clouds in this view still while `isPaused`,
    /// on top of whatever holds them still from further up. A view that
    /// presents a sheet applies this before the sheet's modifier, so that it
    /// reaches the view itself and not what's in the sheet.
    func weatherPaused(_ isPaused: Bool) -> some View {
        transformEnvironment(\.isWeatherPaused) { $0 = $0 || isPaused }
    }
}
