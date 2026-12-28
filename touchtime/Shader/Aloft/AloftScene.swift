//
//  AloftScene.swift
//  touchtime
//
//  The sky over the clouds, and the clouds from above, with the sea in the gaps between
//  them. On the way there it's laid over the water, and there's only as much of it as the
//  lens has come up to.
//

import SwiftUI
import WeatherKit

struct AloftScene: View {
    let climb: Climb
    let screen: CGSize
    let city: FocusTimeCity
    let date: Date
    /// What it's like under the clouds.
    let weatherCondition: WeatherCondition?

    var body: some View {
        // Large enough for the screen either way up, as the water is
        let side = max(screen.width, screen.height)
        let lights = AloftLights(over: city.cityIdentifier, at: date, in: weatherCondition)

        // Without a stack around it, the transition below would be the one of the whole scene,
        // and that fades in and out with Reduce Motion
        ZStack {
            AloftSurface(climb: climb, lights: lights, screen: screen)
                .frame(width: side, height: side)
                // Another one on another screen, as when the iPhone Duo opens
                .id(side)
                .transition(.identity)
        }
        .geometryGroup()
        .frame(width: screen.width, height: screen.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
