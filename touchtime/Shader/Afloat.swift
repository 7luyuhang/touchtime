//
//  Afloat.swift
//  touchtime
//
//  What drifts about on the water of WaterSurface.swift: a paper boat, a lantern
//  with a candle in it, a rubber duck that glows after dark, or a beach ball. Core
//  Animation keeps it adrift, turning and rocking, so the app does no work per
//  frame for that. Its mirror image is up to the water's shader, which is told at
//  each frame where it is by then.
//
//  A finger can take it up and put it down elsewhere: see VesselInHand.swift. What
//  only a ball does is in Ball.swift.
//

import SwiftUI

/// Something that floats: what it looks like, and how it moves.
nonisolated struct Vessel {
    /// The files of how it's seen from over the water, and of how the water
    /// sees it from below, at one heading after another.
    let aboveName: String
    let belowName: String
    let headingCount: Int
    /// How many there are in the latter, if that's more of them.
    var belowCount: Int?
    /// What a picture in them takes up around the middle of it on the water, in
    /// half widths of it.
    let aboveBounds: CGRect
    let belowBounds: CGRect
    /// How far its far side goes on over the water behind that middle, in half
    /// widths of it. It doesn't if that's down in the water.
    var depth = 1.0
    /// The file of where the water hides it in those from over that, if they show
    /// what's under water as well. Nil if it lies on the water.
    var waterlineName: String?
    /// How many times as bright as it would be it's shown, and how much of the
    /// sky's colors it takes on.
    var gain: Float = 1
    var colorfulness: Float = 1
    /// The lamp in it. Nil if there's none.
    var lamp: VesselLamp?

    /// Half its width, as a share of the pane's, and in points at the most.
    let size: Double
    let largestSize: Double
    /// Seconds in which it falls onto the water, from how high, as a share of
    /// how far below the horizon it is, and how much it bobs then, in half
    /// widths of it, and how many seconds that takes it there and back.
    let fall: TimeInterval
    let fallHeight: Double
    let bobbing: Double
    var bobPeriod: TimeInterval = 0.9
    /// How far it has tipped over by the time it's on the water, in radians.
    var tumble = 0.0
    /// The rings it sets off there: the size of what would set off each, in half
    /// widths of it, how strong it is, and how many seconds later it comes.
    var rings: [(reach: Double, strength: Double, delay: TimeInterval)] = [(0.25, 1.3, 0)]
    /// How it goes up and down by itself, in half widths of it.
    var bobs: [Swing] = []
    /// How it rocks, in radians, and how high over the middle of it on the water
    /// that is which stays put as it does, in half widths of it.
    let leans: [Swing]
    var pivot = 0.0
    /// How far ripples carry it along, in camera heights, and rock it, in radians,
    /// next to how strong they are.
    var sway = (carried: 0.16, rocked: 0.16)
    /// How it turns: from its first heading at -1 to its last at 1.
    var turn = Swing.still
    /// Seconds in which it rolls over once, if it's a ball. That doesn't turn, and
    /// has no headings: from one picture of it to the next, it has rolled a little
    /// further.
    var roll: TimeInterval?

    var isBall: Bool { roll != nil }
    /// Whether it sits in the water, which hides some of it, rather than on that.
    var isInWater: Bool { isBall || waterlineName != nil }

    /// A boat folded from a sheet of white paper. Its headings go from nearly
    /// side on, every three quarters of a degree, to the left tip a third of a
    /// right angle nearer.
    static let paperBoat = Vessel(
        aboveName: "PaperBoatAbove",
        belowName: "PaperBoatBelow",
        headingCount: 37,
        aboveBounds: CGRect(x: -1.05, y: -0.74, width: 2.1, height: 1),
        belowBounds: CGRect(x: -1.05, y: -0.74, width: 2.1, height: 1),
        size: 0.17,
        largestSize: 85,
        fall: 0.45,
        fallHeight: 0.25,
        bobbing: 0.4,
        leans: [Swing(reach: 0.035, period: 3.7), Swing(reach: 0.02, period: 5.9)],
        turn: Swing(reach: 1, period: 47, phase: 1)
    )

    /// Thin paper around four posts on a board, which keeps it steadier than the
    /// boat. Its headings go, nearly a degree at a time, from 20° off the front
    /// until one of its corners is there.
    static let lantern = Vessel(
        aboveName: "LanternAbove",
        belowName: "LanternBelow",
        headingCount: 27,
        aboveBounds: CGRect(x: -1.46, y: -2.10, width: 2.92, height: 2.96),
        belowBounds: CGRect(x: -1.46, y: -2.76, width: 2.92, height: 2.86),
        lamp: VesselLamp(height: 0.95, isCandle: true),
        size: 0.105,
        largestSize: 56,
        fall: 0.38,
        fallHeight: 0.14,
        bobbing: 0.26,
        leans: [Swing(reach: 0.022, period: 4.3), Swing(reach: 0.014, period: 6.7)],
        turn: Swing(reach: 1, period: 67, phase: 0.4)
    )

    /// It's light and round, and never quite still. It sits in the water, and
    /// throws that up as it falls in. Its headings go, little more than a degree
    /// at a time, from nearly side on to nearly face to face.
    static let duck = Vessel(
        aboveName: "DuckAbove",
        belowName: "DuckBelow",
        headingCount: 52,
        aboveBounds: CGRect(x: -1.3, y: -1.7333, width: 2.4444, height: 2.3333),
        belowBounds: CGRect(x: -1.3, y: -2.03, width: 2.4444, height: 2.6667),
        depth: 0,
        waterlineName: "DuckWaterline",
        gain: 1.7,
        colorfulness: 0.5,
        lamp: VesselLamp(height: 0.62, isCandle: false),
        size: 0.11,
        largestSize: 56,
        fall: 0.42,
        fallHeight: 0.42,
        bobbing: 0.5,
        bobPeriod: 0.72,
        tumble: -0.13,
        // One as it goes in, and a finer one as it comes up again
        rings: [(0.26, 1.7, 0), (0.15, 0.9, 0.43)],
        bobs: [Swing(reach: 0.030, period: 2.6)],
        leans: [Swing(reach: 0.045, period: 2.9), Swing(reach: 0.025, period: 4.7, phase: 2)],
        turn: Swing(reach: 1, period: 64)
    )

    /// Thin vinyl full of air. It's so light that it goes further than anything
    /// else. It rocks a whole number of times as it rolls over once, so that it all
    /// begins again with the next.
    static let ball = Vessel(
        aboveName: "BallAbove",
        belowName: "BallBelow",
        headingCount: 48,
        belowCount: 96,
        aboveBounds: BallInWater.bounds,
        belowBounds: BallInWater.bounds,
        depth: 0,
        gain: 1.45,
        colorfulness: 0.5,
        size: 0.13,
        largestSize: 66,
        fall: 0.53,
        fallHeight: 0.37,
        bobbing: 0.55,
        bobPeriod: 0.72,
        rings: [(0.26, 1.6, 0), (0.15, 0.8, 0.42)],
        bobs: [Swing(reach: 0.018, period: 2.1), Swing(reach: 0.011, period: 3.4, phase: 2)],
        leans: [Swing(reach: 0.055, period: 150.0 / 35), Swing(reach: 0.040, period: 150.0 / 22, phase: 2)],
        pivot: BallInWater.middle,
        sway: (carried: 0.22, rocked: 0.30),
        roll: 150
    )

    /// Which of its headings it's at `elapsed` seconds into the waves, or of
    /// `count` that go evenly from its first to its last.
    func heading(at elapsed: TimeInterval, of count: Int? = nil) -> Int {
        Int((Double((count ?? headingCount) - 1) * (1 + turn.value(at: elapsed)) / 2).rounded())
    }

    /// Which of `count` pictures it looks like then, if it `leans` that far.
    func picture(of count: Int, at elapsed: TimeInterval, leaning lean: Double) -> Int {
        isBall ? BallPictures.index(at: lean, of: count) : heading(at: elapsed, of: count)
    }

    /// Whether `ripple` moves it. A ball would be carried off by its own.
    func isMoved(by ripple: WaterRipple) -> Bool {
        !ripple.isFaint && !(isBall && ripple.isFromItem)
    }
}

