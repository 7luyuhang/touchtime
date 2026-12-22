//
//  SeasonCard.swift
//  touchtime
//
//  Created on 21/12/2026.
//

import SwiftUI

/// The city's season, and the dates it starts and ends.
struct SeasonCard: View {
    let period: SeasonPeriod
    let dateFormat: DetailsDateFormat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: period.season.symbolName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)
                .frame(width: 24)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)

            Text(period.season.localizedName)
                .font(.headline)
                .foregroundStyle(.secondary)
                .blendMode(.plusLighter)

            Spacer()

            HStack(spacing: 8) {
                Text(dateFormat.monthDay(period.start))
                Image(systemName: "arrow.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(dateFormat.monthDay(period.end))
            }
            .monospacedDigit()
            .layoutPriority(1)
        }
        .lineLimit(1)
        .contentTransition(.numericText())
        .animation(.spring(), value: period.start)
        .detailsSheetCard()
        .accessibilityElement(children: .combine)
    }
}
