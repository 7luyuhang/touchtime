//
//  PaperBoat.swift
//  touchtime
//
//  The paper boat on the water of WaterSurface.swift. Core Animation keeps it
//  adrift, turning and rocking, so the app does no work per frame for that.
//  Its mirror image is up to the water's shader, which is told at each frame
//  where the boat is by then.
//

import SwiftUI

/// The boat's time on the water.
nonisolated struct PaperBoat {
    private(set) var pictures: PaperBoatPictures
    /// How it looked, from over the water and from below, when its light last
    /// changed, and when that was. Nil once that's faded.
    var lastLook: (above: CGImage, below: CGImage, at: Date)?
    /// When it came. Nil once it's come to rest.
    var start: Date?
    /// Whether it's let go right above the water then, or just fades in on it.
    var falls = false
    /// When it was taken off again.
    var end: Date?

    /// Seconds until it's come to rest.
    static let arrival: TimeInterval = 4
    /// Seconds in which it fades out, and in as well unless it falls.
    static let fade: TimeInterval = 0.4
    /// Seconds in which it falls onto the water, and the part of them in which
    /// it shows up.
    static let fall: TimeInterval = 0.45
    static let fallFade: TimeInterval = 0.2

    /// Has it go over to the light it's in on `pictures`, from `date` on,
    /// `elapsed` seconds into the waves.
    mutating func changeLight(to pictures: PaperBoatPictures, elapsed: TimeInterval, at date: Date) {
        let heading = PaperBoatCourse.picture(at: elapsed)
        lastLook = (self.pictures.above[heading], self.pictures.below[heading], date)
        self.pictures = pictures
    }

    /// How faint the boat is at `date`.
    func opacity(at date: Date) -> Double {
        let since = start.map { date.timeIntervalSince($0) } ?? .infinity
        let over = end.map { date.timeIntervalSince($0) } ?? 0
        return min(max(since / (falls ? Self.fallFade : Self.fade), 0), 1) * min(max(1 - over / Self.fade, 0), 1)
    }

    /// The boat on its `course` at `date`, `elapsed` seconds into the waves,
    /// with all that has put it off that course.
    func pose(on course: PaperBoatCourse, elapsed: TimeInterval, ripples: [WaterRipple], at date: Date) -> PaperBoatPose {
        var pose = course.pose(at: elapsed)
        pose.sway(with: ripples, at: date, focal: course.focal)
        if falls, let start {
            let since = max(date.timeIntervalSince(start), 0)
            if since < Self.fall {
                pose.lift += 0.25 * pose.place.y * (1 - since * since / (Self.fall * Self.fall))
            } else {
                // It goes under a little, and bobs back up
                let landed = since - Self.fall
                pose.lift -= 0.4 * pose.size * exp(-landed / 0.5) * sin(2 * .pi * landed / 0.9)
            }
        }
        return pose
    }

    /// What the water's shader is given for the boat to mirror.
    struct Mirrored {
        /// Where the boat is: across, and away from the eye, in camera
        /// heights, half its length, and how high it floats.
        let place: SIMD4<Float>
        let lean: Float
        let opacity: Float
        let picture: Image

        /// For water without a boat.
        static let nothing = Mirrored(
            place: .zero, lean: 0, opacity: 0,
            picture: Image(size: CGSize(width: 1, height: 1)) { _ in }
        )
    }

    /// The boat as the water of `pane` mirrors it at `date`.
    func mirrored(on pane: CGSize, elapsed: TimeInterval, ripples: [WaterRipple], at date: Date) -> Mirrored {
        let course = PaperBoatCourse(on: pane)
        let pose = pose(on: course, elapsed: elapsed, ripples: ripples, at: date)
        return Mirrored(
            place: SIMD4<Float>(SIMD4(pose.place.x, course.focal, pose.size, pose.lift) / pose.place.y),
            lean: Float(pose.lean),
            opacity: Float(opacity(at: date)),
            picture: pictureFromBelow(elapsed: elapsed, at: date)
        )
    }

    private func pictureFromBelow(elapsed: TimeInterval, at date: Date) -> Image {
        let picture = Image(decorative: pictures.below[PaperBoatCourse.picture(at: elapsed)], scale: 1)
        guard let lastLook else { return picture }
        // In step with the boat over the water, from one light to the next
        let share = date.timeIntervalSince(lastLook.at) / Self.fade
        let size = CGSize(width: lastLook.below.width, height: lastLook.below.height)
        return Image(size: size) { context in
            let rect = CGRect(origin: .zero, size: size)
            context.draw(Image(decorative: lastLook.below, scale: 1), in: rect)
            context.opacity = min(max(share, 0), 1)
            context.draw(picture, in: rect)
        }
    }

    /// The ripple it sets off as it falls onto the water, let go at `start`.
    static func splash(on pane: CGSize, elapsed: TimeInterval, start: Date) -> WaterRipple {
        let course = PaperBoatCourse(on: pane)
        let pose = course.pose(at: elapsed)
        return WaterRipple(
            origin: SIMD2(pose.place.x, course.focal) / pose.place.y,
            reach: 0.25 * pose.size / pose.place.y,
            strength: 1.3,
            start: start.addingTimeInterval(fall)
        )
    }
}

