//
//  EdgeChromaticSwipeEffect.swift
//  touchtime
//
//  Created on 01/04/2026.
//

import SwiftUI

struct EdgeChromaticSwipeEffect: ViewModifier {
    /// The middle of the pager, in global coordinates: a paged `TabView`
    /// hosts its pages apart from itself, out of reach of any coordinate
    /// space named around it.
    let viewportMidX: CGFloat
    let blurStrength: CGFloat
    let edgeThreshold: CGFloat
    let maxSampleOffset: CGFloat
    let minScaleAtEdge: CGFloat

    nonisolated private static func normalizedDistanceToCenter(
        for proxy: GeometryProxy,
        viewportMidX: CGFloat
    ) -> CGFloat {
        let distanceToCenter = abs(proxy.frame(in: .global).midX - viewportMidX)
        return min(distanceToCenter / max(proxy.size.width, 1), 1)
    }

    nonisolated private static func edgeChromaticProgress(
        normalizedDistance: CGFloat,
        edgeThreshold: CGFloat
    ) -> CGFloat {
        min(max((normalizedDistance - edgeThreshold) / max(1 - edgeThreshold, 0.001), 0), 1)
    }

    nonisolated private static func edgeDirection(
        for proxy: GeometryProxy,
        viewportMidX: CGFloat
    ) -> CGFloat {
        proxy.frame(in: .global).midX >= viewportMidX ? 1 : -1
    }

    nonisolated private static func scaleFactor(
        normalizedDistance: CGFloat,
        minScaleAtEdge: CGFloat
    ) -> CGFloat {
        let clampedMinScale = min(max(minScaleAtEdge, 0.5), 1.0)
        return 1.0 - normalizedDistance * (1.0 - clampedMinScale)
    }

    func body(content: Content) -> some View {
        content.visualEffect { content, proxy in
            let normalizedDistance = Self.normalizedDistanceToCenter(
                for: proxy,
                viewportMidX: viewportMidX
            )
            let chromaticProgress = Self.edgeChromaticProgress(
                normalizedDistance: normalizedDistance,
                edgeThreshold: edgeThreshold
            )
            let chromaticDirection = Self.edgeDirection(
                for: proxy,
                viewportMidX: viewportMidX
            )
            let edgeShader = ShaderLibrary.EdgeRGBSplit(
                .float2(proxy.size),
                .float(chromaticProgress),
                .float(chromaticDirection)
            )
            let scale = Self.scaleFactor(
                normalizedDistance: normalizedDistance,
                minScaleAtEdge: minScaleAtEdge
            )

            return content
                .layerEffect(
                    edgeShader,
                    maxSampleOffset: CGSize(width: maxSampleOffset, height: 0),
                    isEnabled: chromaticProgress > 0.001
                )
                .blur(radius: normalizedDistance * blurStrength)
                .scaleEffect(scale)
        }
        .compositingGroup()
        .blendMode(.plusLighter)
    }
}

extension View {
    func edgeChromaticSwipeEffect(
        viewportMidX: CGFloat,
        blurStrength: CGFloat = 5.0,
        edgeThreshold: CGFloat = 0.28,
        maxSampleOffset: CGFloat = 12.0,
        minScaleAtEdge: CGFloat = 0.90
    ) -> some View {
        modifier(
            EdgeChromaticSwipeEffect(
                viewportMidX: viewportMidX,
                blurStrength: blurStrength,
                edgeThreshold: edgeThreshold,
                maxSampleOffset: maxSampleOffset,
                minScaleAtEdge: minScaleAtEdge
            )
        )
    }
}
