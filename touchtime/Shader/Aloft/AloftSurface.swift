//
//  AloftSurface.swift
//  touchtime
//
//  The view the clouds are drawn on. They never stop going by, so it's drawn again and
//  again while it's on the screen, but only half as often as that could show, unless the
//  lens is on its way through them.
//

import SwiftUI
import simd

struct AloftSurface: UIViewRepresentable {
    let climb: Climb
    let lights: AloftLights
    let screen: CGSize

    func makeUIView(context: Context) -> AloftCanvas {
        AloftCanvas(of: climb)
    }

    func updateUIView(_ canvas: AloftCanvas, context: Context) {
        canvas.show(in: lights, on: screen)
    }

    static func dismantleUIView(_ canvas: AloftCanvas, coordinator: ()) {
        canvas.stop()
    }
}

final class AloftCanvas: UIView {
    private let climb: Climb
    /// What's drawn on: as large as the screen, or as all of the view while that turns.
    private let surface = CAMetalLayer()
    /// The light, what that was before it last changed, and when it did.
    private var lights: AloftLights?
    private var lastLights: (lights: AloftLights, until: Date)?
    private var screen = CGSize.zero
    private var link: CADisplayLink?
    /// How finely it's drawn, at the most, and how long the last frames have taken the GPU.
    private var fine = AloftPainter.Fineness.best
    private var spent = (count: 0, average: 0.0)
    /// How long one light takes to become another, in seconds. The sky takes as long.
    private static let change: TimeInterval = 0.5

    init(of climb: Climb) {
        self.climb = climb
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        surface.device = climb.painter?.device
        surface.pixelFormat = AloftPainter.format
        // The colors of the sky it's laid over
        surface.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        surface.isOpaque = false
        // It's shown in the same frame as what else changes in that, such as the water
        surface.presentsWithTransaction = true
        layer.addSublayer(surface)

        // It's told of a frame by something that doesn't hold on to it
        let link = CADisplayLink(target: Ticker { [weak self] in self?.draw() }, selector: #selector(Ticker.tick))
        link.preferredFrameRateRange = .calm
        link.add(to: .main, forMode: .common)
        self.link = link
        climb.changed = { [weak self] in self?.wake() }
        NotificationCenter.default.addObserver(self, selector: #selector(wake), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private final class Ticker {
        let ticked: () -> Void
        init(ticked: @escaping () -> Void) { self.ticked = ticked }
        @objc func tick() { ticked() }
    }

    func stop() {
        link?.invalidate()
        link = nil
        climb.pause()
        climb.painter?.rest()
    }

    // MARK: What there is to show

    func show(in lights: AloftLights, on screen: CGSize) {
        if screen != self.screen { setNeedsLayout() }
        if lights != self.lights || screen != self.screen { climb.refresh() }
        if lights != self.lights {
            let now = Date()
            lastLights = shownLights(at: now).map { ($0, now.addingTimeInterval(Self.change)) }
            self.lights = lights
        }
        self.screen = screen
        wake()
    }

    /// What has come of the light by `now`.
    private func shownLights(at now: Date) -> AloftLights? {
        guard let lights, let last = lastLights else { return lights }
        let share = 1 - last.until.timeIntervalSince(now) / Self.change
        return last.lights.mixed(with: lights, by: simd_smoothstep(0, 1, Float(share)))
    }

    /// The size the screen is seen at right now. When it turns, all that's on it is laid out for
    /// its new size at once, and the system takes it there from the old one when it gets to that:
    /// the iPhone Duo turns a picture of the screen first. Where nothing's animated it's there at
    /// once, as when that opens.
    private var shownScreen: CGSize {
        guard let window, window.layer.animationKeys() != nil, let shown = window.layer.presentation()?.bounds.size,
              shown != window.bounds.size
        else { return screen }
        return shown
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        wake()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // There'd be the old one to see for a frame, pulled out of shape
        if fit(to: shownScreen) { draw() }
    }

    /// Has the surface cover the screen, or all of the view while that turns: there's more in sight
    /// then. Tells whether it's another size for that.
    @discardableResult
    private func fit(to shown: CGSize) -> Bool {
        let scale = min(traitCollection.displayScale, fine.scale), size = shown == screen ? screen : bounds.size
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        surface.frame = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        guard pixels != surface.drawableSize, pixels.width > 0, pixels.height > 0 else { return false }
        surface.contentsScale = scale
        surface.drawableSize = pixels
        return true
    }

    @objc private func wake() {
        link?.isPaused = false
    }

    // MARK: Drawing

    private func draw() {
        let now = Date()
        guard let lights = shownLights(at: now), screen.width > 0, surface.drawableSize.width > 0, let painter = climb.painter,
              window != nil, UIApplication.shared.applicationState != .background
        else {
            climb.pause()
            link?.isPaused = true
            return
        }
        let shown = shownScreen, isTurning = shown != screen
        fit(to: shown)
        let step = climb.advance(to: now)
        guard let drawable = surface.nextDrawable(), let commands = painter.queue.makeCommandBuffer() else { return }
        surface.isOpaque = step.moment.isOver
        painter.draw(
            step.moment, in: lights.light(at: step.moment.height), on: AloftPane(size: surface.bounds.size, screen: shown),
            fine: fine, into: drawable.texture, commands: commands
        )
        commands.addCompletedHandler { [weak self] done in
            let seconds = done.gpuEndTime - done.gpuStartTime
            DispatchQueue.main.async { self?.took(seconds) }
        }
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()

        if !step.isBusy { climb.pause() }
        link?.isPaused = !step.isBusy && !isTurning
        link?.preferredFrameRateRange = step.isLively || isTurning ? .lively : .calm
    }

    /// Makes do with less if it takes too long.
    private func took(_ seconds: Double) {
        spent.count += 1
        spent.average += (seconds - spent.average) / Double(min(spent.count, 30))
        guard spent.count >= 45, spent.average > 0.0125, let coarser = fine.coarser else { return }
        fine = coarser
        spent = (0, 0)
        setNeedsLayout()
    }
}

nonisolated private extension CAFrameRateRange {
    /// For the way through them, and while the screen turns.
    static var lively: CAFrameRateRange { CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60) }
}
