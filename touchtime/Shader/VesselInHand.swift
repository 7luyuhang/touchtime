//
//  VesselInHand.swift
//  touchtime
//
//  How a finger takes up what floats on the water of WaterSurface.swift,
//  carries it about, and lets it fall back onto the water somewhere else.
//

import SwiftUI

extension Afloat {
    /// Whether a finger at `point` of `pane` is on it, or right next to it.
    func isWithinReach(
        of point: CGPoint, on pane: CGSize, elapsed: TimeInterval, ripples: [WaterRipple], at date: Date
    ) -> Bool {
        let pose = pose(on: course(on: pane), elapsed: elapsed, ripples: ripples, at: date)
        let middle = CGPoint(x: pane.width / 2 + pose.place.x, y: pose.place.y - pose.height)
        guard !vessel.isBall else {
            return hypot(point.x - middle.x, point.y - middle.y + vessel.pivot * pose.size) < pose.size + 12
        }
        let bounds = vessel.aboveBounds
        return CGRect(
            x: middle.x + bounds.minX * pose.size,
            y: middle.y + bounds.minY * pose.size,
            width: bounds.width * pose.size,
            height: bounds.height * pose.size
        )
        .insetBy(dx: -12, dy: -12)
        .contains(point)
    }

    /// Has a finger at `point` of `pane` take it up. It `swings` as it's carried
    /// then, and slides on as it's let go.
    mutating func takeUp(
        with finger: SpatialEventCollection.Event.ID, at point: CGPoint, swings: Bool,
        on pane: CGSize, elapsed: TimeInterval, ripples: [WaterRipple], date: Date
    ) {
        let course = course(on: pane)
        let pose = pose(on: course, elapsed: elapsed, ripples: ripples, at: date)
        hold = VesselHold(of: vessel, as: pose, on: course, by: finger, at: point, swings: swings, date: date)
        fall = nil
    }

    /// The finger that has it is at `point` of `pane` by `date`.
    mutating func carry(to point: CGPoint, on pane: CGSize, at date: Date) {
        let course = course(on: pane)
        hold?.carry(to: point, on: course, at: date)
    }

    /// The finger lets go of it. It falls onto the water from there, and drifts
    /// about where it comes down from then on.
    mutating func letGo(on pane: CGSize, elapsed: TimeInterval, ripples: [WaterRipple], at date: Date) {
        guard let hold else { return }
        let held = hold.pose(on: course(on: pane), at: date)
        let size = SIMD2(Double(pane.width), Double(pane.height))
        let place = held.spot(on: size), speed = hold.speed(at: date)
        var tilt = hold.tilt(at: date)
        let flight = vessel.isBall ? BallFlight(turning: tilt.speed, going: speed.x * size.x / held.size) : nil

        // It goes on a little the way it went, and a ball some more
        let most = vessel.isBall ? 0.5 : 0.3
        var way = VesselFall(of: vessel, from: place, flight: flight, start: date).sliding * speed
        way *= most / max((way * way).sum().squareRoot(), most)
        spot = (SIMD2(place.x, place.y) + way, elapsed)
        self.hold = nil
        fall = nil

        let landed = pose(on: course(on: pane), elapsed: elapsed, ripples: ripples, at: date)
        tilt.lean = held.lean - landed.lean
        let fall = VesselFall(
            of: vessel, from: place - landed.spot(on: size), tilt: tilt, flight: flight, start: date
        )
        self.fall = fall
        if vessel.isBall {
            // It rolls on from how the hand had it
            rolled = (rolled + tilt.lean - fall.lean(after: 0)).remainder(dividingBy: 2 * .pi)
        }
    }
}