/// A lamp in something that floats, which shows through that.
nonisolated struct VesselLamp {
    /// How high over the water its light comes from, in half widths of what
    /// it's in.
    let height: Double
    /// Whether it's a candle, which flickers, and burns by day as well. If not,
    /// it's a night light, which comes on by itself as it gets dark.
    let isCandle: Bool

    /// How bright it is in pictures, next to the light of an hour as dim as
    /// `dimness`: the eye takes in the more of it, the less there is besides. At
    /// 0 it's off.
    func strength(in dimness: Double) -> Double {
        isCandle ? 0.26 + 0.74 * dimness : haze(in: dimness)
    }

    /// How much of its light there is to see in the air, from 0 to 1.
    func haze(in dimness: Double) -> Double {
        guard !isCandle else { return dimness }
        let share = max((dimness - 0.3) / 0.7, 0)
        return share * share * (3 - 2 * share)
    }

    /// How its flame is `elapsed` seconds into the waves. Nil if it's not a candle.
    func flame(at elapsed: TimeInterval) -> Flame? {
        isCandle ? Flicker.flame(at: elapsed) : nil
    }
}

/// Something's time on the water.
nonisolated struct Afloat {
    let item: WaterItem
    private(set) var pictures: VesselPictures
    /// Whether it's seen close up, and stays in the middle.
    let isCloseUp: Bool
    /// How it looked, from over the water and from below, when its light last
    /// changed, how bright it was in the latter, how much there was of its lamp's
    /// light in the air, and when that was. Nil once that's faded.
    var lastLook: (above: VesselPicture, below: VesselPicture, exposureBelow: Double, haze: Double, at: Date)?
    /// When it came. Nil once it's come to rest.
    var start: Date?
    /// Whether it's let go right above the water then, or just fades in on it.
    var falls = false
    /// When it was taken off again.
    var end: Date?
    /// Where a finger last put it, as shares of the pane's size, across from
    /// the middle and down from the horizon, and how many seconds into the
    /// waves that was. Nil until one has.
    var spot: (place: SIMD2<Double>, elapsed: TimeInterval)?
    /// The finger's hold on it. Nil unless one has it.
    var hold: VesselHold?
    /// How it falls, from when it's let go until it's come to rest.
    var fall: VesselFall?
    /// How much further a ball has rolled to the right than by itself, in radians,
    /// once all that it has been put through is over.
    var rolled = 0.0

    var vessel: Vessel { item.vessel }

    /// Seconds until it's come to rest, its lamp on.
    static let arrival: TimeInterval = 4
    /// Seconds in which it fades out, and in as well unless it falls.
    static let fade: TimeInterval = 0.4
    /// Seconds in which it shows up if it does.
    static let fallFade: TimeInterval = 0.2
    /// Seconds from its fall until its lamp comes on, and until it's on all the
    /// way.
    private static let lighting: ClosedRange<TimeInterval> = 0.8...2

    /// It comes to the water of `pane` at `start`.
    init(_ item: WaterItem, pictures: VesselPictures, isCloseUp: Bool, on pane: CGSize, start: Date, falls: Bool) {
        self.item = item
        self.pictures = pictures
        self.isCloseUp = isCloseUp
        self.start = start
        self.falls = falls
        guard falls else { return }
        if vessel.isBall {
            fall = VesselFall(tossedOnto: course(on: pane), start: start)
        } else {
            fall = VesselFall(of: vessel, from: SIMD3(0, 0, vessel.fallHeight), start: start)
        }
    }

    /// Has it go over to the light it's in on `pictures`, from `date` on,
    /// `elapsed` seconds into the waves.
    mutating func changeLight(
        to pictures: VesselPictures, on pane: CGSize, elapsed: TimeInterval, ripples: [WaterRipple], at date: Date
    ) {
        let lean = pose(on: course(on: pane), elapsed: elapsed, ripples: ripples, at: date).lean, last = self.pictures
        func look(of pictures: [VesselPicture]) -> VesselPicture {
            pictures[vessel.picture(of: pictures.count, at: elapsed, leaning: lean)]
        }
        lastLook = (look(of: last.above), look(of: last.below), last.exposureBelow, last.haze, date)
        self.pictures = pictures
    }

    /// How faint it is at `date`.
    func opacity(at date: Date) -> Double {
        let since = start.map { date.timeIntervalSince($0) } ?? .infinity
        let over = end.map { date.timeIntervalSince($0) } ?? 0
        return min(max(since / (falls ? Self.fallFade : Self.fade), 0), 1) * min(max(1 - over / Self.fade, 0), 1)
    }

    /// When its lamp is on all the way. Nil if it has been from the start, or
    /// there's none.
    var litDate: Date? {
        guard vessel.lamp != nil, falls, let start else { return nil }
        return start.addingTimeInterval(vessel.fall + Self.lighting.upperBound)
    }

    /// How far its lamp is on by `date`: from 0, or without one, to 1.
    func lit(at date: Date) -> Double {
        guard vessel.lamp != nil else { return 0 }
        guard let litDate else { return 1 }
        let left = litDate.timeIntervalSince(date) / (Self.lighting.upperBound - Self.lighting.lowerBound)
        let share = min(max(1 - left, 0), 1)
        return share * share * (3 - 2 * share)
    }

    /// The course it's on over the water of `pane`.
    func course(on pane: CGSize) -> VesselCourse {
        var course = VesselCourse(of: vessel, on: pane, isCloseUp: isCloseUp)
        if hold != nil {
            course.stop()
        } else if let spot {
            course.move(to: spot.place, at: spot.elapsed)
        }
        return course
    }

    /// How it lies on its `course` at `date`, `elapsed` seconds into the waves,
    /// with all that has put it off that course.
    func pose(on course: VesselCourse, elapsed: TimeInterval, ripples: [WaterRipple], at date: Date) -> VesselPose {
        if let hold { return hold.pose(on: course, at: date) }
        var pose = course.pose(at: elapsed)
        pose.lean += rolled
        pose.sway(with: ripples, as: vessel, at: date, focal: course.focal)
        if let fall {
            let since = max(date.timeIntervalSince(fall.start), 0)
            pose.move(by: fall.offset(after: since), on: course.pane)
            pose.lean += fall.lean(after: since)
            // It goes under a little, and bobs back up
            let landed = max(since - fall.duration, 0), fallen = min(since / fall.duration, 1)
            pose.rise -= fall.force * vessel.bobbing * pose.size
                * exp(-landed / 0.5) * sin(2 * .pi * landed / vessel.bobPeriod)
            pose.lean += fall.force * vessel.tumble
                * fallen * exp(-landed / 0.8) * cos(2 * .pi * landed / 1.05)
        }
        return pose
    }

    /// What the water's shader is given of it to mirror.
    struct Mirrored {
        /// Where it is: across, and away from the eye, in camera heights, half
        /// its width, and how high it floats.
        let place: SIMD4<Float>
        let lean: Float
        /// How far its far side goes on over the water, in half widths of it.
        let depth: Float
        /// What the picture takes up around there, in half widths of it, and
        /// what the one beside it does.
        let bounds: CGRect
        let cover: CGRect
        /// How many times as bright as it would be it's mirrored, and how much
        /// brighter than that half its width to the right of the middle, as it's seen.
        let shine: Float
        let slant: Float
        let opacity: Float
        /// It as the water sees it. Where it's faint, that's the left half, and
        /// the right half is what it's in front of.
        let picture: Image

        /// For water with nothing on it.
        static let nothing = Mirrored(
            place: .zero, lean: 0, depth: 0, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            cover: CGRect(x: 0, y: 0, width: 1, height: 1), shine: 0, slant: 0, opacity: 0,
            picture: Image(size: CGSize(width: 1, height: 1)) { _ in }
        )
    }

    /// It as the water of `pane` mirrors it at `date`.
    func mirrored(on pane: CGSize, elapsed: TimeInterval, ripples: [WaterRipple], at date: Date) -> Mirrored {
        let course = course(on: pane)
        let pose = pose(on: course, elapsed: elapsed, ripples: ripples, at: date)
        let lit = lit(at: date)
        /// Seen from that high up, next to nothing would come back of white
        /// paper, or of the light of a lamp.
        func shine(exposure: Double, haze: Double) -> Double {
            (3.5 + 6.5 * lit * haze) / exposure
        }
        let ownShine = shine(exposure: pictures.exposureBelow, haze: pictures.haze)
        let lastShine = lastLook.map { shine(exposure: $0.exposureBelow, haze: $0.haze) } ?? ownShine
        let flame = vessel.lamp?.flame(at: elapsed)
        // The flame fades what's on the screen, and the water adds up light
        let brightness = pow(flame?.brightness ?? 1, 2.2)
        let opacity = Float(opacity(at: date))
        return Mirrored(
            place: SIMD4<Float>(SIMD4(pose.place.x, course.focal, pose.size, pose.height) / pose.place.y),
            // A ball does so in its pictures
            lean: vessel.isBall ? 0 : Float(pose.lean),
            depth: Float(vessel.depth),
            bounds: vessel.belowBounds,
            cover: coverBounds,
            shine: Float((lastShine + (ownShine - lastShine) * relit(at: date)) * (1 - lit + lit * brightness)),
            slant: Float(0.14 * lit * (flame?.lean ?? 0)),
            opacity: opacity,
            picture: pictureFromBelow(of: pose, elapsed: elapsed, at: date, besideCover: opacity < 1)
        )
    }

    /// How far it has gone over to the light it's in by `date`.
    private func relit(at date: Date) -> Double {
        guard let lastLook else { return 1 }
        return min(max(date.timeIntervalSince(lastLook.at) / Self.fade, 0), 1)
    }

    /// In step with what's shown of it over the water in `pose`: from one light to
    /// the next, and as its lamp comes on. What it's in front of there is on the
    /// right of it, as large, if that's to be `besideCover`.
    private func pictureFromBelow(
        of pose: VesselPose, elapsed: TimeInterval, at date: Date, besideCover: Bool
    ) -> Image {
        let lit = lit(at: date), relit = relit(at: date)
        func layers(of look: VesselPicture, share: Double) -> [(picture: CGImage, share: Double)] {
            [(look.plain, share * (1 - lit)), (look.lit ?? look.plain, share * lit)]
        }
        var shown = lastLook.map { layers(of: $0.below, share: 1 - relit) } ?? []
        if vessel.isBall {
            // It rolls from the one into the next
            let (last, next, share) = BallPictures.neighbors(of: pose.lean, in: pictures.below.count)
            shown += layers(of: pictures.below[last], share: relit * (1 - share))
            shown += layers(of: pictures.below[next], share: relit * share)
        } else {
            shown += layers(of: pictures.below[vessel.heading(at: elapsed)], share: relit)
        }
        shown.removeAll { $0.share <= 0 }
        guard shown.count > 1 || besideCover else { return Image(decorative: shown[0].picture, scale: 1) }

        let frame = CGRect(x: 0, y: 0, width: shown[0].picture.width, height: shown[0].picture.height)
        return Image(size: CGSize(width: (besideCover ? 2 : 1) * frame.width, height: frame.height)) { context in
            if besideCover {
                drawCover(in: frame.offsetBy(dx: frame.width, dy: 0), of: context, pose: pose, elapsed: elapsed)
            }
            // Each covers up what's below it, which leaves all their shares
            var sum = 0.0
            for layer in shown {
                sum += layer.share
                context.opacity = layer.share / sum
                context.draw(Image(decorative: layer.picture, scale: 1), in: frame)
            }
        }
    }

    /// What the picture of what it's in front of takes up around the middle of
    /// it, in half widths of it: it needs some room to lean.
    private var coverBounds: CGRect { vessel.aboveBounds.insetBy(dx: -0.25, dy: -0.25) }

    /// Draws all that `pose` has over the water, for what it's in front of, into
    /// `frame`.
    private func drawCover(in frame: CGRect, of context: GraphicsContext, pose: VesselPose, elapsed: TimeInterval) {
        let bounds = coverBounds, lines = pictures.waterlines, raised = pose.rise / pose.size
        let line = vessel.isBall ? BallInWater.waterline(raised: raised)
            : lines.isEmpty ? nil : lines[vessel.heading(at: elapsed, of: lines.count)]
        var context = context
        context.clip(to: Path(frame))
        context.translateBy(x: frame.minX, y: frame.minY)
        context.scaleBy(x: frame.width / bounds.width, y: frame.height / bounds.height)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        if let line {
            // As level as the water, however it leans itself
            let dry = VesselPictures.dryRegion(over: line, from: -8)
            context.clip(to: Path(dry).offsetBy(dx: 0, dy: raised + pose.clearance))
        }
        // A ball's outline stays the same
        if !vessel.isBall {
            context.rotate(by: .radians(pose.lean))
        }
        let picture = vessel.picture(of: pictures.above.count, at: elapsed, leaning: pose.lean)
        context.draw(Image(decorative: pictures.above[picture].plain, scale: 1), in: vessel.aboveBounds)
    }

    /// The ripple it sets off on the water of `pane` as it falls onto that, bobs
    /// there or is taken up at `date`, `elapsed` seconds into the waves. `reach` is
    /// the size of what would set that off, in half widths of it.
    func ripple(
        on pane: CGSize, elapsed: TimeInterval, ripples: [WaterRipple],
        reach: Double = 0.25, strength: Double, at date: Date
    ) -> WaterRipple {
        let course = course(on: pane)
        let pose = pose(on: course, elapsed: elapsed, ripples: ripples, at: date)
        var ripple = WaterRipple(
            origin: SIMD2(pose.place.x, course.focal) / pose.place.y,
            reach: reach * pose.size / pose.place.y,
            strength: strength,
            start: date
        )
        ripple.isFromItem = true
        return ripple
    }
}