/// How the boat lies on the water.
nonisolated struct PaperBoatPose {
    /// Where the middle of the boat would be on level water, in points: across
    /// from the middle of the horizon, and down from it.
    var place: SIMD2<Double>
    /// How high over that it is, in points.
    var lift: Double
    /// Half the boat's length, in points.
    var size: Double
    /// How far its right side is down, in radians.
    var lean: Double

    /// Lets the ripples pass under it: each rocks it, and carries it a little
    /// way along. `focal` is the camera's focal length.
    fileprivate mutating func sway(with ripples: [WaterRipple], at date: Date, focal: Double) {
        // On the water, across and away from the eye, in camera heights
        let spot = SIMD2(place.x, focal) / place.y
        var rocked = SIMD2<Double>.zero
        var carried = SIMD2<Double>.zero
        for ripple in ripples {
            let remaining = ripple.end.timeIntervalSince(date)
            let away = spot - ripple.origin
            let distance = (away * away).sum().squareRoot()
            // From when its waves get there
            let since = date.timeIntervalSince(ripple.start) - distance / (18 * ripple.reach)
            guard remaining > 0, since > 0 else { continue }
            let force = ripple.strength * min(remaining / WaterRipple.fade, 1) / (1 + distance * distance / 0.25)
            let heading = away / max(distance, 0.02)
            rocked += force * exp(-since / 1.1) * sin(2 * .pi * since / 1.15) * heading
            carried += force * since * exp(-since / 1.2) * heading
        }
        // However many they are, it stays upright
        rocked /= (1 + (rocked * rocked).sum()).squareRoot()
        carried /= (1 + (carried * carried).sum()).squareRoot()

        let moved = spot + 0.16 * carried
        size *= spot.y / moved.y
        place = SIMD2(moved.x, 1) * focal / moved.y
        // Those from the side tip it over, and those from the front lift it
        lean += 0.16 * rocked.x
        lift += 0.02 * rocked.y * place.y
    }
}

