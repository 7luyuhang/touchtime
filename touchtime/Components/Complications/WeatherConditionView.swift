//
//  WeatherConditionView.swift
//  touchtime
//
//  Created on 14/12/2025.
//

import SwiftUI
import WeatherKit

struct WeatherConditionView: View {
    let timeZone: TimeZone
    /// What the city's place is looked up by: `timeZone`'s identifier,
    /// unless the city is another one in that zone.
    let cityIdentifier: String
    let size: CGFloat
    let useMaterialBackground: Bool
    
    @EnvironmentObject private var weatherManager: WeatherManager
    @AppStorage("weatherConditionUseColoredIcon") private var weatherConditionUseColoredIcon = false
    
    init(timeZone: TimeZone = .current, size: CGFloat = 100, useMaterialBackground: Bool = false, cityIdentifier: String? = nil) {
        self.timeZone = timeZone
        self.cityIdentifier = cityIdentifier ?? timeZone.identifier
        self.size = size
        self.useMaterialBackground = useMaterialBackground
    }
    
    private var weatherCondition: WeatherCondition? {
        weatherManager.weatherData[cityIdentifier]?.condition
    }
    
    private var iconName: String {
        weatherCondition?.icon ?? "cloud.fill"
    }
    
    var body: some View {
        ZStack {
            // Background
            if useMaterialBackground {
                Circle()
                    .fill(.black.opacity(0.05))
                    .blendMode(.plusDarker)
            } else {
                Circle()
                    .fill(.clear)
                    .background(
                        Circle()
                            .fill(Color.black.opacity(0.10))
                            .glassEffect(.clear)
                    )
            }
            
            // Weather Condition Icon
            Group {
                if weatherConditionUseColoredIcon {
                    Image(systemName: iconName)
                        .font(.system(size: size * 0.375, weight: .regular))
                        .symbolRenderingMode(.multicolor)
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    Image(systemName: iconName)
                        .font(.system(size: size * 0.375, weight: .regular))
                        .foregroundStyle(.white)
                        .symbolRenderingMode(.hierarchical)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
        }
        .frame(width: size, height: size)
        .task {
            await weatherManager.getWeather(for: cityIdentifier)
        }
    }
}

#Preview {
    ZStack {
        Color.black
            .ignoresSafeArea()
        
        HStack(spacing: 40) {
            WeatherConditionView(
                timeZone: .current,
                size: 64
            )
            .environmentObject(WeatherManager.shared)
            
            AnalogClockView(
                date: Date(),
                size: 64,
                timeZone: .current
            )
        }
    }
}