/// How something lies on the water.
nonisolated struct VesselPose {
    /// Where the middle of it would be on level water, in points: across from
    /// the middle of the horizon, and down from it.
    var place: SIMD2<Double>
    /// How high over that the water is there, in points, and how high it is over
    /// the water itself.
    var lift: Double
    var rise: Double
    /// Half its width, in points.
    var size: Double
    /// How far its right side is down, in radians: of a ball, how far it has rolled
    /// to the right.
    var lean: Double

    /// How high it is over where it would be on level water, in points.
    var height: Double { lift + rise }

    /// How far down from the water the rest of it shows as well, in half widths
    /// of it: out of the water there's nothing to hide of it, however it hangs.
    var clearance: Double { 1.5 * min(max(rise / size - 0.2, 0) / 0.2, 1) }

    /// Where it is, whatever the size of the `pane`: as shares of that, across
    /// from its middle and down from the horizon, and how high over the water,
    /// in camera heights.
    func spot(on pane: SIMD2<Double>) -> SIMD3<Double> {
        SIMD3(place / pane, height / place.y)
    }

    /// Moves it by `way`, in that measure.
    mutating func move(by way: SIMD3<Double>, on pane: SIMD2<Double>) {
        let spot = spot(on: pane) + way
        let nearness = spot.y * pane.y / place.y
        size *= nearness
        lift *= nearness
        place = SIMD2(spot.x, spot.y) * pane
        rise = spot.z * place.y - lift
    }

    /// Lets the ripples pass under it: each rocks it, and carries it a little
    /// way along, as it does `vessel`. `focal` is the camera's focal length.
    fileprivate mutating func sway(with ripples: [WaterRipple], as vessel: Vessel, at date: Date, focal: Double) {
        // On the water, across and away from the eye, in camera heights
        let spot = SIMD2(place.x, focal) / place.y
        var rocked = SIMD2<Double>.zero
        var carried = SIMD2<Double>.zero
        for ripple in ripples where vessel.isMoved(by: ripple) {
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

        let moved = spot + vessel.sway.carried * carried
        size *= spot.y / moved.y
        place = SIMD2(moved.x, 1) * focal / moved.y
        // Those from the side tip it over, and those from the front lift it
        lean += vessel.sway.rocked * rocked.x
        lift += 0.02 * rocked.y * place.y
    }
}

/// How something drifts about on the water of a pane while nothing disturbs it.
nonisolated struct VesselCourse: Equatable {
    /// The size of the pane, in points.
    let pane: SIMD2<Double>
    /// The focal length of the water's camera, in points.
    let focal: Double
    /// Half its width in the middle of the course it comes on, and how far that
    /// is below the horizon, in points. Anywhere else it's larger the nearer it
    /// is.
    let size: Double
    let below: Double
    /// How far it reaches to either side, and down, in half widths of it.
    private let breadth: Double
    private let depth: Double
    /// The middle of its course, in points: across from the middle of the
    /// horizon, and down from it.
    fileprivate private(set) var middle: SIMD2<Double>
    /// How far across it goes, in points, and how much nearer, as a share of how
    /// far below the horizon the middle is.
    fileprivate private(set) var across: [Swing]
    fileprivate private(set) var nearing: [Swing]
    /// How the swell lifts it where it's that large, and how it goes up and down
    /// in that, in points.
    fileprivate private(set) var lifts: [Swing] = []
    fileprivate private(set) var bobs: [Swing]
    /// How it rocks, in radians, and how many seconds it takes to roll over once. Nil
    /// if it doesn't.
    fileprivate private(set) var leans: [Swing]
    fileprivate private(set) var roll: TimeInterval?

    /// The course it comes on. Close up it only turns and rocks in the middle, or
    /// it would be out of line with what's around it.
    init(of vessel: Vessel, on pane: CGSize, isCloseUp: Bool) {
        let focal = Double(WaterCamera.focal(in: pane))
        // Nearer the eye than where the time is mirrored, and never far from
        // the middle
        let below = 0.70 * Double(pane.height)
        self.pane = SIMD2(Double(pane.width), Double(pane.height))
        self.focal = focal
        self.below = below
        // As large on the screen whatever the pane's shape, but not too large
        // for it
        let size = min(vessel.size * focal / 1.373, vessel.largestSize)
        self.size = size
        breadth = max(Double(-vessel.aboveBounds.minX), Double(vessel.aboveBounds.maxX))
        depth = Double(vessel.aboveBounds.maxY)
        middle = SIMD2(0, below)
        across = isCloseUp ? [] : [
            Swing(reach: 0.10 * Double(pane.width), period: 170, phase: 0.6),
            Swing(reach: 0.05 * Double(pane.width), period: 61),
        ]
        nearing = isCloseUp ? [] : [Swing(reach: 0.057, period: 113)]
        bobs = vessel.bobs.map { Swing(reach: $0.reach * size, period: $0.period, phase: $0.phase) }
        leans = vessel.leans
        roll = vessel.roll
        rideSwell()
    }

    /// Has it drift about near `spot` from then on, where it is `elapsed` seconds
    /// into the waves. That's in shares of the pane's size, across from the
    /// middle and down from the horizon.
    mutating func move(to spot: SIMD2<Double>, at elapsed: TimeInterval) {
        func reach(_ swings: [Swing]) -> Double { swings.reduce(0) { $0 + $1.reach } / 2 }
        let place = kept(spot * pane)
        let way = reach(across), nearness = reach(nearing)
        // Put down at an edge, it only goes back and forth from there
        middle.y = min(max(place.y, rows.lowerBound / (1 - nearness)), rows.upperBound / (1 + nearness))
        let side = max(side(at: middle.y) - way, 0)
        middle.x = min(max(place.x, -side), side)
        across = across.map { $0.halved(at: (place.x - middle.x) / way, elapsed: elapsed) }
        nearing = nearing.map { $0.halved(at: (place.y / middle.y - 1) / nearness, elapsed: elapsed) }
        rideSwell()
    }

    /// Has it hang still. The water doesn't get to it in a hand.
    mutating func stop() {
        across = []
        nearing = []
        lifts = []
        bobs = []
        leans = []
        roll = nil
    }

    /// How far below the horizon it can be put, in points: near enough to be
    /// made out, and far enough for all of it to show.
    private var rows: ClosedRange<Double> {
        0.30 * pane.y...min(0.84 * pane.y, (pane.y - 8) / (1 + depth * size / below))
    }

    /// How far to either side of the middle it can be put there.
    private func side(at row: Double) -> Double {
        max(pane.x / 2 - breadth * size * row / below - 4, 0)
    }

    /// Where it can be put that's the nearest to `place`, in points.
    func kept(_ place: SIMD2<Double>) -> SIMD2<Double> {
        let row = min(max(place.y, rows.lowerBound), rows.upperBound)
        let side = side(at: row)
        return SIMD2(min(max(place.x, -side), side), row)
    }

    /// Has the swell lift it the way it does in the middle of its course.
    private mutating func rideSwell() {
        let spot = SIMD2(middle.x, focal) / middle.y
        lifts = WaterWave.all.prefix(WaterWave.swellCount).map { wave in
            let turns = (wave.turn * wave.turn).sum().squareRoot()
            return Swing(
                reach: (wave.steepness * wave.steepness).sum().squareRoot() / turns * below,
                period: 2 * .pi / wave.rate,
                // The wave as it goes by there
                phase: wave.phase - (wave.turn * spot).sum() + .pi
            )
        }
    }

    /// How it lies there `elapsed` seconds into the waves.
    func pose(at elapsed: TimeInterval) -> VesselPose {
        func sum(_ swings: [Swing]) -> Double {
            swings.reduce(0) { $0 + $1.value(at: elapsed) }
        }
        let place = SIMD2(middle.x + sum(across), middle.y * (1 + sum(nearing)))
        let nearness = place.y / below
        return VesselPose(
            place: place, lift: sum(lifts) * nearness, rise: sum(bobs) * nearness, size: size * nearness,
            lean: lean(at: elapsed)
        )
    }

    /// How far it leans there, or has rolled, in radians.
    func lean(at elapsed: TimeInterval) -> Double {
        leans.reduce(roll.map { 2 * .pi * elapsed / $0 } ?? 0) { $0 + $1.value(at: elapsed) }
    }
}

/// Something that goes back and forth on a sine, for good.
nonisolated struct Swing: Equatable {
    /// How far it goes either way.
    let reach: Double
    /// Seconds there and back.
    let period: TimeInterval
    /// Where in that it starts, in radians.
    var phase = 0.0

    static let still = Swing(reach: 0, period: 1)

    func value(at elapsed: TimeInterval) -> Double {
        reach * sin(2 * .pi * elapsed / period + phase)
    }

    /// The same half as far, and at `share` of that `elapsed` seconds in, from
    /// one end at -1 to the other at 1.
    func halved(at share: Double, elapsed: TimeInterval) -> Swing {
        Swing(
            reach: reach / 2,
            period: period,
            phase: asin(min(max(share, -1), 1)) - 2 * .pi * elapsed / period
        )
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
        animation.preferredFrameRateRange = .calm
    }
}

nonisolated extension CAFrameRateRange {
    /// As often as the water is drawn while nothing disturbs it.
    static var calm: CAFrameRateRange { CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30) }
}

