//
//  SeasonCard.swift
//  touchtime
//
//  Created on 21/12/2026.
//

import SwiftUI

/// The city's season, and the dates it starts and ends. Tap to show or hide
/// all four seasons.
struct SeasonCard: View {
    let period: SeasonPeriod
    let dateFormat: DetailsDateFormat
    @Binding var isExpanded: Bool
    /// Called as a tap shows all four seasons.
    var onExpand: () -> Void = {}

    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showAllSeasons") private var storedIsExpanded = false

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
                .fixedSize()

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                // At large text sizes the dates shrink, both alike, where
                // they'd cut the season's name short
                ViewThatFits(in: .horizontal) {
                    dates
                    dates.font(.subheadline)
                    dates.font(.footnote)
                    dates.font(.caption2)
                }

                // Chevron icon
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 14, height: 14)
                    .foregroundStyle(isExpanded ? .primary : .tertiary)
                    .blendMode(.plusLighter)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0), anchor: .center)
                    .accessibilityHidden(true)
            }
            .layoutPriority(1)
        }
        .lineLimit(1)
        .contentTransition(.numericText())
        .animation(.spring(), value: period.start)
        .detailsSheetCard()
        .contentShape(Rectangle())
        .onTapGesture {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            let newValue = !isExpanded
            withAnimation(.snappy(duration: 0.50)) { // seasons animation
                isExpanded = newValue
            }
            storedIsExpanded = newValue
            if newValue {
                onExpand()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var dates: some View {
        HStack(spacing: 8) {
            Text(dateFormat.monthDay(period.start))
            Image(systemName: "arrow.right")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary)
            Text(dateFormat.monthDay(period.end))
        }
        .monospacedDigit()
    }
}
