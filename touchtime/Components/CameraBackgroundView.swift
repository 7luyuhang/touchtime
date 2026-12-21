//
//  CameraBackgroundView.swift
//  touchtime
//
//  Created by Codex on 05/03/2026.
//

import SwiftUI
import Combine
import AVFoundation

struct CameraBackgroundView: View {
    let controller: CameraSessionController

    var body: some View {
        if CameraSessionController.simulatesCamera {
            // Only fills the space it's given, as the preview does
            Color.clear
                .overlay {
                    Image(uiImage: CameraSessionController.simulatedFrame)
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
        } else {
            CameraPreview(controller: controller)
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let controller: CameraSessionController

    func makeUIView(context: Context) -> CameraPreviewContainerView {
        let view = CameraPreviewContainerView()
        view.previewLayer.videoGravity = .resizeAspectFill
        controller.attachPreview(view)
        return view
    }

    func updateUIView(_ uiView: CameraPreviewContainerView, context: Context) {}
}

final class CameraPreviewContainerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    /// The camera the preview shows, once the session has one
    var camera: AVCaptureDevice? {
        (previewLayer.connection?.inputPorts.first?.input as? AVCaptureDeviceInput)?.device
    }

    /// Called each time the view goes into a window
    var onMoveToWindow: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onMoveToWindow?()
        }
    }
}

final class CameraSessionController: NSObject, ObservableObject {
    enum SessionState: Equatable {
        case idle
        case configuring
        case starting
        case running
        case stopping
    }

    @Published private(set) var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isSessionRunning = false
    @Published private(set) var isCameraAvailable = true
    @Published private(set) var sessionState: SessionState = .idle
    @Published private(set) var cameraPosition: AVCaptureDevice.Position = .back

    let session = AVCaptureSession()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let videoOutputQueue = DispatchQueue(label: "com.touchtime.camera.videoOutput", qos: .userInteractive)
    private let videoFrameDelegate = VideoFrameDelegate()
    /// The video output has sent a frame since the session started, so there
    /// is one to capture
    @Published private(set) var hasVideoFrame = false
    /// The zoom as the Camera app counts it: 1x on the main camera, 0.5x on
    /// the ultra wide
    @Published var zoomFactor: Double = 1 {
        didSet { applyZoomFactor(zoomFactor) }
    }
    /// How far the current camera zooms out and in, counted the same way
    @Published private(set) var zoomFactorRange: ClosedRange<Double> = 1...CameraSessionController.maximumZoomFactor

    /// Past this the digital zoom is too soft for a background
    nonisolated private static let maximumZoomFactor: Double = 5

    /// The simulator has no camera, so there the controller stands in for
    /// one: it configures and starts without touching the session, and
    /// `simulatedFrame` is what the camera sees, on screen and in captures
    #if targetEnvironment(simulator)
    static let simulatesCamera = true
    #else
    static let simulatesCamera = false
    #endif

