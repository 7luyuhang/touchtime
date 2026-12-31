//
//  DetailsCamera.swift
//  touchtime
//
//  The details sheet as a camera. The camera button in its bottom bar swaps
//  the details for what the camera sees, with the time card in clear glass
//  over the middle of it, and a capture saves the two to Photos together.
//

import AVKit
import Observation
import Photos
import SwiftUI
import UIKit

/// The camera a details sheet turns into.
@Observable
final class DetailsCamera {
    /// What keeps the camera from opening, or a capture from being saved.
    struct Problem {
        let title: String
        let message: String
    }

    /// The sheet shows the camera in place of the details
    private(set) var isOn = false
    /// Made as the camera first opens, as most sheets never open theirs
    private(set) var session: CameraSessionController?
    /// How the camera's picture is shown and captured. Kept from one opening
    /// of the camera to the sheet's next, as the Clock tab keeps its own.
    var filter: CameraPreviewFilter = .standard
    /// The frame a capture saves, shown over the preview while the sheet is
    /// drawn for it: the preview itself doesn't draw into an image
    private(set) var capturedFrame: UIImage?
    /// A capture is being drawn, with the controls out of its way
    private(set) var isCapturing = false
    /// The latest problem, and whether its alert is up
    private(set) var problem: Problem?
    var showsProblem = false

    /// How far down the page the middle of the whole sheet is, and the
    /// middle of the time card in its place at the top: the card travels
    /// from one to the other. Only its move reads them, so nothing else is
    /// drawn again as the sheet changes size.
    fileprivate var sheetMidY: CGFloat = 0
    fileprivate var timeCardMidY: CGFloat = 0

    /// A view in the sheet's page, which a capture finds the page by
    @ObservationIgnored fileprivate weak var pageAnchor: UIView?
    /// What keeps the sheet at its large detent while the camera is on
    @ObservationIgnored fileprivate weak var detentHold: LargeDetentHold.HoldView?
    /// An open that's waiting to hear whether the camera may be used
    @ObservationIgnored private var accessTask: Task<Void, Never>?
    @ObservationIgnored private var captureTask: Task<Void, Never>?

    /// The page's own coordinates, which the two middles are measured in:
    /// unlike the screen's, they stay put as the sheet moves.
    nonisolated fileprivate static let pageCoordinateSpace = "detailsCameraPage"

    /// The time card's way down to the middle of the sheet and back up,
    /// which the rest of the change keeps time with
    private static let animation: Animation = .spring(duration: 0.55, bounce: 0.2)

    /// Turns the sheet into a camera, once the camera may be used.
    func open() {
        guard !isOn, accessTask == nil else { return }
        let session = self.session ?? CameraSessionController()
        accessTask = Task {
            let isAllowed = await session.requestAccess()
            accessTask = nil
            // Closed meanwhile, as by the sheet leaving its large detent
            guard !Task.isCancelled else { return }
            guard isAllowed else {
                report(.cameraAccess)
                return
            }
            // From the medium detent the sheet grows first, outside the
            // animation. Grown within it, the page would follow the sheet in
            // the camera's spring: late, and short of the sheet's bottom.
            detentHold?.begin()
            // Without waiting for the camera, which shows once it runs: the
            // card sets off at the tap
            withAnimation(Self.animation) {
                self.session = session
                isOn = true
            }
            await start()
        }
    }

    /// Turns the sheet back into the details.
    func close() {
        accessTask?.cancel()
        captureTask?.cancel()
        guard isOn else { return }
        withAnimation(Self.animation) {
            isOn = false
        }
        detentHold?.end()
        session?.stopRunning()
        // The camera opens at 1x each time
        session?.zoomFactor = 1
    }

    /// Turns to the camera on the other side of the phone.
    func flip() {
        session?.flipCamera()
    }

    /// The camera doesn't run in the background.
    func appDidEnterBackground() {
        session?.stopRunning()
    }

    func appDidBecomeActive() {
        guard isOn else { return }
        Task {
            await start()
        }
    }

    /// Starts the camera, unless the sheet has stopped being one meanwhile.
    private func start() async {
        guard isOn, let session else { return }
        guard await session.configureIfNeeded() else {
            fail()
            return
        }
        // In the background the camera waits for the app to come back
        guard isOn, UIApplication.shared.applicationState != .background else { return }
        let isRunning = await session.startRunning()
        if !isOn {
            // `close` stopped it before it had started
            session.stopRunning()
        } else if !isRunning, UIApplication.shared.applicationState == .active {
            // Anywhere but in front the camera is kept from starting, which
            // is no failure: it starts once the app is back
            fail()
        }
    }

