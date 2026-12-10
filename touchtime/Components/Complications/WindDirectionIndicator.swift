//
//  WindDirectionIndicator.swift
//  touchtime
//
//  Created on 28/02/2026.
//

import SwiftUI
import WeatherKit

struct WindDirectionIndicator: View {
    let timeZone: TimeZone
    /// What the city's place is looked up by: `timeZone`'s identifier,
    /// unless the city is another one in that zone.
    let cityIdentifier: String
    let size: CGFloat
    let useMaterialBackground: Bool
    private let previewWindFromDegrees: Double?
    @State private var displayedDirectionDegrees: Double

    @EnvironmentObject private var weatherManager: WeatherManager
    @Environment(\.complicationDrawsGlass) private var drawsGlass

    init(
        timeZone: TimeZone = .current,
        size: CGFloat = 100,
        useMaterialBackground: Bool = false,
        previewWindFromDegrees: Double? = nil,
        cityIdentifier: String? = nil
    ) {
        self.timeZone = timeZone
        self.cityIdentifier = cityIdentifier ?? timeZone.identifier
        self.size = size
        self.useMaterialBackground = useMaterialBackground
        self.previewWindFromDegrees = previewWindFromDegrees
        let initialDirectionDegrees = ((previewWindFromDegrees ?? 0) + 180).truncatingRemainder(dividingBy: 360)
        _displayedDirectionDegrees = State(initialValue: initialDirectionDegrees)
    }

    private var sourceDirectionDegrees: Double {
        previewWindFromDegrees ?? weatherManager.windDirectionDegrees(for: cityIdentifier) ?? 0
    }

    private var directionDegrees: Double {
        (sourceDirectionDegrees + 180).truncatingRemainder(dividingBy: 360)
    }

    var body: some View {
        ZStack {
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
                            .glassEffect(drawsGlass ? .clear : .identity)
                    )
            }

            Capsule()
                .fill(.white.opacity(0.10))
                .frame(width: size, height: 1)
                .blendMode(.plusLighter)

            Capsule()
                .fill(.white.opacity(0.10))
                .frame(width: 1, height: size)
                .blendMode(.plusLighter)

            GeometryReader { geometry in
                let baseSize = min(geometry.size.width, geometry.size.height)
                let lineWidth = max(2, baseSize * 0.03)
                let lineHeight = baseSize * 0.60
                let triangleSize = max(8, baseSize * 0.15)
                let endDotSize = baseSize * 0.125

                VStack(spacing: -triangleSize * 0.50) {
                    Image(systemName: "arrowtriangle.up.fill")
                        .font(.system(size: triangleSize * 1.50))
                        .foregroundStyle(.white)
                        .zIndex(1)

                    VStack(spacing: -lineWidth * 0.5) {
                        Capsule(style: .continuous)
                            .fill(.white)
                            .frame(width: lineWidth, height: lineHeight)

                        Circle()
                            .stroke(.white, lineWidth: max(1.5, lineWidth * 1.0))
                            .frame(width: endDotSize, height: endDotSize)
                    }
                }
                .padding(.bottom, size * 0.025) // Optical alignment
                .frame(width: geometry.size.width, height: geometry.size.height)
                .rotationEffect(.degrees(displayedDirectionDegrees), anchor: .center)
            }
            .scaleEffect(0.85)
        }
        .frame(width: size, height: size)
        .onAppear {
            displayedDirectionDegrees = directionDegrees
        }
        .onChange(of: directionDegrees) { _, newValue in
            withAnimation(.spring(duration: 0.5)) {
                displayedDirectionDegrees = shortestRotationTarget(from: displayedDirectionDegrees, to: newValue)
            }
        }
        .task {
            await weatherManager.getWeather(for: cityIdentifier)
        }
    }

    private func shortestRotationTarget(from current: Double, to target: Double) -> Double {
        let delta = ((target - current).truncatingRemainder(dividingBy: 360) + 540)
            .truncatingRemainder(dividingBy: 360) - 180
        return current + delta
    }

}

#Preview {
    ZStack {
        Color.black
            .ignoresSafeArea()

        WindDirectionIndicator(
            timeZone: .current,
            size: 64,
            previewWindFromDegrees: 180
        )
            .environmentObject(WeatherManager.shared)
    }
}
