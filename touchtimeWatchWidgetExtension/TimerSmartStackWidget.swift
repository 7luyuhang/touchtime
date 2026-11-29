//
//  TimerSmartStackWidget.swift
//  touchtimeWatchWidgetExtension
//
//  The running timer in the Smart Stack, as the system Timer shows its own:
//  a relevance widget the watch brings to the top of the stack while the
//  timer counts down, is paused, or has just run down, with the time it was
//  set to, the time left ticking by itself, and a ring of it that pauses and
//  resumes the timer.
//

import AppIntents
import RelevanceKit
import SwiftUI
import WidgetKit

// MARK: - Intents

/// The widget has nothing to set; a relevance widget still needs an intent.
struct TimerSmartStackIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Timer"
    static let isDiscoverable = false
}

/// The ring's button: pauses the timer while it counts down, resumes it
/// while paused, and dismisses it once it has run down, as the app's
/// buttons do.
struct ToggleTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause or Resume Timer"
    static let isDiscoverable = false

    /// On the main actor, where the run's storage and notification are, as
    /// they are in the app.
    @MainActor
    func perform() async throws -> some IntentResult {
        let run = WatchTimerRun.saved?.toggled(at: .now)
        WatchTimerRun.save(run)
        await WatchTimerNotification.replace(with: run, requestingAuthorization: false)
        return .result()
    }
}

// MARK: - Relevance

struct TimerSmartStackEntry: RelevanceEntry {
    /// Nil once the timer is neither running nor paused.
    let run: WatchTimerRun?
    /// The card's size, which the ring's and the digits' go by.
    let cardSize: CGSize
}

struct TimerSmartStackProvider: RelevanceEntriesProvider {
    /// While paused, the timer stays in the stack for this long, as there's
    /// no end to go by.
    private static let pausedRelevance: TimeInterval = 60 * 60

    /// From now until the run's end, and the while it stays done after; or
    /// for a while when paused; or never.
    func relevance() async -> WidgetRelevance<TimerSmartStackIntent> {
        guard let run = WatchTimerRun.saved else { return WidgetRelevance([]) }
        let now = Date.now
        let end = run.endDate.map { $0.addingTimeInterval(WatchTimerRun.doneDuration) }
            ?? now.addingTimeInterval(Self.pausedRelevance)
        guard end > now else { return WidgetRelevance([]) }
        return WidgetRelevance([
            WidgetRelevanceAttribute(
                configuration: TimerSmartStackIntent(),
                context: .date(interval: DateInterval(start: now, end: end), kind: .default)
            )
        ])
    }

    func entry(configuration: TimerSmartStackIntent, context: Context) async throws -> TimerSmartStackEntry {
        TimerSmartStackEntry(run: WatchTimerRun.saved, cardSize: context.displaySize)
    }

    func placeholder(context: Context) -> TimerSmartStackEntry {
        TimerSmartStackEntry(
            run: WatchTimerRun(duration: 5 * 60, endDate: .now.addingTimeInterval(3 * 60), pausedRemaining: 0),
            cardSize: context.displaySize
        )
    }
}

// MARK: - View

/// Laid out as the City Time and Countdown cards: the time it was set to
/// above, at the same insets, and the time left below in their digits,
/// with the ring beside both, as on the system Timer's card.
struct TimerSmartStackView: View {
    let entry: TimerSmartStackEntry

    @Environment(\.fontResolutionContext) private var fontResolutionContext

    /// As big as a city's time in the City Time widget.
    private static let digitsSize: CGFloat = 36
    /// The widest the time left gets, its digits all as wide.
    private static let widestDigits = "00:00"
    /// The ring's size as a share of the card's height: 53 points across on
    /// the 81-point card of a 49mm watch, as the system Timer's, and smaller
    /// on smaller cards.
    private static let ringDiameterShare: CGFloat = 53 / 81
    /// A 49mm watch's card, for when the widget isn't told its size.
    private static let defaultCardSize = CGSize(width: 191, height: 81)
    private static let horizontalPadding: CGFloat = 12
    private static let ringSpacing: CGFloat = 8