/// How the boat drifts about on the water of a pane while nothing disturbs it.
nonisolated struct PaperBoatCourse {
    /// The focal length of the water's camera, in points.
    let focal: Double
    /// Half the boat's length in the middle of its course, and how far that is
    /// below the horizon, in points.
    let size: Double
    fileprivate let below: Double
    /// How much nearer it comes, as a share of that, and how far across.
    fileprivate let nearing = Swing(reach: 0.057, period: 113)
    fileprivate let across: [Swing]
    /// How the swell lifts it, in points.
    fileprivate let lifts: [Swing]
    /// How it rocks, in radians.
    fileprivate let leans = [Swing(reach: 0.035, period: 3.7), Swing(reach: 0.02, period: 5.9)]
    /// How it turns: from its first heading at -1 to its last at 1.
    fileprivate static let turn = Swing(reach: 1, period: 47, phase: 1)

    init(on pane: CGSize) {
        let focal = Double(WaterCamera.focal(in: pane))
        // Nearer the eye than where the time is mirrored, and never far from
        // the middle
        let below = 0.70 * Double(pane.height)
        self.focal = focal
        self.below = below
        // As large on the screen whatever the pane's shape, but not too large
        // for it
        size = min(0.17 * focal / 1.373, 85)
        across = [
            Swing(reach: 0.10 * Double(pane.width), period: 170, phase: 0.6),
            Swing(reach: 0.05 * Double(pane.width), period: 61),
        ]
        lifts = WaterWave.all.prefix(WaterWave.swellCount).map { wave in
            let turns = (wave.turn * wave.turn).sum().squareRoot()
            return Swing(
                reach: (wave.steepness * wave.steepness).sum().squareRoot() / turns * below,
                period: 2 * .pi / wave.rate,
                // The wave as it goes by the middle of the course
                phase: wave.phase - wave.turn.y * focal / below + .pi
            )
        }
    }

    /// The boat `elapsed` seconds into the waves.
    fileprivate func pose(at elapsed: TimeInterval) -> PaperBoatPose {
        func sum(_ swings: [Swing]) -> Double {
            swings.reduce(0) { $0 + $1.value(at: elapsed) }
        }
        let nearness = 1 + nearing.value(at: elapsed)
        return PaperBoatPose(
            place: SIMD2(sum(across), below * nearness),
            lift: sum(lifts) * nearness,
            size: size * nearness,
            lean: sum(leans)
        )
    }

    /// Which of its pictures shows the boat `elapsed` seconds into the waves.
    static func picture(at elapsed: TimeInterval) -> Int {
        Int((Double(PaperBoatPictures.headingCount - 1) * (1 + turn.value(at: elapsed)) / 2).rounded())
    }
}

/// Something that goes back and forth on a sine, for good.
nonisolated private struct Swing {
    /// How far it goes either way.
    let reach: Double
    /// Seconds there and back.
    let period: TimeInterval
    /// Where in that it starts, in radians.
    var phase = 0.0

    func value(at elapsed: TimeInterval) -> Double {
        reach * sin(2 * .pi * elapsed / period + phase)
    }

    /// Has `animation` go from one end to the other, back and forth, in step
    /// with water that started at `beginning`.
    func time(_ animation: CAAnimation, beginning: CFTimeInterval) {
        animation.duration = period / 2
        animation.autoreverses = true
        animation.repeatCount = .infinity
        // It starts from the lower end, where it was last before the water did
        let behind = ((phase + .pi / 2) / (2 * .pi)).truncatingRemainder(dividingBy: 1)
        animation.beginTime = beginning - period * (behind < 0 ? behind + 1 : behind)
        // Or it would be gone once the app had left the foreground
        animation.isRemovedOnCompletion = false
        // As often as the water is drawn
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
    }
}

/// Shows the boat over the water, whose horizon is the view's top edge.
struct PaperBoatView: UIViewRepresentable {
    let boat: PaperBoat
    /// The size of the part of the water on the screen, in the middle under
    /// the horizon.
    let pane: CGSize
    /// What the water is drawn for by now as the screen turns: something
    /// between the last `pane` and this.
    let shownPane: CGSize
    let ripples: [WaterRipple]
    /// When the water's waves started. Nil if they hold still.
    let waterStart: Date?
    /// Has the layers put back in step with the water as the app comes back:
    /// the clock that animations go by stops while the device sleeps.
    @Environment(\.scenePhase) private var scenePhase

    func makeUIView(context: Context) -> FloatingView {
        FloatingView(floating: self)
    }

    func updateUIView(_ view: FloatingView, context: Context) {
        view.floating = self
    }

    /// The boat in four layers. The first is the middle of the horizon, and
    /// goes along with the water as the screen turns. The next carries the boat
    /// along its course, another puts it off that as it's disturbed, and fades
    /// it, and the last rocks it and shows it.
    final class FloatingView: UIView {
        var floating: PaperBoatView {
            didSet { change(from: oldValue) }
        }

        private let horizon = CALayer()
        private let course = CALayer()
        private let sway = CALayer()
        private let hull = CALayer()

        /// When the waves started, by the clock that animations go by.
        private var beginning: CFTimeInterval = 0

        init(floating: PaperBoatView) {
            self.floating = floating
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            layer.addSublayer(horizon)
            horizon.addSublayer(course)
            course.addSublayer(sway)
            sway.addSublayer(hull)
            // The middle of the boat on the water is where the layers are
            let bounds = PaperBoatPictures.bounds
            hull.anchorPoint = CGPoint(x: -bounds.minX / bounds.width, y: -bounds.minY / bounds.height)
            change(from: nil)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            withoutActions { horizon.position.x = bounds.midX }
        }

