//
//  Climb.swift
//  touchtime
//
//  The way up through the clouds, and back down to the water. One swipe down the screen has
//  the lens rise into the sky until it's over them, and another has it come down again. It
//  goes along with the finger until it's clear that it's a swipe, and the rest of the way by
//  itself. Up there, a tap drives the clouds apart.
//

import Metal
import SwiftUI

@Observable
final class Climb {
    /// The lens, for the water to be looked at with.
    let lens = WaterLens()
    /// Whether there are clouds to see: from when it leaves the water until it's back.
    private(set) var showsClouds = false
    /// Which end it's at, or on its way to: over the clouds, or at the water.
    private(set) var isUp = false
    /// Draws the clouds, once it's ready to.
    private(set) var painter: AloftPainter?

    /// How far up it is, from 0 at the water to 1 over the clouds, and how much further it
    /// gets in a second.
    @ObservationIgnored private var rise = 0.0
    @ObservationIgnored private var speed = 0.0
    /// Whether it's somewhere between the two ends.
    @ObservationIgnored private var isUnderway = false
    /// What it follows when it goes by itself: that goes on at a steady pace.
    @ObservationIgnored private var ahead = 0.0
    @ObservationIgnored private var grip: Grip?
    /// How long the clouds have been going by, in seconds, and how far the lens has come over
    /// them, in kilometers.
    @ObservationIgnored private var time: Double
    @ObservationIgnored private var gone: Double
    @ObservationIgnored private var last: Date?
    /// What drives the clouds apart, from the first on.
    @ObservationIgnored private var gusts: [AloftGust] = []
    /// Gets the painter ready.
    @ObservationIgnored private var making: Task<AloftPainter?, Never>?
    /// Whether nothing is to move: the clouds don't go by, and one end gives way to the other.
    @ObservationIgnored var isStill = false {
        didSet { if isStill != oldValue { (unsettled, gusts) = (Self.settling, []) } }
    }
    /// How many pictures of them there are yet to come then: it takes a few to make a good one.
    @ObservationIgnored private var unsettled = Climb.settling
    /// Whether it's to be felt as well.
    @ObservationIgnored var isFelt = true
    /// Has it drawn.
    @ObservationIgnored var changed: () -> Void = {}

    /// What a finger does with it.
    private struct Grip {
        /// How far up it was when that took it, and how far up that would have it.
        let start: Double
        var goal: Double
        /// Whether either way will do for a swipe.
        let isEither: Bool
        /// How far the finger has come in a way that will do, in points.
        var way: CGFloat = 0
    }

    /// How far a finger has to come for a swipe, in points, or would have come this many
    /// seconds after it let go.
    private static let swipe: CGFloat = 48
    private static let flick = 0.15
    /// How it follows the finger, and how it goes on by itself.
    private static let holding = Spring(response: 0.20, dampingRatio: 1)
    private static let going = Spring(response: 1.15, dampingRatio: 1)
    /// How much of the way it goes in a second by itself: slow enough to see the clouds
    /// come, and to be in them for a while.
    private static let pace = 0.42
    /// How far it would rise for a finger that's drawn all the way down the screen.
    private static let gain = 1.15
    /// Where it goes into the clouds, and where it comes out of them.
    private static let marks = [0.44, 0.69]
    /// How close it is to an end when it's there: no more than a part of a pixel off.
    private static let close = 0.00005
    private static let settling = 50
    private static let fading = Animation.easeInOut(duration: 0.5)

    init() {
        // It begins at one of the places that are nice to look at, as if it had been up there before
        gone = [600, 1000, 1560, 2200, 3080, 3560, 4280, 4520].randomElement() ?? 600
        time = gone / AloftMoment(time: 0, gone: 0, rise: 1).pace
    }

    // MARK: Getting it ready

    /// Has what it takes to draw the clouds.
    func prepare() async {
        guard painter == nil else { return }
        let making = making ?? Task.detached(priority: .userInitiated) { () -> AloftPainter? in
            guard let device = MTLCreateSystemDefaultDevice(), let library = device.makeDefaultLibrary() else { return nil }
            return AloftPainter(device: device, library: library)
        }
        self.making = making
        let made = await making.value
        self.making = nil
        if painter == nil { painter = made }
    }

    // MARK: A finger

    /// Whether it turns round for a swipe down the screen by `way`, or up if that's below 0.
    /// Down pulls the sky down with it, and up pushes that back. Where it has come to rest
    /// over the clouds there's nothing left to pull down, and either will do.
    func turns(by way: CGFloat) -> Bool {
        isUp ? way < 0 || !isUnderway : way > 0
    }

    /// A finger has taken hold of the sky.
    func take() {
        grip = Grip(start: rise, goal: rise, isEither: isUp && !isUnderway)
        guard painter != nil, !isStill else { return }
        start()
    }

    /// It has come so far down the screen since, in points.
    func pull(by way: CGFloat, on screen: CGSize) {
        guard let start = grip?.start, let isEither = grip?.isEither else { return }
        let way = isEither ? -abs(way) : way
        let goal = start + Self.gain * Double(way / screen.height)
        // It only gives a little past either end
        grip?.goal = goal > 1 ? 1 + 0.05 * tanh(goal - 1) : goal < 0 ? 0.02 * tanh(8 * goal) : goal
        grip?.way = isUp ? -way : way
        if let way = grip?.way, way >= Self.swipe { go(up: !isUp) } else { changed() }
    }