    var body: some View {
        let cardWidth = entry.cardSize.width > 0 ? entry.cardSize.width : Self.defaultCardSize.width
        let cardHeight = entry.cardSize.height > 0 ? entry.cardSize.height : Self.defaultCardSize.height
        let ringDiameter = cardHeight * Self.ringDiameterShare

        HStack(spacing: Self.ringSpacing) {
            VStack(alignment: .leading, spacing: 2) {
                // In the size and weight of the city's or the countdown's
                // name on those cards, unshrunk, which leaves the symbol in
                // line with it, and rounded as the time left below is
                Label(durationText, systemImage: "timer")
                    .labelStyle(TimerSmartStackLabelStyle())
                    .fontWeight(.semibold)
                    .fontDesign(.rounded)
                    .foregroundStyle(.orange)
                    .lineLimit(1)

                remainingDigits
                    .font(digitsFont(fitting: cardWidth - 2 * Self.horizontalPadding - Self.ringSpacing - ringDiameter))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // As the City Time and Countdown cards
            .padding(.top, 7)
            .padding(.bottom, 2)

            Button(intent: ToggleTimerIntent()) {
                TimerSmartStackRing(run: entry.run, diameter: ringDiameter)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            // A double tap pauses and resumes it, as the system Timer's
            .handGestureShortcut(.primaryAction)
            .accessibilityLabel(entry.run?.isPaused == true ? Text("Resume") : Text("Pause"))
        }
        .padding(.horizontal, Self.horizontalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            // Glass in the card's shape, rather than a color
            ContainerRelativeShape()
                .fill(.clear)
                .glassEffect(.regular, in: .containerRelative)
        }
    }

    /// The time the timer was set to: "20:15" for minutes and seconds, or
    /// "20 mins" or "45 secs" for whole minutes or seconds alone.
    private var durationText: String {
        guard let duration = entry.run?.duration else { return String(localized: "Timer") }
        let minutes = duration / 60
        let seconds = duration % 60
        if minutes > 0, seconds > 0 {
            return Duration.seconds(duration).formatted(.time(pattern: .minuteSecond))
        }
        return minutes > 0 ? String(localized: "\(minutes) mins") : String(localized: "\(seconds) secs")
    }

    /// The time left, laid out as wide as the widest it gets rather than as
    /// it is, as on the iPhone's Live Activity: the widget lays counting
    /// digits out wider than it draws them, which pushed the ring aside
    /// while the timer ran and let it back once paused.
    private var remainingDigits: some View {
        Text(verbatim: Self.widestDigits)
            .hidden()
            .overlay(alignment: .leading) {
                remainingText
            }
            .lineLimit(1)
    }

    /// As big as a city's time in the City Time widget, or smaller when the
    /// widest time left wouldn't fit beside the ring at that size, as the
    /// widget won't shrink counting digits to fit.
    private func digitsFont(fitting width: CGFloat) -> Font {
        let font = Font.system(size: Self.digitsSize, design: .rounded).monospacedDigit()
        let widest = font.resolve(in: fontResolutionContext).metrics(of: Self.widestDigits).width
        guard widest > width, width > 0 else { return font }
        return .system(size: (Self.digitsSize * width / widest).rounded(.down), design: .rounded).monospacedDigit()
    }

    @ViewBuilder
    private var remainingText: some View {
        if let run = entry.run, let start = run.startDate, let end = run.endDate {
            // Counts down by itself, and stops at 0:00 at the end
            Text(timerInterval: start...end, countsDown: true)
        } else {
            let remaining = entry.run.map { Int($0.pausedRemaining.rounded(.up)) } ?? 0
            Text(Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond)))
        }
    }
}

/// The symbol a word space from the time the timer was set to, rather than
/// as far as the system's label keeps it, and in line with it.
private struct TimerSmartStackLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

/// What's left of the time the timer was set to, emptying from 12 o'clock
/// as it counts down, round the pause symbol while it runs, or the play one
/// while paused, as on the system Timer's card.
struct TimerSmartStackRing: View {
    let run: WatchTimerRun?
    let diameter: CGFloat

    /// The system's circular progress view draws its ring at most this
    /// big, 5 points thick, however much room it has. Scaled from there to
    /// the system Timer's, it keeps the same thickness for its size.
    private static let systemRingDiameter: CGFloat = 50
    private static let systemRingWidth: CGFloat = 5
    /// With the trace of the system ring's own track that the mask leaves,
    /// as bright as that track.
    private static let trackOpacity: Double = 0.25

    var body: some View {
        ZStack {
            ZStack {
                Circle()
                    .strokeBorder(Color.orange.opacity(Self.trackOpacity), lineWidth: Self.systemRingWidth)

                // Orange where the system ring is, rather than the ring
                // itself, which casts a shadow from its end onto its track,
                // or onto its start when nearly full. A mask goes by how
                // solid the ring is, not how dark, so the shadow on the ring
                // leaves no mark; and masking twice all but drops what's
                // faint, its track and the shadow on that.
                Color.orange
                    .mask { systemRing }
                    .mask { systemRing }
            }
            .frame(width: Self.systemRingDiameter, height: Self.systemRingDiameter)
            .scaleEffect(diameter / Self.systemRingDiameter)

            Group {
                if run?.isPaused == true {
                    Image(systemName: "play.fill")
                } else {
                    Image(systemName: "pause.fill")
                }
            }
            .font(.system(size: 20, weight: .semibold))
        }
        .frame(width: diameter, height: diameter)
        .foregroundStyle(.orange)
    }

    /// The system's ring of the time left, counting down by itself while
    /// the timer runs, or as it was left while paused.
    private var systemRing: some View {
        Group {
            if let run, let start = run.startDate, let end = run.endDate {
                ProgressView(timerInterval: start...end, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                let fraction = run.map { $0.pausedRemaining / Double(max($0.duration, 1)) } ?? 0
                ProgressView(value: min(max(fraction, 0), 1))
            }
        }
        .progressViewStyle(.circular)
        .tint(.white)
    }
}

// MARK: - Widget

struct TimerSmartStackWidget: Widget {
    var body: some WidgetConfiguration {
        RelevanceConfiguration(
            kind: WatchTimerRun.widgetKind,
            provider: TimerSmartStackProvider()
        ) { entry in
            TimerSmartStackView(entry: entry)
        }
        .configurationDisplayName("Timer")
        .description("Shows the running timer in the Smart Stack.")
        .contentMarginsDisabled()
    }
}