        private func change(from old: PaperBoatView?) {
            let now = Date()
            let beginning = Self.mediaTime(at: floating.waterStart ?? now)
            let isInStep = floating.waterStart == nil || abs(beginning - self.beginning) < 0.02

            withoutActions {
                if old?.pane != floating.pane || old?.waterStart != floating.waterStart || !isInStep {
                    self.beginning = beginning
                    drift()
                    showPictures()
                } else if old?.boat.pictures.above.first !== floating.boat.pictures.above.first {
                    showPictures()
                    changeLight(at: now)
                }
                if old?.pane != floating.pane || old?.ripples != floating.ripples || old?.boat.start != floating.boat.start || !isInStep {
                    disturb(at: now)
                }
                if old?.boat.start != floating.boat.start || old?.boat.end != floating.boat.end {
                    fade(at: now)
                }
                if old?.pane != floating.pane || old?.shownPane != floating.shownPane {
                    turn(at: now)
                }
            }
        }

        /// How far into the waves the water is at `date`, in seconds.
        private func elapsed(at date: Date) -> TimeInterval {
            floating.waterStart.map { max(date.timeIntervalSince($0), 0) } ?? 0
        }

        /// The time `date` is by the clock that animations go by.
        private static func mediaTime(at date: Date) -> CFTimeInterval {
            CACurrentMediaTime() + date.timeIntervalSinceNow
        }

        private func withoutActions(_ changes: () -> Void) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            changes()
            CATransaction.commit()
        }