/// A finger's hold on something.
nonisolated struct VesselHold: Equatable {
    let finger: SpatialEventCollection.Event.ID
    /// Whether it swings as it's carried.
    private let swings: Bool
    /// When the finger took it up, and when it was last heard of.
    private let start: Date
    private var heard: Date
    /// Where the finger has it, from the middle of it on the water, in half
    /// widths of it, and how high over that it holds it, in camera heights.
    private let grip: SIMD2<Double>
    private let height: Double
    /// `Vessel.pivot` of it, and how it hangs once it's still, in radians: upright,
    /// or for a ball, as it has rolled in the picture of it that's the closest.
    private let pivot: Double
    private let rest: Double
    /// Where that puts it, as `VesselPose.spot` has it, and how far from there
    /// it was as it was taken up.
    private var spot = SIMD3<Double>.zero
    private var slack = SIMD3<Double>.zero
    /// How high the water was that it was taken up from, in camera heights.
    private let water: Double
    /// How fast it goes, in shares of the pane's size a second.
    private var speed = SIMD2<Double>.zero
    private var tilt: VesselTilt

    /// Seconds until it hangs still once the finger does.
    static let settling: TimeInterval = 1.5
    /// How high it's held, in camera heights, and how high at the most if it's
    /// caught as it falls.
    private static let height = 0.10
    private static let largestHeight = 0.20
    /// How it comes up to there.
    private static let rising = Spring(response: 0.3, dampingRatio: 0.7)
    /// Seconds without a word from the finger after which it has stopped.
    private static let pause: TimeInterval = 0.05
    /// Seconds over which its speed is taken: it's heard of at uneven times.
    private static let smoothing: TimeInterval = 0.04

    /// `finger` takes up `vessel`, which lies as `pose` has it, at `point` of the
    /// pane of its `course`.
    init(
        of vessel: Vessel, as pose: VesselPose, on course: VesselCourse,
        by finger: SpatialEventCollection.Event.ID, at point: CGPoint, swings: Bool, date: Date
    ) {
        self.finger = finger
        self.swings = swings
        start = date
        heard = date
        water = pose.lift / pose.place.y
        let raised = pose.height / pose.place.y
        height = min(max(raised, Self.height), Self.largestHeight)
        // From the middle of it as it's seen, and down to the water from there
        let place = SIMD2(point.x - course.pane.x / 2, point.y)
        var grip = (place - pose.place + SIMD2(0, pose.height)) / pose.size
        grip.y -= min(raised, Self.largestHeight) * course.below / course.size
        self.grip = grip
        pivot = vessel.pivot
        rest = vessel.isBall ? BallPictures.closest(to: pose.lean, of: vessel.headingCount) : 0
        tilt = VesselTilt(lean: (pose.lean - rest).remainder(dividingBy: 2 * .pi))
        spot = spot(under: point, on: course)
        slack = pose.spot(on: course.pane) - self.pose(on: course, at: date).spot(on: course.pane)
    }

    /// The finger is at `point` of the pane of its `course` by `date`.
    mutating func carry(to point: CGPoint, on course: VesselCourse, at date: Date) {
        let last = spot
        spot = spot(under: point, on: course)
        guard swings else { return }

        let seconds = max(date.timeIntervalSince(heard), 0.0001)
        let share = exp(-seconds / Self.smoothing)
        let lastSpeed = speed(at: date)
        let moved = SIMD2(spot.x - last.x, spot.y - last.y)
        let speed = share * lastSpeed + (1 - share) / seconds * moved
        tilt = tilt(at: date)
        tilt.swing(with: speed.x - lastSpeed.x)
        self.speed = speed
        heard = date
    }

    /// Where it is with the finger at `point`. All of it stays on the screen,
    /// and it only goes as far out on the water as it can be put down. With the
    /// finger higher up than that, it's lifted higher instead.
    private func spot(under point: CGPoint, on course: VesselCourse) -> SIMD3<Double> {
        // Half its width, as a share of how far below the horizon it is
        let size = course.size / course.below
        let row = course.kept(SIMD2(0, point.y / (1 + grip.y * size))).y
        let place = course.kept(SIMD2(point.x - course.pane.x / 2 - grip.x * size * row, row))
        let higher = max(row * (1 + grip.y * size) - point.y, 0) / row
        return SIMD3(place / course.pane, height + higher)
    }

    /// How fast it goes at `date`, in shares of the pane's size a second.
    func speed(at date: Date) -> SIMD2<Double> {
        date.timeIntervalSince(heard) > Self.pause ? .zero : speed
    }

    /// How it hangs from the finger at `date`, if that isn't heard of before.
    func tilt(at date: Date) -> VesselTilt {
        let since = max(date.timeIntervalSince(heard), 0)
        var tilt = tilt.after(min(since, Self.pause))
        guard since > Self.pause else { return tilt }
        tilt.swing(with: -speed.x)
        return tilt.after(since - Self.pause)
    }

    /// How it lies in the hand at `date`, over the pane of its `course`.
    func pose(on course: VesselCourse, at date: Date) -> VesselPose {
        let place = SIMD2(spot.x, spot.y) * course.pane
        let size = course.size * place.y / course.below
        let lean = tilt(at: date).lean
        var pose = VesselPose(place: place, lift: 0, rise: spot.z * place.y, size: size, lean: rest + lean)
        // It turns about the finger: `held` is where that has it, from what it
        // leans about as it's seen
        let held = grip + SIMD2(0, height * course.below / course.size + pivot)
        pose.place.x -= size * (held.x * cos(lean) - held.y * sin(lean) - held.x)
        pose.rise += size * (held.x * sin(lean) + held.y * cos(lean) - held.y)

        let risen = Self.rising.value(target: 1.0, time: max(date.timeIntervalSince(start), 0))
        pose.move(by: (1 - risen) * slack, on: course.pane)
        // Or the water would be another height on it all at once
        pose.lift = (1 - risen) * water * pose.place.y
        pose.rise -= pose.lift
        return pose
    }
}

