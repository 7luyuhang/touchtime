//
//  RainFall.swift
//  touchtime
//
//  SwiftUI wrapper around the rainFall Metal shader.
//

import SwiftUI

private struct RainFallEffect: ViewModifier {
    let intensity: Float
    /// Relative drop size. 1.0 keeps the default size; smaller values (e.g. 0.6)
    /// produce smaller, denser drops.
    let dropScale: Float
    /// When non-nil, the shader is rendered as a single static frame at the
    /// given elapsed time instead of being driven by `TimelineView`. Used for
    /// `ImageRenderer` snapshots where animations don't run.
    let staticElapsed: Float?

    /// When the rain's time is counted from: when it started, put off by
    /// however long it has held still since.
    @State private var startDate = Date()
    /// The frame the rain holds still at, while it does.
    @State private var heldDate: Date?
    @State private var isVisible = false
    /// The shader's layer takes on a new size a moment after the view does,
    /// leaving part of it uncovered, so the effect steps aside while the size
    /// changes, as when the iPhone Duo's panes resize while it folds.
    @State private var isResizing = false
    @State private var resizeCount = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isWeatherPaused) private var isWeatherPaused

    func body(content: Content) -> some View {
        if intensity > 0 {
            if let staticElapsed {
                content
                    .visualEffect { view, proxy in
                        view.layerEffect(
                            ShaderLibrary.rainFall(
                                .float2(proxy.size),
                                .float(staticElapsed),
                                .float(intensity),
                                .float(dropScale)
                            ),
                            maxSampleOffset: CGSize(width: 30, height: 30)
                        )
                    }
            } else {
                // Only drive the per-frame shader while the view is on-screen, with
                // nothing up over it, and the app is in the foreground; otherwise
                // freeze it so we don't re-render the shader every frame for an
                // invisible/background view.
                let isShaderEnabled = !isResizing
                let isPaused = !isVisible || isWeatherPaused || scenePhase != .active || isResizing
                TimelineView(WeatherFrameSchedule(paused: isPaused)) { context in
                    let elapsed = Float((heldDate ?? context.date).timeIntervalSince(startDate))
                    content
                        .visualEffect { view, proxy in
                            view.layerEffect(
                                ShaderLibrary.rainFall(
                                    .float2(proxy.size),
                                    .float(elapsed),
                                    .float(intensity),
                                    .float(dropScale)
                                ),
                                maxSampleOffset: CGSize(width: 30, height: 30),
                                isEnabled: isShaderEnabled
                            )
                        }
                }
                // Frozen, the rain keeps to the frame it stopped at, as it can
                // still show past the edge of a sheet, and carries on from it
                .onChange(of: isPaused) { _, isPaused in
                    let frameDate = WeatherFrameSchedule.frameDate(at: .now)
                    if isPaused {
                        heldDate = frameDate
                    } else if let heldDate {
                        startDate += frameDate.timeIntervalSince(heldDate)
                        self.heldDate = nil
                    }
                }
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { oldSize, newSize in
                    guard oldSize != newSize else { return }
                    isResizing = true
                    resizeCount += 1
                }
                // Back on once the size has held still for a moment
                .task(id: resizeCount) {
                    guard isResizing else { return }
                    try? await Task.sleep(for: .milliseconds(600))
                    guard !Task.isCancelled else { return }
                    isResizing = false
                }
                .onAppear { isVisible = true }
                .onDisappear { isVisible = false }
            }
        } else {
            content
        }
    }
}

extension View {
    /// Applies an animated rain-on-glass effect on top of the view.
    /// Pass an `intensity` of 0 to disable. `dropScale` scales the drop size
    /// (1.0 = default, smaller = smaller drops). When `staticElapsed` is
    /// non-nil, the shader is rendered once at that elapsed time (for snapshots).
    func rainFallEffect(intensity: Float, dropScale: Float = 1.0, staticElapsed: Float? = nil) -> some View {
        modifier(RainFallEffect(intensity: intensity, dropScale: dropScale, staticElapsed: staticElapsed))
    }
}