    /// What the simulator's stand-in camera sees
    static let simulatedFrame = ImageRenderer(
        content: LinearGradient(
            colors: [
                Color(red: 136 / 255, green: 164 / 255, blue: 186 / 255),
                Color(red: 112 / 255, green: 124 / 255, blue: 110 / 255)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        // Wider than any screen's shape, so filling one only crops the sides
        .frame(width: 1920, height: 1080)
    ).uiImage ?? UIImage()

    private let sessionQueue = DispatchQueue(label: "com.touchtime.camera.session")
    private var didConfigureSession = false
    /// How far the video output turns its frames: upright in portrait. Only
    /// set while configuring, as turning a running output's frames rebuilds
    /// the session on the spot, and on iPhone Duo that can hand the rotation
    /// coordinator a display change off the main queue, where it traps. A
    /// capture turns the rest of the way to the preview instead
    nonisolated private static let videoOutputRotationAngle: CGFloat = 90

    /// Where the session shows, and what keeps it upright for whichever way
    /// the preview's window faces; on the main queue
    private weak var previewView: CameraPreviewContainerView?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationCancellable: AnyCancellable?
    /// How far the preview turns the camera's frames, so a capture can turn
    /// as far and line up with the preview it covers
    private var previewRotationAngle: CGFloat = CameraSessionController.videoOutputRotationAngle

    func requestAccess() async -> Bool {
        let currentStatus = AVCaptureDevice.authorizationStatus(for: .video)
        DispatchQueue.main.async {
            self.authorizationStatus = currentStatus
        }

        switch currentStatus {
        case .authorized:
            return true
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    continuation.resume(returning: granted)
                }
            }
            let updatedStatus = AVCaptureDevice.authorizationStatus(for: .video)
            DispatchQueue.main.async {
                self.authorizationStatus = updatedStatus
            }
            return granted
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    func configureIfNeeded() async -> Bool {
        let currentStatus = AVCaptureDevice.authorizationStatus(for: .video)
        await MainActor.run {
            self.authorizationStatus = currentStatus
        }

        guard currentStatus == .authorized else {
            await MainActor.run {
                self.isCameraAvailable = false
                self.sessionState = .idle
            }
            return false
        }

        if Self.simulatesCamera {
            await MainActor.run {
                self.isCameraAvailable = true
            }
            return true
        }

        await MainActor.run {
            if self.sessionState == .idle {
                self.sessionState = .configuring
            }
        }

        videoDataOutput.alwaysDiscardsLateVideoFrames = true
        videoDataOutput.setSampleBufferDelegate(videoFrameDelegate, queue: videoOutputQueue)

        return await withCheckedContinuation { continuation in
            sessionQueue.async {
                var cameraAvailable = true
                var didConfigure = false

                if self.didConfigureSession || !self.session.inputs.isEmpty {
                    didConfigure = true
                } else {
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .high
                    defer { self.session.commitConfiguration() }

                    guard let camera = Self.camera(at: .back),
                          let input = try? AVCaptureDeviceInput(device: camera),
                          self.session.canAddInput(input) else {
                        cameraAvailable = false
                        DispatchQueue.main.async {
                            self.isCameraAvailable = false
                            continuation.resume(returning: false)
                        }
                        return
                    }

                    self.session.addInput(input)

                    if self.session.canAddOutput(self.videoDataOutput) {
                        // Not deferred to start after the preview, though only
                        // capturing reads its frames: the capture button waits
                        // for the first one
                        self.session.addOutput(self.videoDataOutput)
                        self.applyVideoOutputRotationAngle()
                    }

                    self.didConfigureSession = true
                    didConfigure = true
                }

                let available = cameraAvailable && didConfigure
                let zoomFactorRange = self.videoDevice.map(Self.zoomFactorRange(of:))
                DispatchQueue.main.async {
                    self.isCameraAvailable = available
                    if let zoomFactorRange {
                        self.zoomFactorRange = zoomFactorRange
                        // A camera with an ultra wide starts out on it, below 1x
                        self.applyZoomFactor(self.zoomFactor)
                    }
                    if self.session.isRunning {
                        self.sessionState = .running
                    } else {
                        self.sessionState = .idle
                    }
                    // Only now does the preview have a camera to turn
                    self.updateRotationCoordinator()
                    continuation.resume(returning: available)
                }
            }
        }
    }

    func startRunning() async -> Bool {
        if Self.simulatesCamera {
            await MainActor.run {
                self.isSessionRunning = true
                self.hasVideoFrame = true
                self.sessionState = .running
            }
            return true
        }

        return await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                if self.session.isRunning {
                    // It may have started again by itself after an
                    // interruption, with no frame counted since it stopped
                    self.videoFrameDelegate.notifyOnNextFrame { [weak self] in
                        DispatchQueue.main.async {
                            self?.hasVideoFrame = true
                        }
                    }
                    DispatchQueue.main.async {
                        self.isSessionRunning = true
                        self.sessionState = .running
                        continuation.resume(returning: true)
                    }
                    return
                }

                guard !self.session.inputs.isEmpty else {
                    DispatchQueue.main.async {
                        self.isCameraAvailable = false
                        self.isSessionRunning = false
                        self.sessionState = .idle
                        continuation.resume(returning: false)
                    }
                    return
                }

                // Capturing waits for this run's first frame rather than
                // saving the last run's
                self.videoFrameDelegate.reset { [weak self] in
                    DispatchQueue.main.async {
                        self?.hasVideoFrame = true
                    }
                }
                DispatchQueue.main.async {
                    self.hasVideoFrame = false
                    self.sessionState = .starting
                }

                if !self.session.isRunning {
                    self.session.startRunning()
                }

                let running = self.session.isRunning
                DispatchQueue.main.async {
                    self.isSessionRunning = running
                    self.sessionState = running ? .running : .idle
                    continuation.resume(returning: running)
                }
            }
        }
    }