/// How something hangs in the air. It swings with the finger it hangs from, and
/// comes to rest as a pendulum does.
nonisolated struct VesselTilt: Equatable {
    /// How far its right side is down, in radians, and how fast that goes.
    var lean = 0.0
    private(set) var speed = 0.0

    private static let spring = Spring(response: 0.6, dampingRatio: 0.35)

    init(lean: Double = 0) {
        self.lean = lean
    }

    /// What it hangs from goes faster by `change` all at once, in widths of the
    /// pane a second: it lags behind.
    mutating func swing(with change: Double) {
        speed = min(max(speed + 1.3 * change, -4), 4)
    }

    /// How it hangs that many seconds on.
    func after(_ seconds: TimeInterval) -> VesselTilt {
        var tilt = self
        Self.spring.update(value: &tilt.lean, velocity: &tilt.speed, target: 0, deltaTime: seconds)
        return tilt
    }
}

/// How something falls onto the water, let go in the air.
nonisolated struct VesselFall: Equatable {
    let start: Date
    /// How far it's off its course then, as `VesselPose.spot` has it, and what
    /// it leans more than it will on the water.
    let offset: SIMD3<Double>
    let tilt: VesselTilt
    /// How it goes on from there, if it's a ball. Nil if it isn't.
    let flight: BallFlight?
    /// Seconds until it's on the water.
    let duration: TimeInterval
    /// How hard it comes down, next to something that's only just come.
    let force: Double

    /// Seconds from then until it has come to rest.
    static let resting: TimeInterval = 3.5

    /// `vessel` is let go at `start`, that far off its course.
    init(
        of vessel: Vessel, from offset: SIMD3<Double>, tilt: VesselTilt = VesselTilt(), flight: BallFlight? = nil,
        start: Date
    ) {
        self.start = start
        self.offset = offset
        self.tilt = tilt
        self.flight = flight
        // It can be let go before it's even out of the water
        let share = (max(offset.z, 0.01) / vessel.fallHeight).squareRoot()
        // From high up it would take too long
        duration = min(vessel.fall * share, 0.8)
        force = min(share, 1.4)
    }

    /// A ball is tossed onto the water at `start`, to where its `course` has it.
    init(tossedOnto course: VesselCourse, start: Date) {
        let toss = BallFlight.toss
        self.start = start
        offset = course.size * SIMD3(toss.from.x / course.pane.x, 0, toss.from.y / course.below)
        tilt = VesselTilt()
        flight = toss.flight
        duration = toss.time
        force = 1
    }

    /// When it's on the water, and when it's come to rest there.
    var landing: Date { start.addingTimeInterval(duration) }
    var end: Date { landing.addingTimeInterval(Self.resting) }

    /// Seconds in which it would go as far as it still does over the water, at the
    /// pace it's let go with.
    var sliding: TimeInterval { flight == nil ? 0.25 : BallFlight.sliding(for: duration) }

    /// How far it's still off its course `since` it was let go.
    func offset(after since: TimeInterval) -> SIMD3<Double> {
        if let flight { return offset * flight.left(after: since, of: duration) }
        let slid = exp(-since / sliding), fallen = min(since / duration, 1)
        return offset * SIMD3(slid, slid, 1 - fallen * fallen)
    }

    /// What it leans then that it won't once it has come to rest.
    func lean(after since: TimeInterval) -> Double {
        if let flight { return -flight.rollLeft(after: since, of: duration) }
        return tilt.after(since).lean
    }
}
