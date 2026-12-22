//
//  AboutView.swift
//  touchtime
//
//  Created on 28/12/2025.
//

import SwiftUI
import SafariServices
import StoreKit

struct AboutView: View {
    @Binding var worldClocks: [WorldClock]
    @ObservedObject var weatherManager: WeatherManager
    @State private var showOnboarding = false
    @State private var showLifetimeStore = false
    @State private var hasCollections = false
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    @AppStorage("showLocalTime") private var showLocalTime = true
    @State private var rippleCounter: Int = 0
    @State private var rippleOrigin: CGPoint = .init(x: 50, y: 50)
    @State private var safariURL: URL?
    
    // UserDefaults key for storing world clocks
    private let worldClocksKey = "savedWorldClocks"
    
    // The language the app is showing; picking another switches the whole app over
    private var language: Binding<AppLanguage> {
        Binding {
            AppLanguage.current
        } set: { newLanguage in
            AppLanguage.current = newLanguage
        }
    }
    
    var body: some View {
        List {
            VStack(spacing: 16) {
                if hasLifetimeAccess {
                    AppIconEmblem()
                        .chromaticOrbit(rim: AppIconEmblem.plate)
                        .accessibilityElement()
                        .accessibilityLabel(Text("Lifetime"))
                } else {
                    Image("TouchTimeAppIcon")
                        .resizable()
                        .scaledToFit()
                        .glassEffect(.clear, in:
                                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                        )
                        .frame(width: 100, height: 100)
                        .modifier(RippleEffect(at: rippleOrigin, trigger: rippleCounter))
                        .modifier(PushEffect(trigger: rippleCounter))
                        .onPressingChanged { point in
                            if let point {
                                rippleOrigin = point
                                rippleCounter += 1
                                if hapticEnabled {
                                    let impactFeedback = UIImpactFeedbackGenerator(style: .soft)
                                    impactFeedback.prepare()
                                    impactFeedback.impactOccurred()
                                }
                            }
                        }
                }

                VStack(spacing: 4) {
                    Text("Touch Time")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text(getVersionString())
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowBackground(Color.clear)

            // Lifetime
            if hasLifetimeAccess {
                Section {
                    Button(action: {
                        if hapticEnabled {
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        }
                        showLifetimeStore = true
                    }) {
                        HStack(spacing: 12) {
                            SystemIconImage(systemName: "heart.fill", topColor: .gray, bottomColor: .gray, style: .plain)
                            Text("Lifetime")

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }

            // Local Time
            Section(footer: Text("System time shows at the top of the list with ambient background.")) {
                // 24 Hours Format
                TouchTimeToggle(isOn: $use24HourFormat) {
                    HStack(spacing: 12) {
                        SystemIconImage(systemName: "24.circle.fill", topColor: .gray, bottomColor: .gray, style: .plain)
                        Text("24-Hour Format")
                    }
                }

                TouchTimeToggle(isOn: $showLocalTime) {
                    HStack(spacing: 12) {
                        SystemIconImage(systemName: "location.circle.fill", topColor: .gray, bottomColor: .gray, style: .plain)
                        Text("System Time")
                    }
                }
            }

            Section {
                // Language
                Picker(selection: language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(verbatim: language.name)
                            .tag(language)
                    }
                } label: {
                    HStack(spacing: 12) {
                        SystemIconImage(systemName: "character", topColor: .gray, bottomColor: .gray, style: .plain)
                        Text("Language")
                    }
                }
                .pickerStyle(.menu)
                .tint(.secondary)

                TouchTimeToggle(isOn: $hapticEnabled) {
                    HStack(spacing: 12) {
                        SystemIconImage(systemName: "water.waves", topColor: .gray, bottomColor: .gray, style: .plain)
                        Text("Haptics")
                    }
                }
                
                // Onboarding
                Button(action: {
                    showOnboarding = true
                }) {
                    HStack(spacing: 12) {
                        SystemIconImage(systemName: "sparkle", topColor: .gray, bottomColor: .gray, style: .plain)
                        Text("Show Onboarding")
                    }
                }
                .foregroundStyle(.primary)
            }

            ResetSection(
                title: "Reset Cities",
                message: hasCollections
                    ? "This will reset all cities to the default list, clear any custom city names, and remove other cities from your collections."
                    : "This will reset all cities to the default list and clear any custom city names.",
                onReset: resetCities
            )

            if hasCollections {
                ResetSection(
                    title: "Reset Collections",
                    message: "This will delete all your collections. Your cities and countdowns won't be affected.",
                    onReset: resetCollections,
                    onFinish: { hasCollections = false }
                )
            }

            if !hasLifetimeAccess {
                // Redeem Code
                Section {
                    Button(action: {
                        if hapticEnabled {
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        }
                        Task { @MainActor in
                            guard let windowScene = activeWindowScene else {
                                print("Unable to find active window scene for offer code redemption.")
                                return
                            }

                            do {
                                try await AppStore.presentOfferCodeRedeemSheet(in: windowScene)
                            } catch {
                                print("Failed to present offer code redemption sheet: \(error)")
                            }
                        }
                    }) {
                        HStack(spacing: 12) {
                            SystemIconImage(systemName: "infinity", topColor: .gray, bottomColor: .gray, style: .plain)
                            Text("Redeem Code")
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
            
            // Acknowledgements Section
            Section {
                Button {
                    safariURL = URL(string: "https://developer.apple.com/documentation/weatherkit/")
                } label: {
                    Text("WeatherKit")
                }
                .foregroundStyle(.primary)

                Button {
                    safariURL = URL(string: "https://harshil.net/blog/swiftui-rotationeffect-is-kinda-funky")
                } label: {
                    Text("Adventures in Orienting Views")
                }
                .foregroundStyle(.primary)

                Button {
                    safariURL = URL(string: "https://svs.gsfc.nasa.gov/5587/")
                } label: {
                    Text("Moon Phase Images")
                }
                .foregroundStyle(.primary)
            } header: {
                Text("Open Source Library")
            } footer: {
                Text("Thanks for these kind human beings.")
            }

            // Terms / Privacy / Copyright Section
            Section {
                Button {
                    safariURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
                } label: {
                    HStack {
                        Text("Terms of Use")
                    }
                }
                .foregroundStyle(.primary)

                Button {
                    safariURL = URL(string: "https://www.handstime.app/privacy")
                } label: {
                    HStack {
                        Text("Privacy Policy")
                    }
                }
                .foregroundStyle(.primary)

                // App Info Section
                Text(String(format: String(localized: "Copyright © %d Negative Time Limited. \nAll rights reserved."), Calendar.current.component(.year, from: Date())))
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
            }
            
//            Section {
//                // Version
//                HStack {
//                    Text("Version")
//                    Spacer()
//                    Text(getVersionString())
//                        .foregroundColor(.secondary)
//                }
//            }
        }
        .scrollIndicators(.hidden)
        // A string, not a key: the bar only retitles for a new one when
        // the language changes here
        .navigationTitle(String(localized: "About"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            hasCollections = !CollectionsStore.load().isEmpty
        }
        
        // Onboarding
        .sheet(item: $safariURL) { url in
            SafariView(url: url)
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            NavigationStack {
                OnboardingView(hasCompletedOnboarding: Binding(
                    get: { !showOnboarding },
                    set: { newValue in
                        if newValue {
                            showOnboarding = false
                        }
                    }
                ), weatherManager: weatherManager, isReviewing: true)
            }
        }
        .fullScreenCover(isPresented: $showLifetimeStore) {
            NavigationStack {
                LifetimeStoreView(dismissesWhenUnlocked: false)
            }
        }
    }
    
    // Get version and build number string
    func getVersionString() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }

    @MainActor
    var activeWindowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }

        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }
    
    // Reset to default clocks, under their own names
    func resetCities() {
        // Set to default clocks
        worldClocks = WorldClockData.defaultClocks
        
        // Save to UserDefaults
        if let encoded = try? JSONEncoder().encode(worldClocks) {
            UserDefaults.standard.set(encoded, forKey: worldClocksKey)
        }
        
        // Collections keep their own copies of the cities
        CollectionsStore.matchCities(to: worldClocks)
        
        // Clear hourly notification city selection (old ids no longer exist)
        UserDefaults.standard.removeObject(forKey: HourlyNotificationManager.selectedCityIdsKey)
        HourlyNotificationManager.shared.reschedule()
        
        // Post notification to reset scroll time
        NotificationCenter.default.post(name: NSNotification.Name("ResetScrollTime"), object: nil)
    }
    
    // Delete all collections, leaving their cities and countdowns
    func resetCollections() {
        // Clear all collections
        UserDefaults.standard.removeObject(forKey: CollectionsStore.collectionsKey)
        
        // Clear selected collection
        UserDefaults.standard.removeObject(forKey: "selectedCollectionId")
    }
}

// MARK: - Reset Section

/// A section with a single reset. Its footer says what the reset does, and so
/// does the alert that comes before it; the row then says it's done for a
/// moment.
private struct ResetSection: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let onReset: () -> Void
    /// Takes the section away once the row has said it's done, for when
    /// nothing's left to reset; without it, the row goes back to its title.
    var onFinish: (() -> Void)?
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @State private var showConfirmation = false
    @State private var didReset = false
    
    var body: some View {
        Section {
            Button(action: {
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                }
                showConfirmation = true
            }) {
                HStack(spacing: 12) {
                    // Same metrics as SystemIconImage's plain style, but
                    // red.gradient instead of its two-color LinearGradient
                    Image(systemName: "arrowshape.backward.fill")
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 22))
                        .fontWeight(.semibold)
                        .foregroundStyle(
                            Color.red.gradient
                                .shadow(.inner(color: .white.opacity(0.50), radius: 0, x: 0, y: 0.50))
                        )
                        .frame(width: 28, height: 28)
                    Text(didReset ? "Reset Successfully" : title)
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(.primary)
            .disabled(didReset)
            .alert(title, isPresented: $showConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    reset()
                }
            } message: {
                Text(message)
            }
        } footer: {
            Text(message)
        }
    }
    
    private func reset() {
        onReset()
        
        // Provide haptic feedback if enabled
        if hapticEnabled {
            let impactFeedback = UINotificationFeedbackGenerator()
            impactFeedback.prepare()
            impactFeedback.notificationOccurred(.success)
        }
        
        // Show success feedback, then revert after a short delay
        withAnimation {
            didReset = true
        }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation {
                if let onFinish {
                    onFinish()
                } else {
                    didReset = false
                }
            }
        }
    }
}

// MARK: - Safari View
struct SafariView: UIViewControllerRepresentable {
    let url: URL
    
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        let safariVC = SFSafariViewController(url: url, configuration: config)
        return safariVC
    }
    
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

#Preview {
    AboutView(
        worldClocks: .constant([]),
        weatherManager: WeatherManager.shared
    )
}
