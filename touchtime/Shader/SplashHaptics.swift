//
//  SplashHaptics.swift
//  touchtime
//
//  What's felt as something falls onto the water of WaterSurface.swift.
//

import CoreHaptics

/// Not on the main actor: the engine can take longer to start than a frame.
actor SplashHaptics {
    /// Nil until there's something to be felt.
    private var engine: CHHapticEngine?

    /// Gets ready for a splash that's to come soon. That can take longer than
    /// something falls.
    func prepare() {
        _ = try? startEngine()
    }

    /// Has a splash be felt at `landing`, and waits for that. Cancelled until
    /// then, it isn't.
    func play(at landing: Date) async {
        do {
            guard let engine = try startEngine() else { return }
            let delay = landing.timeIntervalSinceNow
            // Rather not at all than long after it's seen
            guard delay > -0.1 else { return }
            let player = try engine.makePlayer(with: Self.pattern())
            try player.start(atTime: engine.currentTime + max(delay, 0))
            do {
                try await Task.sleep(for: .seconds(max(delay, 0)))
            } catch {
                try player.cancel()
            }
        } catch {
            // Then it's only seen
        }
    }

    /// Nil if nothing can be felt on this device.
    private func startEngine() throws -> CHHapticEngine? {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
        let engine = try engine ?? Self.makeEngine()
        self.engine = engine
        // Also if it ran before: it stops as the app leaves the foreground
        try engine.start()
        return engine
    }

    private static func makeEngine() throws -> CHHapticEngine {
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        // It saves power on its own while there's nothing to be felt
        engine.isAutoShutdownEnabled = true
        return engine
    }

    /// The water pushes back as something goes under, and lets go of it as that
    /// bobs back up, in step with `Afloat.pose`. It's as dull as can be, and
    /// swells rather than knocks: anything crisp would give the glass away.
    private static func pattern() throws -> CHHapticPattern {
        let water = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.9),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0),
            ],
            relativeTime: 0,
            duration: 0.45
        )
        let push = CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
                .init(relativeTime: 0, value: 0),
                .init(relativeTime: 0.04, value: 1),
                .init(relativeTime: 0.19, value: 0.45),
                .init(relativeTime: 0.45, value: 0),
            ],
            relativeTime: 0
        )
        return try CHHapticPattern(events: [water], parameterCurves: [push])
    }
}