    private func fail() {
        guard isOn else { return }
        close()
        report(.cameraUnavailable)
    }

    private func report(_ problem: Problem) {
        self.problem = problem
        showsProblem = true
    }

    /// Saves what the sheet shows to Photos: the camera's latest frame with
    /// the time card over it.
    func capture() {
        guard isOn, captureTask == nil, let session, session.hasVideoFrame else { return }
        captureTask = Task {
            defer { captureTask = nil }
            guard await PHPhotoLibrary.requestAddAccess() else {
                report(.photoAccess)
                return
            }
            guard isOn, let frame = session.getLatestFrameAsImage() else { return }

            capturedFrame = frame
            withAnimation(.spring()) {
                isCapturing = true
            }
            // The same beats as a capture on the Clock tab
            try? await Task.sleep(for: .milliseconds(100))
            if isOn, let image = drawPage() {
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            }
            try? await Task.sleep(for: .milliseconds(150))
            capturedFrame = nil
            withAnimation(.spring()) {
                isCapturing = false
            }
        }
    }

    /// The sheet's page as an image: all of its rectangle, without the
    /// sheet's rounded corners, its grabber or the camera's menu and
    /// controls, none of which belong to the page.
    private func drawPage() -> UIImage? {
        guard let page = pageAnchor?.enclosingViewController?.view else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: page.bounds, format: format).image { _ in
            page.drawHierarchy(in: page.bounds, afterScreenUpdates: true)
        }
    }
}

private extension DetailsCamera.Problem {
    static var cameraAccess: Self {
        Self(
            title: "",
            message: String(localized: "Please allow camera access in Settings to show live camera background.")
        )
    }

    static var cameraUnavailable: Self {
        Self(
            title: String(localized: "Camera Unavailable"),
            message: String(localized: "Please allow camera access in Settings to show live camera background.")
        )
    }

    static var photoAccess: Self {
        Self(
            title: String(localized: "Photo Access Needed"),
            message: String(localized: "Please allow photo library access in Settings to save captures.")
        )
    }
}

private extension UIView {
    /// The view controller whose view this one is in.
    var enclosingViewController: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let viewController = current as? UIViewController {
                return viewController
            }
            responder = current.next
        }
        return nil
    }
}

// MARK: - Time card

extension View {
    /// Moves a details sheet's time card from its place at the top of the
    /// page to the middle of the sheet while the camera is on.
    func detailsCameraTimeCard(_ camera: DetailsCamera) -> some View {
        modifier(DetailsCameraTimeCard(camera: camera))
    }
}

private struct DetailsCameraTimeCard: ViewModifier {
    let camera: DetailsCamera

    func body(content: Content) -> some View {
        content
            // An offset, so the card keeps its place at the top for what's
            // laid out and measured around it
            .offset(y: camera.isOn ? camera.sheetMidY - camera.timeCardMidY : 0)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .named(DetailsCamera.pageCoordinateSpace)).midY
            } action: { midY in
                camera.timeCardMidY = midY
            }
    }
}

// MARK: - Page

extension View {
    /// Measures a details sheet's page, time card included, for the card's
    /// move to the middle of the sheet.
    func detailsCameraPage(_ camera: DetailsCamera) -> some View {
        modifier(DetailsCameraPage(camera: camera))
    }

    /// Lays what the camera sees over a details sheet's scroll view, all the
    /// way to the sheet's edges: over the details, and over the scroll
    /// view's edge effect, which blurs the top of whatever is behind
    /// scrolled details.
    func detailsCameraFeed(_ camera: DetailsCamera) -> some View {
        modifier(DetailsCameraFeed(camera: camera))
    }
}

private struct DetailsCameraPage: ViewModifier {
    let camera: DetailsCamera

    func body(content: Content) -> some View {
        content
            .background {
                // The whole sheet, past its safe area
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .named(DetailsCamera.pageCoordinateSpace)).midY
                    } action: { midY in
                        camera.sheetMidY = midY
                    }
                    .ignoresSafeArea()
            }
            .coordinateSpace(.named(DetailsCamera.pageCoordinateSpace))
    }
}

private struct DetailsCameraFeed: ViewModifier {
    let camera: DetailsCamera