        /// Sets the boat adrift on its course, or puts it where it starts.
        private func drift() {
            let path = PaperBoatCourse(on: floating.pane)
            let isStill = floating.waterStart == nil
            let pose = path.pose(at: 0)
            let nearness = isStill ? pose.size / path.size : 1
            course.position = isStill ? CGPoint(x: pose.place.x, y: pose.place.y) : CGPoint(x: 0, y: path.below)
            course.setValue(nearness, forKeyPath: "transform.scale")
            hull.position.y = isStill ? -pose.lift / nearness : 0
            hull.setValue(isStill ? pose.lean : 0, forKeyPath: "transform.rotation.z")
            let bounds = PaperBoatPictures.bounds
            hull.bounds.size = CGSize(width: bounds.width * path.size, height: bounds.height * path.size)

            for layer in [course, hull] { layer.removeAllAnimations() }
            guard !isStill else { return }
            /// Adds each of `swings` to what `keyPath` is, `scale` times as far.
            func add(_ swings: [Swing], to layer: CALayer, _ keyPath: String, scale: Double = 1) {
                for (index, swing) in swings.enumerated() {
                    let animation = CABasicAnimation(keyPath: keyPath)
                    animation.fromValue = -scale * swing.reach
                    animation.toValue = scale * swing.reach
                    animation.isAdditive = true
                    // What comes closest to a sine
                    animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.37, 0, 0.63, 1)
                    swing.time(animation, beginning: beginning)
                    layer.add(animation, forKey: "\(keyPath) \(index)")
                }
            }
            add(path.across, to: course, "position.x")
            add([path.nearing], to: course, "position.y", scale: path.below)
            add([path.nearing], to: course, "transform.scale")
            add(path.lifts, to: hull, "position.y", scale: -1)
            add(path.leans, to: hull, "transform.rotation.z")
        }

        /// Turns the boat from one heading to the next, each fading into the
        /// other.
        private func showPictures() {
            let pictures = floating.boat.pictures.above
            hull.contents = pictures[PaperBoatCourse.picture(at: 0)]
            guard floating.waterStart != nil else { return }
            let turning = CAKeyframeAnimation(keyPath: "contents")
            turning.values = pictures
            turning.keyTimes = pictures.indices.map { index in
                // Along a sine as well
                let share = Double(index) / Double(pictures.count - 1)
                return NSNumber(value: acos(1 - 2 * share) / .pi)
            }
            PaperBoatCourse.turn.time(turning, beginning: beginning)
            hull.add(turning, forKey: "contents")
        }

        /// Fades from how the boat looked in its last light to how it does in
        /// the one it's in, in place of its turning.
        private func changeLight(at now: Date) {
            guard let lastLook = floating.boat.lastLook else { return }
            let fading = CABasicAnimation(keyPath: "contents")
            fading.fromValue = lastLook.above
            fading.toValue = floating.boat.pictures.above[PaperBoatCourse.picture(at: elapsed(at: now))]
            fading.duration = PaperBoat.fade
            fading.beginTime = Self.mediaTime(at: lastLook.at)
            hull.add(fading, forKey: "light")
        }

        /// Puts the boat off its course by what disturbs it from `now` on: its
        /// fall, and the ripples.
        private func disturb(at now: Date) {
            let boat = floating.boat
            var ends = floating.ripples.map(\.end)
            if boat.falls, let start = boat.start {
                ends.append(start.addingTimeInterval(PaperBoat.arrival))
            }
            guard let duration = ends.max()?.timeIntervalSince(now), duration > 0 else {
                sway.removeAnimation(forKey: "sway")
                return
            }
            let path = PaperBoatCourse(on: floating.pane)
            let count = Int((60 * duration).rounded(.up))
            let animation = CAKeyframeAnimation(keyPath: "transform")
            animation.values = (0...count).map { step in
                let date = now.addingTimeInterval(duration * Double(step) / Double(count))
                let elapsed = elapsed(at: date)
                let shown = boat.pose(on: path, elapsed: elapsed, ripples: floating.ripples, at: date)
                // From where its course has it, in the measure of that layer
                let undisturbed = path.pose(at: elapsed)
                let nearness = undisturbed.size / path.size
                let moved = (shown.place - undisturbed.place) / nearness
                let lifted = (shown.lift - undisturbed.lift) / nearness
                let size = shown.size / undisturbed.size
                var transform = CATransform3DMakeTranslation(moved.x, moved.y - lifted, 0)
                transform = CATransform3DScale(transform, size, size, 1)
                return NSValue(caTransform3D: CATransform3DRotate(transform, shown.lean - undisturbed.lean, 0, 0, 1))
            }
            animation.duration = duration
            // Not from when it shows, which is a frame later: the water's at it
            // from now on
            animation.beginTime = Self.mediaTime(at: now)
            // As with the swings: the ripples go on in the background too
            animation.isRemovedOnCompletion = false
            sway.add(animation, forKey: "sway")
        }

        /// Has the boat go along as the screen turns: from where it is on the
        /// pane to where the water, drawn for another, has it by `now`. That
        /// isn't left to Core Animation, which would be a frame or two ahead of
        /// what the app draws, and have the boat come off its mirror image.
        private func turn(at now: Date) {
            guard floating.shownPane != floating.pane else {
                horizon.transform = CATransform3DIdentity
                return
            }
            let elapsed = elapsed(at: now)
            func pose(on pane: CGSize) -> PaperBoatPose {
                floating.boat.pose(on: PaperBoatCourse(on: pane), elapsed: elapsed, ripples: floating.ripples, at: now)
            }
            let shown = pose(on: floating.shownPane)
            let own = pose(on: floating.pane)
            let size = shown.size / own.size
            var transform = CATransform3DMakeTranslation(shown.place.x, shown.place.y - shown.lift, 0)
            transform = CATransform3DScale(transform, size, size, 1)
            transform = CATransform3DRotate(transform, shown.lean - own.lean, 0, 0, 1)
            horizon.transform = CATransform3DTranslate(transform, -own.place.x, own.lift - own.place.y, 0)
        }

        /// Fades the boat in as it comes, and out as it's taken off.
        private func fade(at now: Date) {
            let boat = floating.boat
            sway.opacity = boat.end == nil ? 1 : 0
            let duration = boat.end != nil ? PaperBoat.fade : boat.falls ? PaperBoat.fallFade : PaperBoat.fade
            guard boat.end != nil || boat.opacity(at: now) < 1 else { return }
            let fading = CABasicAnimation(keyPath: "opacity")
            fading.fromValue = boat.opacity(at: now)
            fading.duration = duration
            fading.beginTime = Self.mediaTime(at: now)
            sway.add(fading, forKey: "opacity")
        }
    }
}
