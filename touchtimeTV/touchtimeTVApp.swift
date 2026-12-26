//
//  touchtimeTVApp.swift
//  touchtimeTV
//
//  Touch Time on Apple TV: Focus Time, and nothing else, on the whole screen.
//

import SwiftUI

@main
struct touchtimeTVApp: App {
    var body: some Scene {
        WindowGroup {
            FocusTimeTVView()
                .environmentObject(WeatherManager.shared)
                .preferredColorScheme(.dark)
        }
    }
}