    func body(content: Content) -> some View {
        content
            .overlay {
                if let session = camera.session {
                    Feed(camera: camera, session: session)
                }
            }
    }

    /// Stays in place once the camera has opened, so it opens again with
    /// its preview attached instead of reconfiguring for it once running.
    private struct Feed: View {
        let camera: DetailsCamera
        @ObservedObject var session: CameraSessionController

        /// The whole sheet's size at its largest
        @State private var largestSheetSize: CGSize = .zero

        var body: some View {
            let isShown = camera.isOn && session.isSessionRunning

            // The whole sheet, past its safe area
            Color.clear
                .overlay(alignment: .bottom) {
                    // A drag resizes the sheet, and a running preview resized
                    // with it shifts its picture and can let the sheet show
                    // through. So the picture keeps the sheet's largest size,
                    // pinned to its bottom edge, which a drag barely moves.
                    picture
                        .frame(minWidth: largestSheetSize.width, minHeight: largestSheetSize.height)
                }
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { size in
                    largestSheetSize = CGSize(
                        width: max(largestSheetSize.width, size.width),
                        height: max(largestSheetSize.height, size.height)
                    )
                }
                .background {
                    PageAnchor(camera: camera)
                }
                .ignoresSafeArea()
                .opacity(isShown ? 1 : 0)
                .animation(.easeInOut(duration: 0.35), value: isShown)
                .allowsHitTesting(false)
        }

        private var picture: some View {
            CameraBackgroundView(controller: session)
                .overlay {
                    if let capturedFrame = camera.capturedFrame {
                        Image(uiImage: capturedFrame)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
                // The filter, as the Clock tab's camera draws it
                .saturation(camera.filter.saturation)
                .contrast(camera.filter.contrast)
                .overlay {
                    if camera.filter == .blur {
                        Rectangle()
                            .fill(CameraPreviewFilter.blurMaterial)
                    }
                }
        }
    }

    /// An empty view in the sheet's page, for a capture to find the page by.
    private struct PageAnchor: UIViewRepresentable {
        let camera: DetailsCamera

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            camera.pageAnchor = view
            return view
        }

        func updateUIView(_ view: UIView, context: Context) {}
    }
}

// MARK: - Menu

/// The camera's filters and tools, for the top of the sheet: the menu the
/// Clock tab's camera has there.
struct DetailsCameraMenu: View {
    let camera: DetailsCamera

    @AppStorage("hapticEnabled") private var hapticEnabled = true

    var body: some View {
        AnalogClockCameraMenu(
            filter: camera.filter,
            onSelectFilter: { filter in
                guard camera.filter != filter else { return }
                triggerHaptic()
                camera.filter = filter
            },
            onFlipCamera: {
                triggerHaptic()
                camera.flip()
            }
        )
    }

    private func triggerHaptic() {
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        }
    }
}

// MARK: - Sheet

extension View {
    /// Gives a details sheet its camera's controls, along its bottom, and
    /// the alerts for what keeps the camera from opening or saving, and
    /// holds the sheet at its large detent while the camera is on. Calls
    /// `onOpen` as the camera turns on.
    func detailsCameraSheet(_ camera: DetailsCamera, onOpen: @escaping () -> Void) -> some View {
        modifier(DetailsCameraSheet(camera: camera, onOpen: onOpen))
    }
}

private struct DetailsCameraSheet: ViewModifier {
    @Bindable var camera: DetailsCamera
    let onOpen: () -> Void

    /// How far the camera's buttons are from the sheet's sides and bottom
    private static let controlsInset: CGFloat = 32

    func body(content: Content) -> some View {
        content
            // Leaving the large detent closes the camera, and a swipe down
            // that did would go on to dismiss the sheet
            .interactiveDismissDisabled(camera.isOn)
            .background {
                LargeDetentHold(camera: camera)
            }
            // Over the sheet rather than in its page, so a capture, which
            // draws the page, leaves the controls out
            .overlay(alignment: .bottom) {
                DetailsCameraControls(camera: camera)
                    // The buttons sit in the sheet's round bottom corners,
                    // as far from its sides, where they bring 20pt of it
                    // themselves, as from its bottom
                    .padding(.horizontal, Self.controlsInset - 20)
                    .padding(.bottom, Self.controlsInset)
                    // On iOS 26 only what fills the sheet reaches past its
                    // safe area
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea(.container, edges: .bottom)
            }
            .alert(camera.problem?.title ?? "", isPresented: $camera.showsProblem, presenting: camera.problem) { _ in
                Button(String(localized: "Cancel"), role: .cancel) { }
                Button(String(localized: "Go to Settings")) {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(settingsURL)
                    }
                }
            } message: { problem in
                Text(problem.message)
            }
            .onChange(of: camera.isOn) { _, isOn in
                if isOn {
                    onOpen()
                }
            }
            .onDisappear {
                camera.close()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                camera.appDidEnterBackground()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                camera.appDidBecomeActive()
            }
    }
}