extension CALayer {
    /// Adds each of `swings` to what `keyPath` is, `scale` times as far, in step
    /// with water that started at `beginning`.
    func swing(_ swings: [Swing], _ keyPath: String, scale: Double = 1, beginning: CFTimeInterval) {
        for (index, swing) in swings.enumerated() {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = -scale * swing.reach
            animation.toValue = scale * swing.reach
            animation.isAdditive = true
            // What comes closest to a sine
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.37, 0, 0.63, 1)
            swing.time(animation, beginning: beginning)
            add(animation, forKey: "\(keyPath) \(index)")
        }
    }
}

/// Shows it over the water, whose horizon is the view's top edge.
struct AfloatView: UIViewRepresentable {
    let afloat: Afloat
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

    /// What floats in a few layers. The first is the middle of the horizon, and
    /// goes along with the water as the screen turns. The next carries it along
    /// its course, and another puts it off that, by what disturbs the water or as
    /// a hand has it somewhere else, and fades it. In there one has it do what it
    /// does by itself, as it rises out of the water, falls and tips over, and the
    /// last rocks it.
    ///
    /// In that it's shown the way it is without its lamp, and on top of that by the
    /// light of that. As the flame of a candle goes one way or another, more of its
    /// light gets to one side and less to the other: that's laid over it for each
    /// way, as strong as it has gone that way. Where some of it is under water,
    /// there's a mask around what it does by itself, of all that's over the water.
    ///
    /// The glow in the air around the lamp isn't for that mask, so it goes along on
    /// its own, behind the rest. It flickers as the light of a candle does, each in
    /// a layer that keeps it faint until the lamp is on.
    ///
    /// A ball is rolled over by the layer that rocks it, whatever has it do so, and
    /// goes from one picture to the next as it does. The line of light around it is
    /// in front of it.
    final class FloatingView: UIView {
        var floating: AfloatView {
            didSet { change(from: oldValue) }
        }