    func stopRunning() {
        sessionQueue.async {
            // An interrupted session, as once the app has left for the
            // background, isn't running, but starts again by itself when the
            // interruption ends unless it's stopped as well
            guard self.session.isRunning || self.session.isInterrupted else {
                DispatchQueue.main.async {
                    self.isSessionRunning = false
                    self.hasVideoFrame = false
                    self.sessionState = .idle
                }
                return
            }

            DispatchQueue.main.async {
                self.sessionState = .stopping
            }

            self.session.stopRunning()

            DispatchQueue.main.async {
                self.isSessionRunning = false
                self.hasVideoFrame = false
                self.sessionState = .idle
            }
        }
    }

    func flipCamera() {
        sessionQueue.async {
            guard self.didConfigureSession else { return }

            let newPosition: AVCaptureDevice.Position = self.cameraPosition == .back ? .front : .back
            guard let newCamera = Self.camera(at: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newCamera) else { return }

            self.session.beginConfiguration()

            let currentVideoInputs = self.session.inputs
                .compactMap { $0 as? AVCaptureDeviceInput }
                .filter { $0.device.hasMediaType(.video) }
            currentVideoInputs.forEach { self.session.removeInput($0) }

            var appliedCamera = newCamera
            var appliedPosition = newPosition
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
            } else if let previousInput = currentVideoInputs.first, self.session.canAddInput(previousInput) {
                // Restore the previous camera if the new one can't be added.
                self.session.addInput(previousInput)
                appliedCamera = previousInput.device
                appliedPosition = previousInput.device.position
            }

            self.applyVideoOutputRotationAngle()
            if let connection = self.videoDataOutput.connection(with: .video) {
                // Mirror captured frames from the front camera to match the preview.
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = appliedPosition == .front
                }
            }

            self.session.commitConfiguration()

            // The other camera starts back at 1x
            Self.setZoomFactor(1, on: appliedCamera)
            let zoomFactorRange = Self.zoomFactorRange(of: appliedCamera)

