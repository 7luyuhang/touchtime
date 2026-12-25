//
//  FocusTimeOnboardingSheet.swift
//  touchtime
//
//  Comes up over Home once, as the app is opened, and says what Focus Time is
//  for, under a paper boat on its water. That's seen from nearer by than in
//  Focus Time, without the sky and the time over it, but mirrors the same sky.
//

import SwiftUI
import WeatherKit

struct FocusTimeOnboardingSheet: View {
    /// The city Focus Time opens with.
    let city: FocusTimeCity
    /// The cities in the list, for its menu to change to.
    let worldClocks: [WorldClock]

    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("showWeather") private var showWeather = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Whether the sheet has come up. The boat falls onto the water only then.
    @State private var hasComeUp = false
    /// Whether Focus Time is open, over the sheet, and whether it has come in all
    /// the way.
    @State private var showsFocusTime = false
    @State private var isCovered = false

    /// The water there would be on a screen that large. The sheet shows what's
    /// around the boat, from well below the horizon.
    private static let pane = CGSize(width: 700, height: 500)
    /// How far the water goes on behind the text.
    private static let waterBehindText: CGFloat = 28
    /// Fades the water out under the boat, into the sheet. A linear ramp would
    /// show where it starts and ends.
    private static let fadeStops: [Gradient.Stop] = (0...8).map { step in
        let progress = Double(step) / 8
        return .init(color: .black.opacity(1 - progress * progress * (3 - 2 * progress)), location: 0.62 + 0.38 * progress)
    }

    var body: some View {
        ZStack {
            // Nothing to draw any more under Focus Time
            if !isCovered {
                sheet
            }
        }
        .presentationDetents([.medium])
        // Only its buttons close it, not a swipe down or a tap next to it
        .interactiveDismissDisabled()
        // Closing it closes the sheet as well. Were that closed first, Home
        // would show for most of a second before Focus Time: nothing comes up
        // until a sheet is all the way down
        .fullScreenCover(isPresented: Binding(
            get: { showsFocusTime },
            set: { if !$0 { dismiss() } }
        )) {
            FocusTimeView(city: city, worldClocks: worldClocks)
                .background {
                    ScreenArrival {} completion: {
                        isCovered = true
                    }
                }
        }
        .background {
            ScreenArrival {
                hasComeUp = true
            }
        }
        .background {
            SheetHider(isHidden: isCovered)
        }
    }

    private var sheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Color.clear
                    // With the boat in the middle, the water ends that far down
                    .frame(maxHeight: 0.6 * Self.pane.height)
                    .overlay {
                        water
                            .offset(y: -0.2 * Self.pane.height)
                    }
                    .mask {
                        LinearGradient(stops: Self.fadeStops, startPoint: .top, endPoint: .bottom)
                    }
                    .padding(.bottom, -Self.waterBehindText)
                    .layoutPriority(1)

                VStack(spacing: 6) {
                    Text("Focus on time itself")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)

                    Text("No tasks, no timer. Just a calm place to watch time pass.")
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)

                Spacer(minLength: 36)

                continueButton
                    .padding([.horizontal, .bottom], 32)
            }
            .ignoresSafeArea()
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
            }
        }
        // Any larger, and half a small iPhone would have no room for the boat
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .preferredColorScheme(.dark)
    }

    private var continueButton: some View {
        Button {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            showsFocusTime = true
        } label: {
            Text("Continue")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: 400, minHeight: 52)
                .contentShape(Capsule())
                .glassEffect(.regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var water: some View {
        TimelineView(.everyMinute) { context in
            FocusTimeWater(
                city: city,
                date: context.date,
                weatherCondition: showWeather ? weatherManager.weatherData[city.cityIdentifier]?.condition : nil,
                pane: Self.pane,
                // With Reduce Motion it doesn't fall, and is there from the start
                item: hasComeUp || reduceMotion ? .paperBoat : nil,
                isCloseUp: true
            )
        }
        // Only to be looked at: a finger could take the boat up, and put it down
        // off the middle
        .allowsHitTesting(false)
    }
}

/// Takes the sheet it's in out of sight, with its glass and the shade over what's
/// behind it. Both would be seen going as Focus Time closes, and neither goes by
/// what's in the sheet: `presentationBackground` only counts as that comes up.
private struct SheetHider: UIViewControllerRepresentable {
    let isHidden: Bool

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        // Only in the sheet by then. Before, asking would make a presentation
        // controller for this one
        guard isHidden else { return }
        controller.sheetPresentationController?.containerView?.isHidden = true
    }
}