        private let horizon = CALayer()
        private let course = CALayer()
        private let sway = CALayer()
        private let body = CALayer()
        private let heave = CALayer()
        private let hull = CALayer()

        private let plain = CALayer()
        private let lamplight = CALayer()
        private let lit = CALayer()
        /// For each way its flame goes. None if it has no candle.
        private let shifts: [CALayer]

        private let airHeave = CALayer()
        private let airHull = CALayer()
        private let air = CALayer()
        private let halo = CALayer()
        /// The same glow in front of it, only while a night light comes on.
        private let ember = CALayer()

        /// What's over the water: all that's well above it, and the rest of it,
        /// down to the waterline, which changes as the thing turns.
        private let dry = CALayer()
        private let clear = CALayer()
        private let surface = CAShapeLayer()
        /// The line of light along that. Nil unless it's a ball.
        private let meniscus: Meniscus?
        /// The drops it has last thrown up.
        private var splash: SplashDrops?

        /// How high `clear` is while it floats, in half widths of it: past the top
        /// of it, however it leans.
        private static let headroom = 2.6

        /// When the waves started, by the clock that animations go by.
        private var beginning: CFTimeInterval = 0
        /// The course it's on.
        private var path: VesselCourse

        init(floating: AfloatView) {
            let vessel = floating.afloat.vessel
            self.floating = floating
            path = floating.afloat.course(on: floating.pane)
            meniscus = vessel.isBall ? Meniscus() : nil
            shifts = vessel.lamp?.isCandle == true ? Flame.Way.allCases.map { _ in CALayer() } : []
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            layer.addSublayer(horizon)
            horizon.addSublayer(course)
            course.addSublayer(sway)
            sway.addSublayer(airHeave)
            airHeave.addSublayer(airHull)
            airHull.addSublayer(air)
            air.addSublayer(halo)
            sway.addSublayer(body)
            body.addSublayer(heave)
            heave.addSublayer(hull)
            hull.addSublayer(plain)
            hull.addSublayer(lamplight)
            for layer in [lit] + shifts { lamplight.addSublayer(layer) }
            sway.addSublayer(ember)
            ember.opacity = 0
            if vessel.isInWater {
                clear.backgroundColor = CGColor(gray: 0, alpha: 1)
                // It's only the top of it that goes up
                clear.anchorPoint = CGPoint(x: 0.5, y: 1)
                dry.addSublayer(clear)
                dry.addSublayer(surface)
                body.mask = dry
            }
            if let meniscus {
                sway.addSublayer(meniscus.layer)
            }
            // What it leans about is where the last of the layers is
            let bounds = vessel.aboveBounds
            for layer in [plain, lit] + shifts {
                layer.anchorPoint = CGPoint(
                    x: -bounds.minX / bounds.width, y: (-bounds.minY - vessel.pivot) / bounds.height
                )
            }
            // What's in there comes out the same if each fades by itself, or nearly
            for layer in [lamplight, air] {
                layer.allowsGroupOpacity = false
            }
            change(from: nil)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            withoutActions { horizon.position.x = bounds.midX }
        }

