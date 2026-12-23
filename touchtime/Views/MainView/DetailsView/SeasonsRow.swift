//
//  SeasonsRow.swift
//  touchtime
//
//  Created on 22/12/2026.
//

import SwiftUI

/// All four seasons from the current one, as columns sharing one card across
/// the full row width, each with the date it starts over the one it ends.
struct SeasonsRow: View {
    let periods: [SeasonPeriod]
    let dateFormat: DetailsDateFormat

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(periods.enumerated()), id: \.element.season) { index, period in
                if index > 0 {
                    Divider()
                        .overlay(.white.opacity(0.10))
                        .blendMode(.plusLighter)
                        .padding(.vertical, 12)
                }

                VStack(spacing: 8) {
                    // Season name
                    Text(period.season.localizedName)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .lineLimit(1)

                    // Season icon
                    Image(systemName: period.season.symbolName)
                        .symbolRenderingMode(.monochrome)
                        .font(.title3)
                        .foregroundStyle(.primary)
                        .opacity(0.50)
                        .frame(height: 28)
                        .accessibilityHidden(true)

                    // Dates the season starts and ends
                    VStack(spacing: 2) {
                        Text(dateFormat.monthDay(period.start))
                            .foregroundStyle(.secondary)
                            .blendMode(.plusLighter)
                        Text(dateFormat.monthDay(period.end))
                    }
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
        .detailsSheetCardChrome()
    }
}