/// Takes the sheet to its large detent and its other detents away, and gives
/// them back after. `presentationDetents` can't: SwiftUI hands the sheet its
/// detents as it presents it, and not again while it's up.
private struct LargeDetentHold: UIViewRepresentable {
    let camera: DetailsCamera

    func makeUIView(context: Context) -> HoldView {
        let view = HoldView()
        view.isUserInteractionEnabled = false
        camera.detentHold = view
        return view
    }

    func updateUIView(_ view: HoldView, context: Context) {}

    final class HoldView: UIView {
        /// The sheet's detents from before the hold, to give back
        private var heldDetents: [UISheetPresentationController.Detent]?

        private var sheet: UISheetPresentationController? {
            var controller = enclosingViewController
            while let parent = controller?.parent {
                controller = parent
            }
            return controller?.sheetPresentationController
        }

        func begin() {
            guard heldDetents == nil, let sheet else { return }
            heldDetents = sheet.detents
            sheet.animateChanges {
                sheet.detents = [.large()]
                sheet.selectedDetentIdentifier = .large
            }
        }

        func end() {
            guard let heldDetents else { return }
            sheet?.detents = heldDetents
            self.heldDetents = nil
        }
    }
}

/// The camera's controls, as on the Clock tab: the close button on the
/// left, the zoom ruler in the middle and the capture button on the right.
private struct DetailsCameraControls: View {
    let camera: DetailsCamera

    @AppStorage("hapticEnabled") private var hapticEnabled = true

    private var isVisible: Bool {
        camera.isOn && !camera.isCapturing
    }

    var body: some View {
        ZStack {
            AnalogClockCameraCloseButton(isVisible: isVisible, isLiftedAboveSlideToAdjust: false) {
                if hapticEnabled {
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                }
                camera.close()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let session = camera.session {
                SessionControls(camera: camera, session: session, isVisible: isVisible)
            }
        }
    }

    /// The controls that read the session: its zoom, and whether it has a
    /// frame to capture yet.
    private struct SessionControls: View {
        let camera: DetailsCamera
        @ObservedObject var session: CameraSessionController
        let isVisible: Bool

        @AppStorage("hapticEnabled") private var hapticEnabled = true
        /// The Camera Control or a volume button is held down
        @State private var isHardwareButtonPressed = false

        var body: some View {
            ZStack {
                AnalogClockCameraZoomSlider(
                    // Waits for the camera, as the capture button does
                    isVisible: isVisible && session.isSessionRunning,
                    alignsWithButtonBottoms: false,
                    isLiftedAboveSlideToAdjust: false,
                    zoomFactor: $session.zoomFactor,
                    zoomFactorRange: session.zoomFactorRange
                )

                AnalogClockCameraCaptureButton(
                    isVisible: isVisible && session.hasVideoFrame,
                    isHardwareButtonPressed: isHardwareButtonPressed,
                    isLiftedAboveSlideToAdjust: false,
                    action: capture
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            // The capture button waits for the camera's first frame
            .animation(.spring(), value: session.hasVideoFrame)
            // Kept in place while its controls are hidden, for the capture
            // events below
            .frame(maxWidth: .infinity, minHeight: 52)
            // The Camera Control (and the volume buttons) take the picture
            // like the capture button, pressing it down while held
            .onCameraCaptureEvent(isEnabled: camera.isOn && session.isSessionRunning) { event in
                isHardwareButtonPressed = event.phase == .began
                guard event.phase == .ended else { return }
                capture()
            }
            .onChange(of: camera.isOn) { _, isOn in
                // A press still held as the capture events turn off may never end
                if !isOn {
                    isHardwareButtonPressed = false
                }
            }
        }

        private func capture() {
            guard session.hasVideoFrame, !camera.isCapturing else { return }
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            }
            camera.capture()
        }
    }
}