        private func change(from old: AfloatView?) {
            let now = Date()
            let beginning = Self.mediaTime(at: floating.waterStart ?? now)
            let isInStep = floating.waterStart == nil || abs(beginning - self.beginning) < 0.02
            let startsOver = old?.pane != floating.pane || old?.waterStart != floating.waterStart || !isInStep
            let isRelit = old?.afloat.pictures.above.first?.plain !== floating.afloat.pictures.above.first?.plain
            let path = floating.afloat.course(on: floating.pane)
            let isBall = floating.afloat.vessel.isBall

            withoutActions {
                if startsOver {
                    self.beginning = beginning
                } else if isRelit, isBall {
                    leaveLight()
                }
                if startsOver || path != self.path {
                    self.path = path
                    drift()
                    // Which picture of it a ball is at goes by that
                    if isBall, !startsOver, !isRelit { showPictures() }
                }
                if startsOver {
                    layOut()
                    showPictures()
                    burn(at: now)
                } else if isRelit {
                    showPictures()
                    burn(at: now)
                    if !isBall { changeLight(at: now) }
                } else if old?.afloat.start != floating.afloat.start {
                    burn(at: now)
                }
                if startsOver || isRelit {
                    meniscus?.shine(in: floating.afloat.pictures.light, over: startsOver ? 0 : Afloat.fade)
                }
                if startsOver || old?.ripples != floating.ripples || (isBall && isRelit)
                    || old?.afloat.hold != floating.afloat.hold || old?.afloat.fall != floating.afloat.fall {
                    disturb(at: now)
                }
                if old?.pane != floating.pane || old?.afloat.fall != floating.afloat.fall {
                    throwUpDrops(insteadOf: old, at: now)
                }
                if old?.afloat.start != floating.afloat.start || old?.afloat.end != floating.afloat.end {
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

        /// Sets it adrift on its course, or puts it where it starts.
        private func drift() {
            let isStill = floating.waterStart == nil
            let pose = path.pose(at: 0)
            let place = isStill ? pose.place : path.middle
            let nearness = place.y / path.below
            let hulls = [hull, airHull]
            // What only the water lifts
            let level = [dry, meniscus?.layer].compactMap(\.self)
            course.position = CGPoint(x: place.x, y: place.y)
            course.setValue(nearness, forKeyPath: "transform.scale")
            for layer in hulls {
                layer.position.y = -floating.afloat.vessel.pivot * path.size - (isStill ? pose.height / nearness : 0)
                layer.setValue(floating.afloat.rolled + (isStill ? pose.lean : 0), forKeyPath: "transform.rotation.z")
            }
            for layer in level {
                layer.position.y = isStill ? -pose.lift / nearness : 0
            }

            for layer in [course] + level + hulls { layer.removeAllAnimations() }
            guard !isStill else { return }
            course.swing(path.across, "position.x", beginning: beginning)
            course.swing(path.nearing, "position.y", scale: place.y, beginning: beginning)
            course.swing(path.nearing, "transform.scale", scale: nearness, beginning: beginning)
            for layer in hulls {
                layer.swing(path.lifts + path.bobs, "position.y", scale: -1, beginning: beginning)
                layer.swing(path.leans, "transform.rotation.z", beginning: beginning)
            }
            for layer in level {
                layer.swing(path.lifts, "position.y", scale: -1, beginning: beginning)
            }
            guard let roll = path.roll else { return }
            let rolling = CABasicAnimation(keyPath: "transform.rotation.z")
            rolling.fromValue = 0
            rolling.toValue = 2 * Double.pi
            rolling.isAdditive = true
            rolling.duration = roll
            rolling.repeatCount = .infinity
            rolling.beginTime = beginning
            // As with the swings
            rolling.isRemovedOnCompletion = false
            rolling.preferredFrameRateRange = .calm
            hull.add(rolling, forKey: "roll")
        }

        /// Makes it as large as it is in the middle of the course it comes on,
        /// and has its candle flicker.
        private func layOut() {
            let vessel = floating.afloat.vessel
            let bounds = vessel.aboveBounds
            for layer in [plain, lit] + shifts {
                layer.bounds.size = CGSize(width: bounds.width * path.size, height: bounds.height * path.size)
            }

            for layer in [plain, lit, halo, surface] + shifts { layer.removeAllAnimations() }
            cut()
            meniscus?.layOut(for: path.size, beginning: floating.waterStart == nil ? nil : beginning)
            guard let lamp = vessel.lamp else { return }
            for (layer, width) in [(halo, 9.0), (ember, 4.6)] {
                layer.contents = Flicker.halo
                layer.bounds.size = CGSize(width: width * path.size, height: width * path.size)
                layer.position.y = -lamp.height * path.size
            }
            guard lamp.isCandle else { return }
            for layer in [lit, halo] {
                flicker(layer, "opacity") { $0.brightness }
            }
            let size = path.size
            flicker(halo, "position.x") { 0.4 * size * $0.lean }
            for (way, layer) in zip(Flame.Way.allCases, shifts) {
                flicker(layer, "opacity") { $0.share(of: way) * $0.brightness }
            }
        }

        /// Has `keyPath` of `layer` go by what it is with the flame of its candle.
        private func flicker(_ layer: CALayer, _ keyPath: String, by value: (Flame) -> Double) {
            layer.setValue(value(Flicker.flame(at: 0)), forKeyPath: keyPath)
            guard floating.waterStart != nil else { return }
            layer.add(Flicker.animation(of: keyPath, beginning: beginning, by: value), forKey: keyPath)
        }

        /// Has the water hide what's under it, at each of its headings.
        private func cut() {
            let vessel = floating.afloat.vessel, size = path.size
            let lines = vessel.isBall ? [BallInWater.waterline()] : floating.afloat.pictures.waterlines
            guard !lines.isEmpty else { return }
            let low = -0.5
            let regions = lines.map { VesselPictures.dryRegion(over: $0, from: low, size: size) }
            let sides = regions[0].boundingBox
            // No higher than it needs to be, and `disturb` has it go up with what
            // it's for: all of it counts as changed as that drifts, and behind the
            // time it would have the system work out the glass again every frame
            clear.bounds.size = CGSize(width: sides.width, height: Self.headroom * size)
            clear.position = CGPoint(x: sides.midX, y: (low + 0.1) * size)
            surface.path = regions[vessel.heading(at: 0, of: regions.count)]
            guard floating.waterStart != nil, regions.count > 1 else { return }
            surface.add(turning("path", through: regions), forKey: "path")
        }

        /// Turns it from one heading to the next, each fading into the other, or has
        /// it do so as it rolls over.
        private func showPictures() {
            let pictures = floating.afloat.pictures.above
            guard !floating.afloat.vessel.isBall else { return showRolling(pictures.map(\.plain)) }
            show(pictures.map(\.plain), in: plain)
            show(pictures.compactMap(\.lit), in: lit)
            for (index, layer) in shifts.enumerated() {
                show(pictures.map { $0.shifts[index] }, in: layer)
            }
        }

        /// Goes through `pictures` as a ball rolls over by itself.
        private func showRolling(_ pictures: [CGImage]) {
            let path = path, rolled = floating.afloat.rolled
            plain.contents = pictures[BallPictures.index(at: rolled + path.lean(at: 0), of: pictures.count)]
            plain.removeAnimation(forKey: "contents")
            guard floating.waterStart != nil, let roll = path.roll, let rolling = BallPictures.turning(
                through: pictures, as: { rolled + path.lean(at: $0) }, every: roll, beginning: beginning
            ) else { return }
            plain.add(rolling, forKey: "contents")
        }

        private func show(_ pictures: [CGImage], in layer: CALayer) {
            guard !pictures.isEmpty else { return }
            layer.contents = pictures[floating.afloat.vessel.heading(at: 0)]
            guard floating.waterStart != nil else { return }
            layer.add(turning("contents", through: pictures), forKey: "contents")
        }

        /// Has `keyPath` go through `values` as it turns, from its first heading to
        /// its last.
        private func turning(_ keyPath: String, through values: [Any]) -> CAAnimation {
            let turning = CAKeyframeAnimation(keyPath: keyPath)
            turning.values = values
            turning.keyTimes = values.indices.map { index in
                // Along a sine as well
                let share = Double(index) / Double(values.count - 1)
                return NSNumber(value: acos(1 - 2 * share) / .pi)
            }
            floating.afloat.vessel.turn.time(turning, beginning: beginning)
            return turning
        }

        /// Fades from how it looked in its last light to how it does in the one
        /// it's in, in place of its turning.
        private func changeLight(at now: Date) {
            let afloat = floating.afloat
            guard let lastLook = afloat.lastLook else { return }
            func fade(_ layer: CALayer, _ keyPath: String, from old: Any?, to new: Any?) {
                let fading = CABasicAnimation(keyPath: keyPath)
                fading.fromValue = old
                fading.toValue = new
                fading.duration = Afloat.fade
                fading.beginTime = Self.mediaTime(at: lastLook.at)
                layer.add(fading, forKey: "light")
            }
            let look = afloat.pictures.above[afloat.vessel.heading(at: elapsed(at: now))]
            fade(plain, "contents", from: lastLook.above.plain, to: look.plain)
            guard look.lit != nil else { return }
            fade(lit, "contents", from: lastLook.above.lit, to: look.lit)
            for (index, layer) in shifts.enumerated() {
                fade(layer, "contents", from: lastLook.above.shifts[index], to: look.shifts[index])
            }
            // While its lamp is still coming on, `burn` sees to that
            if afloat.lit(at: now) == 1 {
                fade(air, "opacity", from: Self.airOpacity(in: lastLook.haze), to: air.opacity)
            }
        }

        /// Has a ball fade from how it looks until now to how it will in the light
        /// it's in. It can roll over a good deal meanwhile, in the one as in the
        /// other.
        private func leaveLight() {
            guard let lastLook = floating.afloat.lastLook else { return }
            let last = CALayer()
            last.anchorPoint = plain.anchorPoint
            last.bounds = plain.bounds
            last.contents = plain.contents
            last.opacity = 0
            for key in plain.animationKeys() ?? [] {
                plain.animation(forKey: key).map { last.add($0, forKey: key) }
            }
            // Under any that's still on its way out
            hull.insertSublayer(last, above: plain)

            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                self?.withoutActions { last.removeFromSuperlayer() }
            }
            let fading = CABasicAnimation(keyPath: "opacity")
            fading.fromValue = 1
            fading.duration = Afloat.fade
            fading.beginTime = Self.mediaTime(at: lastLook.at)
            last.add(fading, forKey: "light")
            CATransaction.commit()
        }

        /// How strong the glow in the air is with that much of it there.
        private static func airOpacity(in haze: Double) -> Float {
            Float(0.42 * haze)
        }

        /// Has its lamp on, or come on as it's yet to from `now` on.
        private func burn(at now: Date) {
            let afloat = floating.afloat, haze = afloat.pictures.haze
            air.opacity = Self.airOpacity(in: haze)
            guard let duration = afloat.litDate?.timeIntervalSince(now), duration > 0 else { return }
            let count = Int((30 * duration).rounded(.up))
            /// Has `layer` be as strong as `opacity` has it by how far it's on.
            func light(_ layer: CALayer, _ opacity: (Double) -> Double) {
                let lighting = CAKeyframeAnimation(keyPath: "opacity")
                lighting.values = (0...count).map { step in
                    opacity(afloat.lit(at: now.addingTimeInterval(duration * Double(step) / Double(count))))
                }
                lighting.duration = duration
                lighting.beginTime = Self.mediaTime(at: now)
                layer.add(lighting, forKey: "lighting")
            }
            light(lamplight) { $0 }
            light(air) { Double(Self.airOpacity(in: haze)) * $0 }
            guard afloat.vessel.lamp?.isCandle == false else { return }
            // A bulb is orange before it's white, and from how it looks without
            // its light to how it does by that there's only gray
            light(ember) { 2.2 * haze * $0 * (1 - $0) }
        }

        /// Puts it off its course by what disturbs it from `now` on: the hand
        /// it's in, or its fall and the ripples.
        private func disturb(at now: Date) {
            let afloat = floating.afloat, isBall = afloat.vessel.isBall
            var ends = floating.ripples.filter(afloat.vessel.isMoved).map(\.end)
            if let fall = afloat.fall {
                ends.append(fall.end)
            }
            if afloat.hold != nil {
                ends = [now.addingTimeInterval(VesselHold.settling)]
            }
            let heaves = [heave, airHeave, ember]
            let duration = ends.max()?.timeIntervalSince(now) ?? 0
            guard duration > 0 else {
                for layer in [sway, dry, clear] + heaves {
                    layer.transform = CATransform3DIdentity
                    layer.removeAnimation(forKey: "disturbance")
                }
                if isBall { roll(through: [], at: now) }
                return
            }
            let count = Int((60 * duration).rounded(.up))
            var swayed: [CATransform3D] = [], heaved: [CATransform3D] = []
            var opened: [CATransform3D] = [], stretched: [CATransform3D] = []
            var rolled: [BallRoll] = []
            for step in 0...count {
                let date = now.addingTimeInterval(duration * Double(step) / Double(count))
                let elapsed = elapsed(at: date)
                let shown = afloat.pose(on: path, elapsed: elapsed, ripples: floating.ripples, at: date)
                // From where its course has it, in the measure of that layer
                let undisturbed = path.pose(at: elapsed)
                let nearness = undisturbed.size / path.size
                let moved = (shown.place - undisturbed.place) / nearness
                let size = shown.size / undisturbed.size
                let lifted = (shown.lift - size * undisturbed.lift) / nearness
                let transform = CATransform3DMakeTranslation(moved.x, moved.y - lifted, 0)
                swayed.append(CATransform3DScale(transform, size, size, 1))
                // And what it does by itself there
                let risen = (shown.rise / size - undisturbed.rise) / nearness
                let tipped = shown.lean - undisturbed.lean
                heaved.append(CATransform3DRotate(
                    CATransform3DMakeTranslation(0, -risen, 0), isBall ? 0 : tipped, 0, 0, 1
                ))
                opened.append(CATransform3DMakeTranslation(0, shown.clearance * path.size, 0))
                // That takes the top of the mask down, and it has to go up with it
                let higher = max(risen, 0) / path.size + shown.clearance
                stretched.append(CATransform3DMakeScale(1, 1 + higher / Self.headroom, 1))
                if isBall {
                    rolled.append(BallRoll(lean: shown.lean, tipped: tipped, raised: risen / path.size))
                }
            }
            for (layers, transforms) in [
                ([sway], swayed), (heaves, heaved), ([dry], opened), ([clear], stretched),
            ] {
                let values = transforms.map { NSValue(caTransform3D: $0) }
                for layer in layers {
                    // In a hand it stays like that until it's let go
                    layer.transform = afloat.hold != nil ? transforms[count] : CATransform3DIdentity
                    disturb(layer, "transform", through: values, for: duration, from: now)
                }
            }
            if isBall { roll(through: rolled, for: duration, at: now) }
        }

        /// Has `keyPath` of `layer` go through `values`, evenly over so many seconds
        /// from `now` on.
        private func disturb(
            _ layer: CALayer, _ keyPath: String, through values: [Any], isAdditive: Bool = false,
            for duration: TimeInterval, from now: Date
        ) {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = values
            animation.isAdditive = isAdditive
            animation.duration = duration
            // Not from when it shows, which is a frame later: the water's at it
            // from now on
            animation.beginTime = Self.mediaTime(at: now)
            // As with the swings: the ripples go on in the background too
            animation.isRemovedOnCompletion = false
            layer.add(animation, forKey: "disturbance")
        }

        /// A ball at some moment while something disturbs it: how far it has rolled,
        /// how much of that isn't by itself, and how much higher it lies in the water
        /// than by itself, in half widths of it.
        private struct BallRoll {
            let lean: Double
            let tipped: Double
            let raised: Double
        }

        /// Rolls a ball as something disturbs it: evenly over so many seconds from
        /// `now` on it's as each of `steps` has it. It goes through its pictures as it
        /// does, and the water meets it the further up the deeper it lies in that.
        private func roll(through steps: [BallRoll], for duration: TimeInterval = 0, at now: Date) {
            let afloat = floating.afloat, pictures = afloat.pictures.above.map(\.plain), path = path
            let lines = [surface, meniscus?.line].compactMap(\.self)
            for layer in [hull, plain] + lines { layer.removeAnimation(forKey: "disturbance") }
            /// Where the water meets it, and what there is to see of it over that.
            func edges(raised: Double) -> [CGPath] {
                let line = BallInWater.waterline(raised: raised), edge = CGMutablePath()
                edge.addLines(between: line, transform: CGAffineTransform(scaleX: path.size, y: path.size))
                return [VesselPictures.dryRegion(over: line, from: -0.5, size: path.size), edge]
            }
            // In a hand it stays like that until it's let go
            let held = afloat.hold == nil ? nil : steps.last
            if let held {
                hull.setValue(held.lean, forKeyPath: "transform.rotation.z")
                plain.contents = pictures[BallPictures.index(at: held.lean, of: pictures.count)]
            }
            for (layer, path) in zip(lines, edges(raised: held?.raised ?? 0)) { layer.path = path }
            guard duration > 0 else { return }

            let rolled = held?.lean ?? afloat.rolled
            disturb(
                hull, "transform.rotation.z", through: steps.map { $0.tipped - rolled }, isAdditive: true,
                for: duration, from: now
            )
            let rest = elapsed(at: now) + duration, rate = Double(steps.count - 1) / duration
            BallPictures.passing(
                through: pictures, as: steps.map(\.lean),
                thenBy: path.roll == nil || floating.waterStart == nil ? nil : { rolled + path.lean(at: rest + $0) },
                rate: rate, from: Self.mediaTime(at: now)
            ).map { plain.add($0, forKey: "disturbance") }
            // Most of what disturbs it only has it roll
            guard steps.contains(where: { abs($0.raised) > 0.002 }) else { return }
            let shapes = steps.map { edges(raised: $0.raised) }
            for (index, layer) in lines.enumerated() {
                disturb(layer, "path", through: shapes.map { $0[index] }, for: duration, from: now)
            }
        }

        /// Has it throw up drops once it falls into the water, if it's one that
        /// goes in, but not as it would have in `old` if it was caught before
        /// that.
        private func throwUpDrops(insteadOf old: AfloatView?, at now: Date) {
            if old?.pane != floating.pane {
                // Those in the air go too: they're where it was on the last pane
                horizon.sublayers = [course]
            } else if let last = old?.afloat.fall, last.landing > now {
                splash?.remove()
            }
            let afloat = floating.afloat
            guard afloat.vessel.isInWater, floating.waterStart != nil,
                  let fall = afloat.fall, fall.landing > now else { return }
            meniscus?.come(after: Self.mediaTime(at: fall.landing))
            let landed = afloat.pose(
                on: path, elapsed: elapsed(at: fall.landing), ripples: floating.ripples, at: fall.landing
            )
            // Around the layer that takes it along its course, not in there: in a hand
            // it's off that, and it can be taken up again while they still fly
            splash = SplashDrops(
                around: course,
                at: CGPoint(x: landed.place.x, y: landed.place.y - landed.lift),
                size: landed.size,
                force: fall.force,
                color: afloat.pictures.light.dropColor(by: afloat.pictures.haze * afloat.lit(at: fall.landing)),
                time: Self.mediaTime(at: fall.landing)
            )
        }

        /// Has it go along as the screen turns: from where it is on the pane to
        /// where the water, drawn for another, has it by `now`. That isn't left
        /// to Core Animation, which would be a frame or two ahead of what the
        /// app draws, and have it come off its mirror image.
        private func turn(at now: Date) {
            guard floating.shownPane != floating.pane else {
                horizon.transform = CATransform3DIdentity
                return
            }
            let afloat = floating.afloat
            let elapsed = elapsed(at: now)
            func pose(on pane: CGSize) -> VesselPose {
                afloat.pose(on: afloat.course(on: pane), elapsed: elapsed, ripples: floating.ripples, at: now)
            }
            let shown = pose(on: floating.shownPane)
            let own = pose(on: floating.pane)
            let size = shown.size / own.size
            var transform = CATransform3DMakeTranslation(shown.place.x, shown.place.y - shown.height, 0)
            transform = CATransform3DScale(transform, size, size, 1)
            // A ball doesn't lean about where it is on the water
            if !afloat.vessel.isBall {
                transform = CATransform3DRotate(transform, shown.lean - own.lean, 0, 0, 1)
            }
            horizon.transform = CATransform3DTranslate(transform, -own.place.x, own.height - own.place.y, 0)
        }

        /// Fades it in as it comes, and out as it's taken off.
        private func fade(at now: Date) {
            let afloat = floating.afloat
            sway.opacity = afloat.end == nil ? 1 : 0
            let duration = afloat.end == nil && afloat.falls ? Afloat.fallFade : Afloat.fade
            guard afloat.end != nil || afloat.opacity(at: now) < 1 else { return }
            let fading = CABasicAnimation(keyPath: "opacity")
            fading.fromValue = afloat.opacity(at: now)
            fading.duration = duration
            fading.beginTime = Self.mediaTime(at: now)
            sway.add(fading, forKey: "opacity")
        }
    }
}
