//
//  AnalogClockCameraViews.swift
//  touchtime
//
//  Extracted from AnalogClockFullView.swift for camera UI organization.
//

import SwiftUI
import UIKit

struct AnalogClockCameraBackgroundLayer: View {
    let isCameraBackgroundEnabled: Bool
    let staticCameraFrame: UIImage?
    let cameraSessionController: CameraSessionController
    let cameraSaturation: Double
    let cameraContrast: Double
    let isBlurFilterEnabled: Bool
    let showSkyDot: Bool
    let skyGradient: SkyColorGradient
    /// When non-nil, clouds drift over the top of the sky whenever its
    /// weather is cloudy, down to here, in global coordinates, thinning out
    /// toward it.
    let cloudsBottom: CGFloat?
    /// The selected city's name, which tells its clouds from another city's.
    let cloudVariation: String
    let selectedTimeZoneIdentifier: String
    let timeOffset: TimeInterval

    /// The sky is drawn this translucent.
    private static let skyOpacity = 0.65

    private var starsMotion: StarsView.Motion {
        StarsView.Motion(timeOffset: timeOffset, timeZoneIdentifier: selectedTimeZoneIdentifier)
    }

    var body: some View {
        ZStack {
            // Stays mounted while off, and under the captured frame, so the
            // session starts with its preview attached instead of
            // reconfiguring for it once running
            CameraBackgroundView(controller: cameraSessionController)
                .overlay {
                    if let staticFrame = staticCameraFrame {
                        Image(uiImage: staticFrame)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
                .saturation(cameraSaturation)
                .contrast(cameraContrast)
                .ignoresSafeArea()
                .opacity(isCameraBackgroundEnabled ? 1 : 0)

            if !isCameraBackgroundEnabled {
                if showSkyDot {
                    ZStack {
                        skyGradient.linearGradient()
                            .ignoresSafeArea()
                            .opacity(Self.skyOpacity)
                            .animation(.spring(), value: selectedTimeZoneIdentifier)

                        // Stars overlay for nighttime. Kept in place while hidden so
                        // the stars keep turning as they fade in and out.
                        StarsView(starCount: 150, motion: starsMotion)
                            .ignoresSafeArea()
                            .animation(.spring()) { $0.opacity(skyGradient.starOpacity) }
                            .blendMode(.plusLighter)
                            .allowsHitTesting(false)

                        // Clouds for cloudy weather, over the stars they hide.
                        // Kept in place under a clear sky too, so that they
                        // gather and clear as the weather changes.
                        if let cloudsBottom {
                            let cloudCover = skyGradient.weatherCondition?.cloudCover ?? 0
                            SkyCloudsView(
                                gradient: skyGradient,
                                skyOpacity: Self.skyOpacity,
                                variation: cloudVariation,
                                // Sized like the details', so a city's clouds
                                // are the same here as over its details
                                scale: SunriseSunsetSheet.cloudScale,
                                bottom: cloudsBottom
                            )
                            .animation(.easeInOut(duration: 1.0), value: cloudCover)
                            .ignoresSafeArea()
                        }
                    }
                } else {
                    Color(UIColor.systemBackground)
                        .ignoresSafeArea()
                }
            }
        }
        .overlay {
            if isCameraBackgroundEnabled && isBlurFilterEnabled {
                Rectangle()
                    .fill(CameraPreviewFilter.blurMaterial)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(), value: showSkyDot)
        .animation(.spring(), value: isCameraBackgroundEnabled)
    }
}

private extension View {
    /// Lifts a camera control clear of Slide to Adjust, for the Clock tab,
    /// which lays the controls over the top of it. Elsewhere `isLifted` is
    /// off, and the control stays where it's put.
    func liftedAboveSlideToAdjust(_ isLifted: Bool) -> some View {
        padding(.bottom, isLifted ? 12 : 0)
            .offset(y: isLifted ? -73 : 0)
    }

    /// How the camera's controls come and go.
    func cameraControlTransition() -> some View {
        transition(.blurReplace().combined(with: .opacity).combined(with: .scale(0.95)))
    }
}

struct AnalogClockCameraCaptureButton: View {
    let isVisible: Bool
    /// The Camera Control or a volume button is held down
    let isHardwareButtonPressed: Bool
    /// Off where the button isn't laid over Slide to Adjust
    var isLiftedAboveSlideToAdjust = true
    let action: () -> Void

    var body: some View {
        Group {
            if isVisible {
                Button(action: action) {
                    ZStack {
                        Circle()
                            .strokeBorder(.white, lineWidth: 2.5)
                        Circle()
                            .fill(.white)
                            .padding(5)
                    }
                    .frame(width: 52, height: 52)
                    .scaleEffect(isHardwareButtonPressed ? 0.9 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isHardwareButtonPressed)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .padding(.trailing, 20)
                .liftedAboveSlideToAdjust(isLiftedAboveSlideToAdjust)
                .cameraControlTransition()
            }
        }
    }
}

struct AnalogClockCameraCloseButton: View {
    let isVisible: Bool
    /// Off where the button isn't laid over Slide to Adjust
    var isLiftedAboveSlideToAdjust = true
    let action: () -> Void

    var body: some View {
        Group {
            if isVisible {
                Button(action: action) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                .frame(width: 52, height: 52)
                .glassEffect(.regular.interactive())
                .buttonStyle(.plain)
                .contentShape(Circle())
                .padding(.leading, 20)
                .liftedAboveSlideToAdjust(isLiftedAboveSlideToAdjust)
                .cameraControlTransition()
            }
        }
    }
}

/// Zooms the camera, between the close and capture buttons, along a ruler of
/// Slide to Adjust's ticks: from the camera's widest zoom on the left to its
/// closest on the right, with a taller tick at each of the Camera app's stops
/// and a dot under the one for 1x.
/// The ruler follows the finger, and the zoom is wherever its middle reads.
struct AnalogClockCameraZoomSlider: View {
    let isVisible: Bool
    /// Lines the bottom of the ruler, under the 1x dot, up with the buttons'
    /// bottoms, rather than its ticks with their middles
    let alignsWithButtonBottoms: Bool
    /// Off where the slider isn't laid over Slide to Adjust
    var isLiftedAboveSlideToAdjust = true
    @Binding var zoomFactor: Double
    /// The camera's widest and closest zooms
    let zoomFactorRange: ClosedRange<Double>

    @AppStorage("hapticEnabled") private var hapticEnabled = true
    /// The drag's translation so far, nil between drags
    @State private var lastDragTranslation: CGFloat?
    /// Where the drag has the ruler, in points along it, nil between drags
    @State private var dragPosition: CGFloat?
    /// Whether the ruler is being dragged, false again however the drag ends
    @GestureState private var isDragging = false

    /// The Camera app's zoom stops
    private static let zoomStops: [Double] = [0.5, 1, 2, 3, 5]
    private static let tickSpacing = ScrollTimeDotsIndicator.tickSpacing
    /// As many as from one taller tick to the next on Slide to Adjust
    private static let ticksPerStop = ScrollTimeDotsIndicator.majorInterval
    private static let stopSpacing = CGFloat(ticksPerStop) * tickSpacing
    /// The dot under the 1x tick, and its gap from the tick
    private static let oneXDotDiameter: CGFloat = 4
    private static let oneXDotGap: CGFloat = 6

    /// The camera's widest and closest zooms, with the stops between them
    private var stops: [Double] {
        let widest = zoomFactorRange.lowerBound
        let closest = zoomFactorRange.upperBound
        let between = Self.zoomStops.filter { widest < $0 && $0 < closest }
        return [widest] + between + (closest > widest ? [closest] : [])
    }

    private var rulerLength: CGFloat {
        CGFloat(stops.count - 1) * Self.stopSpacing
    }

    var body: some View {
        Group {
            if isVisible {
                ruler
                    .overlay(alignment: .top) {
                        // Always in the hierarchy, as the reset button over the
                        // Sun compass's scrubber is, and sliding up through the
                        // ruler as it appears
                        zoomPill
                            .opacity(isDragging ? 1 : 0)
                            .blur(radius: isDragging ? 0 : 8)
                            .scaleEffect(isDragging ? 1 : 0.8)
                            .alignmentGuide(.top) { $0[.bottom] }
                            .offset(y: isDragging ? -30 : 40)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .animation(.spring(), value: isDragging)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52, alignment: alignsWithButtonBottoms ? .bottom : .center)
                    .contentShape(Rectangle())
                    .gesture(zoomGesture)
                    // Clear of the 52pt buttons 20pt in from the edges
                    .padding(.horizontal, 20 + 52 + 12)
                    .liftedAboveSlideToAdjust(isLiftedAboveSlideToAdjust)
                    .cameraControlTransition()
            }
        }
        // Also hidden while the time is adjusted, which changes without animation
        .animation(.spring(), value: isVisible)
    }

    private var ruler: some View {
        let tickCount = (stops.count - 1) * Self.ticksPerStop
        let rulerPosition = position(of: zoomFactor)
        // Nil when the camera can't zoom to 1x
        let oneXTickIndex = stops.firstIndex(of: 1).map { $0 * Self.ticksPerStop }

        return Canvas { context, size in
            let midX = size.width / 2
            let tickBottom = (size.height + ScrollTimeDotsIndicator.majorHeight) / 2

            for index in 0...tickCount {
                let x = midX - rulerPosition + CGFloat(index) * Self.tickSpacing
                // Same center-out fade as Slide to Adjust
                let opacity = max(0, 1 - abs(x - midX) / midX)
                guard opacity > 0 else { continue }

                let height = index.isMultiple(of: Self.ticksPerStop)
                    ? ScrollTimeDotsIndicator.majorHeight
                    : ScrollTimeDotsIndicator.minorHeight
                let rect = CGRect(
                    x: x - ScrollTimeDotsIndicator.tickWidth / 2,
                    y: tickBottom - height,
                    width: ScrollTimeDotsIndicator.tickWidth,
                    height: height
                )
                context.fill(
                    Capsule().path(in: rect),
                    with: .color(.primary.opacity(opacity))
                )

                if index == oneXTickIndex {
                    let dotRect = CGRect(
                        x: x - Self.oneXDotDiameter / 2,
                        y: tickBottom + Self.oneXDotGap,
                        width: Self.oneXDotDiameter,
                        height: Self.oneXDotDiameter
                    )
                    context.fill(
                        Circle().path(in: dotRect),
                        with: .color(.primary.opacity(opacity))
                    )
                }
            }
        }
        // Room for the 1x dot under the ticks, and as much over them, so
        // centering the ruler centers the ticks
        .frame(height: ScrollTimeDotsIndicator.majorHeight + 2 * (Self.oneXDotGap + Self.oneXDotDiameter))
    }

    /// The zoom as the Camera app writes it: "0.5×", "1×", "2.4×"
    private var zoomFactorText: String {
        zoomFactor.formatted(.number.precision(.fractionLength(0...1))) + "×"
    }

    /// The zoom over the ruler while it's dragged, in a pill like the reset
    /// button over the Sun compass's scrubber
    private var zoomPill: some View {
        // As wide as a zoom with a decimal, so the pill keeps its width as
        // the zoom passes a whole one
        Text(verbatim: "0.0×")
            .hidden()
            .overlay { Text(zoomFactorText) }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.black)
            .frame(height: 20)
            .padding(.vertical, 5)
            .padding(.horizontal, 15)
            .glassEffect(.regular.tint(.white))
    }

    /// Where `factor` is along the ruler, in points from its start
    private func position(of factor: Double) -> CGFloat {
        let stops = self.stops
        guard let segment = stops.indices.dropLast().last(where: { stops[$0] <= factor }) else { return 0 }
        // Each tick between two stops zooms by the same ratio
        let fraction = min(log(factor / stops[segment]) / log(stops[segment + 1] / stops[segment]), 1)
        return (CGFloat(segment) + CGFloat(fraction)) * Self.stopSpacing
    }

    /// The zoom factor `position` points along the ruler
    private func factor(at position: CGFloat) -> Double {
        let stops = self.stops
        guard stops.count > 1 else { return stops[0] }
        let stopsAlong = min(max(Double(position / Self.stopSpacing), 0), Double(stops.count - 1))
        let segment = min(Int(stopsAlong), stops.count - 2)
        return stops[segment] * pow(stops[segment + 1] / stops[segment], stopsAlong - Double(segment))
    }

    private func hapticTick(at position: CGFloat) -> Int {
        Int((position / Self.tickSpacing).rounded(.down))
    }

    private var zoomGesture: some Gesture {
        DragGesture()
            .updating($isDragging) { _, isDragging, _ in
                isDragging = true
            }
            .onChanged { value in
                // By the drag's change rather than its total, so turning back
                // from past either end zooms straight away
                let delta = value.translation.width - (lastDragTranslation ?? 0)
                lastDragTranslation = value.translation.width

                let previousPosition = dragPosition ?? position(of: zoomFactor)
                // The ruler follows the finger, so dragging left brings the
                // closer zooms to the middle
                let newPosition = min(max(previousPosition - delta, 0), rulerLength)
                dragPosition = newPosition
                zoomFactor = factor(at: newPosition)
                if hapticEnabled && hapticTick(at: newPosition) != hapticTick(at: previousPosition) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
                }
            }
            .onEnded { _ in
                lastDragTranslation = nil
                dragPosition = nil
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
            }
    }
}

/// How the camera's picture is shown, on screen and in a capture.
enum CameraPreviewFilter {
    case standard
    case blur
    case blackAndWhite

    /// What the blur filter lays over the picture
    static let blurMaterial: Material = .ultraThinMaterial

    /// Black and white takes the picture's color out, and deepens what's left
    var saturation: Double {
        self == .blackAndWhite ? 0 : 1
    }

    var contrast: Double {
        self == .blackAndWhite ? 1.25 : 1
    }
}

/// The camera button: it turns the camera background on, then opens the
/// camera's menu. Its button style is up to the caller: plain in the
/// navigation bar, a glass circle outside it.
struct AnalogClockCameraToolbarControls: View {
    let isCameraBackgroundEnabled: Bool
    let filter: CameraPreviewFilter
    let onSelectFilter: (CameraPreviewFilter) -> Void
    let onFlipCamera: () -> Void
    let onEnableCamera: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    /// Neither button style dims on its own, so fade the symbol when disabled
    private var symbolStyle: HierarchicalShapeStyle {
        isEnabled ? .primary : .tertiary
    }

    var body: some View {
        if isCameraBackgroundEnabled {
            AnalogClockCameraMenu(filter: filter, onSelectFilter: onSelectFilter, onFlipCamera: onFlipCamera)
        } else {
            Button(action: onEnableCamera) {
                Image(systemName: "camera.aperture")
                    .foregroundStyle(symbolStyle)
            }
        }
    }
}

/// The camera's filters and tools, in a menu behind a button of its own.
/// Its button style is up to the caller, as the camera button's is.
struct AnalogClockCameraMenu: View {
    let filter: CameraPreviewFilter
    let onSelectFilter: (CameraPreviewFilter) -> Void
    let onFlipCamera: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    /// Neither button style dims on its own, so fade the symbol when disabled
    private var symbolStyle: HierarchicalShapeStyle {
        isEnabled ? .primary : .tertiary
    }

    var body: some View {
        Menu {
            Section("Camera Filter") {
                CameraFilterButtons(filter: filter, onSelectFilter: onSelectFilter)
            }
            Section("Camera Tool") {
                Button(action: onFlipCamera) {
                    Label("Flip", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                }
            }
        } label: {
            Image(systemName: "camera.filters")
                .foregroundStyle(symbolStyle)
        }
    }
}

/// The camera's filters for a menu, a button each, the one in use checked.
/// A photo shared as an image offers them too.
struct CameraFilterButtons: View {
    let filter: CameraPreviewFilter
    let onSelectFilter: (CameraPreviewFilter) -> Void

    var body: some View {
        Button {
            onSelectFilter(.standard)
        } label: {
            if filter == .standard {
                Label("Standard", systemImage: "checkmark.circle")
            } else {
                Text("Standard")
            }
        }
        Button {
            onSelectFilter(.blur)
        } label: {
            if filter == .blur {
                Label("Blur", systemImage: "checkmark.circle")
            } else {
                Text("Blur")
            }
        }
        Button {
            onSelectFilter(.blackAndWhite)
        } label: {
            if filter == .blackAndWhite {
                Label("Black and White", systemImage: "checkmark.circle")
            } else {
                Text("Black and White")
            }
        }
    }
}
