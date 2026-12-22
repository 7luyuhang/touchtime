//
//  DayPeriodLabel.swift
//  touchtime
//
//  Created on 22/12/2026.
//

import SwiftUI

/// AM or PM on the city's clock, for Additional Time. Nothing in the 24-hour
/// format, which tells morning from evening by itself.
/// Font and style modifiers applied by the caller propagate through the
/// environment, as with PulsingTimeText.
struct DayPeriodLabel: View {
    let date: Date
    let timeZone: TimeZone
    @AppStorage("use24HourFormat") private var use24HourFormat = false

    private var isMorning: Bool {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: date) < 12
    }

    var body: some View {
        if !use24HourFormat {
            Text(verbatim: isMorning ? "AM" : "PM")
                .fontDesign(.rounded)
                .contentTransition(.numericText())
        }
    }
}