    /// It has let go, at so many points a second down the screen.
    func letGo(at speed: CGFloat) {
        guard let grip else { return }
        // A quick one doesn't have to be long
        let fast = grip.isEither ? abs(speed) : isUp ? -speed : speed
        go(up: grip.way + Self.flick * fast >= Self.swipe ? !isUp : isUp)
    }

    /// It has tapped on the screen. Where there are clouds below, a gust drives them apart there.
    func blow(at point: CGPoint, on screen: CGSize) {
        guard isUp, rise > 0.9, !isStill,
              let gust = AloftGust(at: point, on: AloftPane(size: screen, screen: screen), from: AloftMoment(time: time, gone: gone, rise: rise))
        else { return }
        if gusts.count == AloftGust.most { gusts.removeFirst() }
        gusts.append(gust)
        brush(0.7)
        changed()
    }

    // MARK: Either end

    /// Has the lens rise over the clouds, or come down to the water.
    func go(up: Bool) {
        grip = nil
        guard up != isUp || isUnderway else { return }
        guard painter != nil else {
            // As soon as there's something to see up there
            Task {
                await prepare()
                if painter != nil { go(up: up) }
            }
            return
        }
        if up != isUp, isFelt {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        isUp = up
        guard !isStill || isUnderway else { return fade() }
        // It goes on as fast as it was, and no faster than that for long. What it follows is
        // that many seconds ahead of it
        let lead = Self.going.response / .pi
        ahead = min(max(rise + min(max(lead * speed, -0.12), 0.12), 0), 1)
        start()
    }

    private func start() {
        isUnderway = true
        if !showsClouds { showsClouds = true }
        if !lens.isMoving { lens.isMoving = true }
        changed()
    }

    /// It has come to one of the ends.
    private func arrive() {
        (rise, speed, isUnderway) = (isUp ? 1 : 0, 0, false)
        if !isUp { (showsClouds, gusts) = (false, []) }
    }

    /// Has one end give way to the other, where it isn't to be seen on its way. The water is
    /// there for as long as the clouds are see-through.
    private func fade() {
        (rise, speed) = (isUp ? 1 : 0, 0)
        lens.height = 1
        if !isUp { lens.isAway = false }
        withAnimation(Self.fading) {
            showsClouds = isUp
        } completion: { [self] in
            if isUp { lens.isAway = true }
        }
    }

    // MARK: Going on

    /// What a frame of it takes.
    struct Step {
        var moment: AloftMoment
        /// Whether there's more to come, and whether that's quick.
        var isBusy: Bool
        var isLively: Bool
    }

    /// Goes on to `now`.
    func advance(to now: Date) -> Step {
        // It goes on where it was when nobody has looked for a while
        let passed = last.map { min(max(now.timeIntervalSince($0), 0), 0.05) } ?? 1.0 / 60
        last = now
        guard isUnderway else {
            unsettled = max(unsettled - 1, 0)
            // Where it's not to move they fade away from up there
            let moment = moment(at: isUp || isStill ? 1 : 0, after: passed)
            return Step(moment: moment, isBusy: !isStill || unsettled > 0, isLively: gusts.contains(where: \.isQuick))
        }

        let before = rise, end = isUp ? 1.0 : 0, most = Self.pace * passed
        ahead = grip?.goal ?? ahead + min(max(end - ahead, -most), most)
        (grip == nil ? Self.going : Self.holding).update(value: &rise, velocity: &speed, target: ahead, deltaTime: passed)
        for mark in Self.marks where (before < mark) != (rise < mark) {
            brush(mark == Self.marks[0] ? 0.45 : 0.8)
        }
        let isThere = grip == nil && ahead == end && abs(rise - end) < Self.close && abs(speed) < 6 * Self.close
        if isThere { arrive() }

        let moment = moment(at: min(max(rise, 0), 1.05), after: passed)
        look(from: moment)
        return Step(moment: moment, isBusy: true, isLively: true)
    }

    /// Where it is that far up, once the clouds have gone by for that much longer.
    private func moment(at rise: Double, after passed: TimeInterval) -> AloftMoment {
        if !isStill {
            time += passed
            gone += passed * AloftMoment(time: time, gone: gone, rise: rise).pace
        }
        // With more than a few of them, the first ones are over the sooner
        for index in gusts.indices { gusts[index].age += passed * pow(1.7, Double(max(gusts.count - 6 - index, 0))) }
        gusts.removeAll(where: \.isOver)
        return AloftMoment(time: time, gone: gone, rise: rise, gusts: gusts)
    }

    /// Has the water looked at from there.
    private func look(from moment: AloftMoment) {
        // It's there again a little before there's any of it to see
        let isAway = moment.isOver && (isUp || moment.height > 0.36)
        if lens.isAway != isAway { lens.isAway = isAway }
        // The further up it is, the less of the water there's to see in the same time
        let height = isAway ? lens.height : exp(8 * max(rise, 0))
        if lens.height != height { lens.height = height }
        // What's left of the way down in the end is too little to keep anyone waiting
        let isMoving = isUnderway && (isUp || grip != nil || rise > 0.002)
        if lens.isMoving != isMoving { lens.isMoving = isMoving }
    }

    /// For where it brushes against the clouds.
    private func brush(_ intensity: CGFloat) {
        guard isFelt else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: intensity)
    }

    /// Stops the time for it, until it's looked at again.
    func pause() {
        last = nil
    }

    /// Has it be seen anew, in another light or from another side.
    func refresh() {
        unsettled = Self.settling
    }
}