            DispatchQueue.main.async {
                self.cameraPosition = appliedPosition
                self.zoomFactorRange = zoomFactorRange
                self.zoomFactor = 1
                // Each camera can sit at its own angle to the screen
                self.updateRotationCoordinator()
            }
        }
    }

    /// Shows the session in `preview`, upright for whichever way its window
    /// faces
    func attachPreview(_ preview: CameraPreviewContainerView) {
        preview.previewLayer.session = session
        preview.onMoveToWindow = { [weak self] in
            self?.updateRotationCoordinator()
        }
        previewView = preview
    }

    /// Made again for each camera, and each time the preview goes into a
    /// window, as only there can the coordinator tell which way it faces
    private func updateRotationCoordinator() {
        guard let previewView, previewView.window != nil,
              let camera = previewView.camera else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: previewView.previewLayer)
        rotationCoordinator = coordinator
        rotationCancellable = coordinator.publisher(for: \.videoRotationAngleForHorizonLevelPreview)
            .sink { [weak self] angle in
                self?.applyPreviewRotationAngle(angle)
            }
    }

    private func applyPreviewRotationAngle(_ angle: CGFloat) {
        // Out of a window the coordinator gives 0°, whichever way it faces
        guard let previewView, previewView.window != nil,
              let connection = previewView.previewLayer.connection,
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
        previewRotationAngle = angle
    }

    /// While configuring, on the session queue
    private func applyVideoOutputRotationAngle() {
        // Turning the frames takes a lengthy reconfiguration, so only on a change
        guard let connection = videoDataOutput.connection(with: .video),
              connection.videoRotationAngle != Self.videoOutputRotationAngle,
              connection.isVideoRotationAngleSupported(Self.videoOutputRotationAngle) else { return }
        connection.videoRotationAngle = Self.videoOutputRotationAngle
    }

    /// The camera at `position` with the most lenses, so the back one zooms
    /// out to its ultra wide where it has one
    nonisolated private static func camera(at position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let deviceTypes: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera]
        return deviceTypes.lazy
            .compactMap { AVCaptureDevice.default($0, for: .video, position: position) }
            .first
    }

    /// The camera the session is using; on the session queue
    private var videoDevice: AVCaptureDevice? {
        session.inputs
            .compactMap { $0 as? AVCaptureDeviceInput }
            .first { $0.device.hasMediaType(.video) }?
            .device
    }

    private func applyZoomFactor(_ zoomFactor: Double) {
        sessionQueue.async {
            guard let device = self.videoDevice else { return }
            Self.setZoomFactor(zoomFactor, on: device)
        }
    }

    /// On the session queue
    nonisolated private static func setZoomFactor(_ zoomFactor: Double, on device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        // Assigning out of range throws, and during a flip the zoom can still
        // be the other camera's
        let videoZoomFactor = CGFloat(zoomFactor) / device.displayVideoZoomFactorMultiplier
        device.videoZoomFactor = min(max(videoZoomFactor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
        device.unlockForConfiguration()
    }

    /// How far `device` zooms out and in as the Camera app counts it, up to
    /// `maximumZoomFactor`
    nonisolated private static func zoomFactorRange(of device: AVCaptureDevice) -> ClosedRange<Double> {
        let multiplier = Double(device.displayVideoZoomFactorMultiplier)
        let widest = Double(device.minAvailableVideoZoomFactor) * multiplier
        let closest = min(Double(device.maxAvailableVideoZoomFactor) * multiplier, maximumZoomFactor)
        return widest...max(widest, closest)
    }

    func getLatestFrameAsImage() -> UIImage? {
        if Self.simulatesCamera {
            return Self.simulatedFrame
        }
        return videoFrameDelegate.getLatestFrameAsImage(turnedTo: previewRotationAngle)
    }
}

// MARK: - Video Frame Delegate

private final class VideoFrameDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let lock = NSLock()
    private var _pixelBuffer: CVPixelBuffer?
    /// How far the output turned `_pixelBuffer`, and whether it mirrored it
    private var _rotationAngle: CGFloat = 0
    private var _isMirrored = false
    private var onNextFrame: (@Sendable () -> Void)?
    private let ciContext = CIContext()

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let rotationAngle = connection.videoRotationAngle
        let isMirrored = connection.isVideoMirrored
        lock.lock()
        _pixelBuffer = pixelBuffer
        _rotationAngle = rotationAngle
        _isMirrored = isMirrored
        let onFrame = onNextFrame
        onNextFrame = nil
        lock.unlock()
        onFrame?()
    }

    /// Drops the latest frame, and calls `onNextFrame` on the video output
    /// queue once the next one arrives
    func reset(onNextFrame: @escaping @Sendable () -> Void) {
        lock.lock()
        _pixelBuffer = nil
        self.onNextFrame = onNextFrame
        lock.unlock()
    }

    /// Calls `onNextFrame` on the video output queue once the next frame
    /// arrives, keeping the latest one
    func notifyOnNextFrame(_ onNextFrame: @escaping @Sendable () -> Void) {
        lock.lock()
        self.onNextFrame = onNextFrame
        lock.unlock()
    }

    /// The latest frame, turned as far as a connection at `rotationAngle`
    /// would have turned it
    func getLatestFrameAsImage(turnedTo rotationAngle: CGFloat) -> UIImage? {
        lock.lock()
        let pixelBuffer = _pixelBuffer
        let frameRotationAngle = _rotationAngle
        let isMirrored = _isMirrored
        lock.unlock()
        guard let pixelBuffer else { return nil }
        // A connection mirrors after turning, so on a mirrored frame the rest
        // of the turn goes the other way
        let remainingTurn = (rotationAngle - frameRotationAngle) * (isMirrored ? -1 : 1)
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            .oriented(Self.orientation(turningClockwise: remainingTurn))
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// Turns an image clockwise by `degrees`, to the nearest quarter turn, as
    /// connections only turn by quarters
    private static func orientation(turningClockwise degrees: CGFloat) -> CGImagePropertyOrientation {
        switch (Int((degrees / 90).rounded()) % 4 + 4) % 4 {
        case 1: .right
        case 2: .down
        case 3: .left
        default: .up
        }
    }
}
