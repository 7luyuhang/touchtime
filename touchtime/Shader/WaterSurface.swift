//
//  WaterSurface.swift
//  touchtime
//
//  SwiftUI wrapper around the waterSurface Metal shader: the waves that
//  cross the water, the ripples a touch leaves on it, what floats there, and
//  the rain that falls onto it.
//

import SwiftUI

/// What can be put on the water.
nonisolated enum WaterItem: String {
    case paperBoat
    case lantern
    case duck
    case ball

    var vessel: Vessel {
        switch self {
        case .paperBoat: .paperBoat
        case .lantern: .lantern
        case .duck: .duck
        case .ball: .ball
        }
    }
}

/// How the water is looked at. Distances on it are in camera heights: the
/// camera stands one above the water, looking level at the horizon.
nonisolated enum WaterCamera {
    /// The focal length for a view of `size`, in points. The lower half of
    /// the iPhone Duo's screen looks 27° down into the water at its bottom
    /// edge, and the upper half as far up into the sky.
    static func focal(in size: CGSize) -> CGFloat {
        1.373 * min(size.width, 1.407 * size.height)
    }
}

/// The lens the water is looked at with, where that doesn't stay put: it can
/// rise into the sky, until there's nothing of the water left to see.
@Observable
final class WaterLens {
    /// How high it is by now, in camera heights.
    var height = 1.0
    /// Whether it's on its way up or down, and the water isn't to be touched.
    var isMoving = false
    /// Whether it's so far up that the water is out of sight.
    var isAway = false
    /// Whether a finger has what floats on the water. The lens stays where it is then.
    var isItemHeld = false
}

/// The waves that cross the water whether or not it's touched.
nonisolated struct WaterWave {
    /// How far the wave's phase turns per camera height across the water and
    /// away from the eye, in radians.
    let turn: SIMD2<Double>
    /// The steepest the wave gets, as a slope, across and away.
    let steepness: SIMD2<Double>
    /// How fast the phase turns, in radians a second.
    let rate: Double
    /// The phase it starts at.
    let phase: Double
    /// How much of the wave comes and goes with the gusts, in [0, 1].
    let gustiness: Double

    /// Waves of much the same kind.
    private struct Band {
        let count: Int
        /// From crest to crest, in camera heights.
        let longest: Double
        let shortest: Double
        /// How steep the longest and the shortest of them get.
        let steepness: (longest: Double, shortest: Double)
        /// How far from the wind's own heading they travel, in degrees.
        let spread: Double
        let gustiness: Double
    }

    /// From a low swell down to the ripples the wind scratches into the
    /// water. None is steep: together they lean a couple of degrees, little
    /// enough that what the water mirrors bends and breaks up but can still
    /// be made out.
    private static let bands = [
        Band(count: 5, longest: 18, shortest: 5, steepness: (0.0042, 0.0046), spread: 64, gustiness: 0),
        Band(count: 6, longest: 5, shortest: 1.5, steepness: (0.0088, 0.0100), spread: 80, gustiness: 0.1),
        Band(count: 8, longest: 1.5, shortest: 0.45, steepness: (0.0096, 0.0090), spread: 96, gustiness: 0.45),
        Band(count: 8, longest: 0.45, shortest: 0.13, steepness: (0.0084, 0.0052), spread: 112, gustiness: 0.9),
        Band(count: 5, longest: 0.13, shortest: 0.04, steepness: (0.0048, 0.0028), spread: 128, gustiness: 1),
    ]
    /// How hard the water is pulled back level, in camera heights a second
    /// squared. The lower, the slower its waves travel: this is their pace
    /// seen from about ten meters up.
    private static let gravity = 1.0
    /// Where the wind blows, in degrees right of straight toward the eye.
    private static let windHeading = 12.0

    /// The swell: the waves tall enough to lift the water, and to hide some
    /// behind them.
    static let swellCount = 5

    /// Every wave, the longest first.
    static let all: [WaterWave] = {
        // The same waves every time: these are picked for how they look
        var state: UInt64 = 7
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double((state >> 33) & 0x7fff_ffff) / Double(0x7fff_ffff)
        }

        return bands.flatMap { band in
            (0..<band.count).map { index in
                // Evenly down the band, each a little off its place
                let share = (Double(index) + 0.15 + 0.7 * random()) / Double(band.count)
                let length = band.longest * pow(band.shortest / band.longest, share)
                let steepness = band.steepness.longest
                    * pow(band.steepness.shortest / band.steepness.longest, share)
                // More of them near the wind's heading than far off it
                let lean = (random() + random() + random()) / 1.5 - 1
                let heading = (windHeading + band.spread * lean) * .pi / 180
                let direction = SIMD2(sin(heading), -cos(heading))
                let turns = 2 * Double.pi / length
                return WaterWave(
                    turn: turns * direction,
                    steepness: steepness * direction,
                    // As fast as deep water carries a wave that long
                    rate: (gravity * turns).squareRoot(),
                    phase: 2 * Double.pi * random(),
                    gustiness: band.gustiness
                )
            }
        }
    }()

    /// What the shader is given for the waves, as they are `elapsed` seconds
    /// in.
    static func values(at elapsed: TimeInterval) -> [Float] {
        all.flatMap { wave in
            [
                Float(wave.turn.x), Float(wave.turn.y),
                Float(wave.steepness.x), Float(wave.steepness.y),
                // Within a turn, so that the shader's arithmetic stays fine
                Float((wave.rate * elapsed + wave.phase).truncatingRemainder(dividingBy: 2 * .pi)),
                Float(wave.gustiness),
            ]
        }
    }
}

/// A ring of waves spreading from where the water was touched, or something
/// came down onto it.
nonisolated struct WaterRipple: Equatable {
    /// Where it started on the water: across, and away from the eye, in
    /// camera heights.
    let origin: SIMD2<Double>
    /// The size of what set it off, in camera heights. Its waves are a few
    /// times that long.
    let reach: Double
    let strength: Double
    let start: Date
    /// When it's gone: its lifetime on, or sooner, if the water has more
    /// ripples than it carries by then.
    var end: Date
    /// Whether it's too slight to move what floats, or to draw the water more
    /// often for: that sets some off itself.
    var isFaint = false
    /// Whether it's what floats that set it off.
    var isFromItem = false

    /// Seconds until a ripple is gone, and the last of them, in which it
    /// fades out.
    static let lifetime: TimeInterval = 6
    static let fade: TimeInterval = 0.6
    /// How many ripples the water carries before the oldest fade out early,
    /// and how many the shader is given, with those among them.
    static let fullCount = 24
    static let capacity = 32

    /// The size of what a touch at the view's bottom edge sets off.
    private static let nearReach = 0.02
    /// How much of the growing distance a touch further off makes up for
    /// with its size: 0 leaves every touch the same size on the water, 1 the
    /// same size on screen.
    private static let reachGrowth = 0.7
    /// A touch counts as this far below the horizon at least, in points:
    /// right at the horizon it would land a long way out.
    private static let minimumDepth: CGFloat = 16
    /// Seconds in which a ripple settles to about a third, on top of what
    /// spreading out takes from it.
    private static let settling: TimeInterval = 3
    /// The ripples' unit of time, in seconds: the shorter, the faster the
    /// rings spread.
    private static let pace: TimeInterval = 0.03
    /// How many numbers the shader is given for each ripple.
    private static let stride = 5

    /// A ripple set off at `start` by something that size.
    init(origin: SIMD2<Double>, reach: Double, strength: Double, start: Date) {
        self.origin = origin
        self.reach = reach
        self.strength = strength
        self.start = start
        end = start.addingTimeInterval(Self.lifetime)
    }

    /// A ripple set off at `date` under `point` of a view of `size`.
    init(at point: CGPoint, in size: CGSize, strength: Double, date: Date) {
        let focal = WaterCamera.focal(in: size)
        let below = max(point.y, Self.minimumDepth)
        self.init(
            origin: SIMD2(Double((point.x - size.width / 2) / below), Double(focal / below)),
            reach: Self.nearReach * pow(max(Double(size.height / below), 1), Self.reachGrowth),
            strength: strength,
            start: date
        )
    }

    /// What the shader is given for the ripples, as they are at `date`, and
    /// how many of them there are. The values run to `capacity` ripples,
    /// however few there are.
    static func values(for ripples: [WaterRipple], at date: Date) -> (values: [Float], count: Int) {
        var values: [Float] = []
        values.reserveCapacity(capacity * stride)
        var count = 0
        for ripple in ripples.suffix(capacity) {
            let remaining = ripple.end.timeIntervalSince(date)
            guard remaining > 0 else { continue }
            // The timeline's frame can be from just before the touch
            let elapsed = max(date.timeIntervalSince(ripple.start), 0)
            let ending = min(remaining / fade, 1)
            let strength = ripple.strength * exp(-elapsed / settling) * ending * ending * (3 - 2 * ending)
            values += [
                Float(ripple.origin.x), Float(ripple.origin.y),
                Float(elapsed / pace),
                Float(strength),
                Float(ripple.reach),
            ]
            count += 1
        }
        // An empty array isn't one the shader can be handed
        values += [Float](repeating: 0, count: capacity * stride - values.count)
        return (values, count)
    }
}

/// What the water is drawn for: the size of the half of the screen it fills,
/// and the sky it mirrors, as the shader is given that.
@Animatable
private struct WaterScene {
    var pane: CGSize
    var zenith: Color.Resolved
    var horizon: Color.Resolved
    var starlight: Double
}

/// Hands a value on to what's drawn for it: where that's animated, every value
/// on the way as well.
private struct ValueAnimator<Value: Animatable, Content: View>: View, Animatable {
    var value: Value
    @ViewBuilder let content: (Value) -> Content

    var animatableData: Value.AnimatableData {
        get { value.animatableData }
        set { value.animatableData = newValue }
    }

    var body: some View {
        content(value)
            // Only the value: the rest of what a shader is given would be
            // animated along with it
            .transaction { $0.animation = nil }
    }
}

/// Has what's on the water stay there as `lens` rises from that: the higher that
/// is, the further below the horizon it gets.
private struct Sinking: ViewModifier {
    let lens: WaterLens?
    /// How far below the horizon it is from the water, in points.
    let below: () -> CGFloat

    func body(content: Content) -> some View {
        let height = lens?.height ?? 1
        content.offset(y: height == 1 ? 0 : (height - 1) * below())
    }
}

private struct WaterSurfaceEffect: ViewModifier {
    /// The size of the half of the screen the water fills.
    let pane: CGSize
    let zenith: Color
    let horizon: Color
    let starlight: Double
    let dimness: Double
    let rain: Double
    let item: WaterItem?
    let isCloseUp: Bool
    let enlargement: CGFloat
    let rainScale: CGFloat
    let lens: WaterLens?

    @State private var start = Date()
    /// What `pane` is once the screen has come to rest. Nil while it turns.
    @State private var restingPane: CGSize?
    @State private var ripples: [WaterRipple] = []
    @State private var rippleCount = 0
    /// What floats, from when it's put on the water until it's gone from there.
    @State private var afloat: Afloat?
    /// Where and when each finger on the water last set a ripple off.
    @State private var touches: [SpatialEventCollection.Event.ID: (location: CGPoint, date: Date)] = [:]
    /// Whether there's any finger at all. Unlike the gesture's end, the system
    /// doesn't keep it to itself when it takes them for something else.
    @GestureState private var isTouched = false
    @State private var splashHaptics = SplashHaptics()
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How strong the ripple is where a finger comes down.
    private static let touchStrength = 1.8
    /// How strong the ripples of the finger's wake are, and how far apart at
    /// the least, in points and in seconds.
    private static let wakeStrength = 0.7
    private static let wakeSpacing: CGFloat = 18
    private static let wakeInterval: TimeInterval = 0.04
    /// How strong the ripple is where something's taken up from the water.
    private static let takeUpStrength = 0.6
    /// The ring that goes out now and then from something that's never quite
    /// still there: the size of what would set it off, in half widths of that,
    /// how strong it is, and how many seconds it is until the next.
    private static let lapping = (reach: 0.30, strength: 0.15, interval: 6.0...10.0)
    /// What the system doesn't do as the screen turns: the way the water looks
    /// from there. It takes as long as the turn.
    private static let turn = Animation.easeInOut(duration: 0.3)

    func body(content: Content) -> some View {
        // Left alone the water moves slowly, and half the frames will do.
        // With Reduce Motion its waves hold still, and it only moves where
        // it's touched, and as what floats comes and goes or its light changes.
        // As that goes, its mirror image has to keep up with it.
        let isLeftAlone = ripples.allSatisfy(\.isFaint)
            && afloat?.hold == nil && afloat?.fall == nil && afloat?.end == nil
            && lens?.isMoving != true
        let frameInterval = isLeftAlone ? 1.0 / 30 : 1.0 / 60
        let isSettled = isLeftAlone && afloat?.start == nil && afloat?.lastLook == nil
        let isPaused = scenePhase == .background || lens?.isAway == true
            || (reduceMotion && isSettled)
        // Large enough for the screen either way up. When it turns, all that's
        // on it is laid out for its new size at once, and the system moves it
        // there over the turn. Drawn no larger than the pane, the water would
        // be missing wherever the pane has yet to shrink to it.
        let side = max(pane.width, 2 * pane.height)
        let size = CGSize(width: side, height: side / 2)
        // The rest is out of sight but for then
        let shown = isCloseUp || restingPane == pane ? pane : size
        let scene = WaterScene(
            pane: pane,
            zenith: zenith.resolve(in: EnvironmentValues()),
            horizon: horizon.resolve(in: EnvironmentValues()),
            starlight: starlight
        )

        TimelineView(.animation(minimumInterval: frameInterval, paused: isPaused)) { context in
            let elapsed = elapsed(at: context.date)
            let waves = WaterWave.values(at: elapsed)
            let rings = WaterRipple.values(for: ripples, at: context.date)

            ValueAnimator(value: scene) { scene in
                let pane = scene.pane
                let zenith = Color(scene.zenith)
                let mirrored = afloat?.mirrored(on: pane, elapsed: elapsed, ripples: ripples, at: context.date) ?? .nothing

                content
                    .frame(height: pane.height)
                    .frame(width: size.width, height: size.height, alignment: .bottom)
                    // The water is placed by the edges of what's in here,
                    // which have to stay where they are too
                    .background(zenith)
                    // Made one layer of first: left as the views it's made up
                    // of, each would get water of its own, with only itself to
                    // mirror
                    .compositingGroup()
                    .layerEffect(
                        ShaderLibrary.waterSurface(
                            .float2(size),
                            .float2(pane),
                            .float2(shown),
                            .float(WaterCamera.focal(in: pane)),
                            .float(lens?.height ?? 1),
                            .float(1 / displayScale),
                            .float(elapsed),
                            .color(zenith),
                            .color(Color(scene.horizon)),
                            .float(scene.starlight),
                            .floatArray(waves),
                            .floatArray(rings.values),
                            .float(Float(rings.count)),
                            .float4(mirrored.place.x, mirrored.place.y, mirrored.place.z, mirrored.place.w),
                            .float4(
                                mirrored.bounds.minX, mirrored.bounds.minY,
                                mirrored.bounds.maxX, mirrored.bounds.maxY
                            ),
                            .float4(
                                mirrored.cover.minX, mirrored.cover.minY,
                                mirrored.cover.maxX, mirrored.cover.maxY
                            ),
                            .float(mirrored.lean),
                            .float(mirrored.depth),
                            .float(mirrored.shine),
                            .float(mirrored.slant),
                            .float(mirrored.opacity),
                            .image(mirrored.picture)
                        ),
                        // The water mirrors the view from anywhere in it
                        maxSampleOffset: size
                    )
                    // Or the water would reach as far out around the view
                    .clipped()
                    // Started over with every step of the way there, and so
                    // counted from the last. From the first it could be too
                    // short: the iPhone Duo turns a picture of the screen
                    // before that, and nothing in here moves until it has
                    .task(id: pane) {
                        restingPane = nil
                        // Long enough for the system to be there as well
                        try? await Task.sleep(for: .seconds(1))
                        guard !Task.isCancelled else { return }
                        restingPane = pane
                    }
            }
            .animation(Self.turn, value: pane)
            // Not on another screen though, as when the iPhone Duo opens:
            // that gets water of its own, there at once
            .id(side)
            .transition(.identity)
        }
        .overlay {
            // Under what floats, or it would leave its rings on that
            if !reduceMotion {
                RainOverWaterView(
                    intensity: rain,
                    pane: CGSize(width: pane.width / rainScale, height: pane.height / rainScale),
                    horizon: horizon.resolve(in: EnvironmentValues()),
                    displayScale: displayScale * enlargement * rainScale
                )
                .scaleEffect(rainScale, anchor: .top)
                .allowsHitTesting(false)
                // One of its own there as well
                .id(side)
                .transition(.identity)
            }
            if let afloat {
                ValueAnimator(value: pane) { shownPane in
                    AfloatView(
                        afloat: afloat,
                        pane: pane,
                        shownPane: shownPane,
                        ripples: ripples,
                        waterStart: reduceMotion ? nil : start
                    )
                    .id(afloat.item)
                    .modifier(Sinking(lens: lens) {
                        let now = Date()
                        return afloat.pose(
                            on: afloat.course(on: shownPane),
                            elapsed: elapsed(at: now), ripples: ripples, at: now
                        ).place.y
                    })
                }
                .animation(Self.turn, value: pane)
                .allowsHitTesting(false)
                // One of its own there as well
                .id(side)
                .transition(.identity)
            }
        }
        // Where it is on the screen is the system's to animate, and not twice
        .geometryGroup()
        .frame(width: pane.width, height: pane.height, alignment: .top)
        .contentShape(Rectangle())
        #if os(tvOS)
        .onReceive(RemoteTouch.shared.place) { place in
            touchedByRemote(at: place)
        }
        #else
        .gesture(
            SpatialEventGesture()
                .updating($isTouched) { _, isTouched, _ in isTouched = true }
                .onChanged { touched($0) }
                .onEnded { touched($0) }
        )
        #endif
        .onChange(of: isTouched) {
            guard !isTouched else { return }
            touches.removeAll()
            letGo(at: Date())
        }
        // What's in a hand doesn't come along
        .onChange(of: lens?.isMoving) {
            guard lens?.isMoving == true else { return }
            letGo(at: Date())
        }
        // Once the last ripple is gone they're dropped, and the water goes
        // back to its own pace
        .task(id: rippleCount) {
            guard let last = ripples.map(\.end).max() else { return }
            try? await Task.sleep(for: .seconds(last.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            ripples.removeAll()
        }
        .task(id: look) {
            await changeAfloat(to: look)
        }
        // Not in there: the light can change while it falls, and would cut
        // this short
        .task(id: afloat?.fall) {
            guard let fall = afloat?.fall else { return }
            if hapticEnabled, !isCloseUp, lens?.isAway != true {
                await splashHaptics.play(at: fall.landing)
            }
            try? await Task.sleep(for: .seconds(fall.end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            afloat?.fall = nil
        }
        .task(id: afloat?.start) {
            guard afloat?.start != nil else { return }
            try? await Task.sleep(for: .seconds(Afloat.arrival))
            guard !Task.isCancelled else { return }
            afloat?.start = nil
        }
        .task(id: laps) {
            while laps {
                try? await Task.sleep(for: .seconds(.random(in: Self.lapping.interval)))
                guard !Task.isCancelled else { return }
                lap(at: Date())
            }
        }
    }

    /// How far into the waves the water is at `date`, in seconds.
    private func elapsed(at date: Date) -> TimeInterval {
        reduceMotion ? 0 : max(date.timeIntervalSince(start), 0)
    }

    /// What pictures it takes: of what, in which light, and how wide, in
    /// pixels.
    private struct Look: Equatable {
        let item: WaterItem
        let light: VesselLight
        let width: Int
    }

    /// Nil where there's to be nothing on the water.
    private var look: Look? {
        guard let item, pane.width > 0, pane.height > 0 else { return nil }
        let vessel = item.vessel
        let course = VesselCourse(of: vessel, on: pane, isCloseUp: isCloseUp)
        let width = vessel.aboveBounds.width * course.size * displayScale * enlargement
        return Look(
            item: item,
            light: VesselLight(zenith: zenith, horizon: horizon, starlight: starlight, dimness: dimness),
            width: Int(width.rounded())
        )
    }

    /// Puts something on the water or takes it off, or has it look like `look`.
    private func changeAfloat(to look: Look?) async {
        // What's there goes before anything else comes
        if let afloat, afloat.end == nil, afloat.item != look?.item {
            self.afloat?.end = Date()
        }
        var pictures: VesselPictures?
        if let look {
            pictures = await Task.detached(priority: .userInitiated) {
                VesselPictures.make(of: look.item.vessel, in: look.light, width: look.width)
            }.value
            guard !Task.isCancelled else { return }
        }
        if let end = afloat?.end {
            // And a few frames more: what comes next holds the water up for a moment,
            // which would still have the last of its mirror image in it
            let gone = end.addingTimeInterval(Afloat.fade + 0.05)
            try? await Task.sleep(for: .seconds(gone.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            afloat = nil
        }
        guard let look, let pictures else { return }

        let now = Date()
        if afloat != nil {
            afloat?.changeLight(to: pictures, on: pane, elapsed: elapsed(at: now), ripples: ripples, at: now)
            try? await Task.sleep(for: .seconds(Afloat.fade))
            guard !Task.isCancelled else { return }
            afloat?.lastLook = nil
            return
        }
        afloat = Afloat(
            look.item, pictures: pictures, isCloseUp: isCloseUp, on: pane, start: now, falls: !reduceMotion
        )
        addSplash(at: now)
    }

    /// Has the water splash once what's falling by now comes down on it.
    private func addSplash(at now: Date) {
        guard let afloat, let fall = afloat.fall else { return }
        for ring in afloat.vessel.rings {
            let date = fall.landing.addingTimeInterval(ring.delay)
            let splash = afloat.ripple(
                on: pane,
                elapsed: elapsed(at: date),
                ripples: ripples,
                reach: ring.reach,
                strength: ring.strength * fall.force,
                at: date
            )
            add(splash, at: now)
        }
    }

    /// Whether there's something on the water that rings go out from now and then.
    private var laps: Bool {
        afloat?.vessel.bobs.isEmpty == false && !reduceMotion && scenePhase == .active
            && lens?.isAway != true
    }

    /// Has one go out from it, if it lies there by itself.
    private func lap(at now: Date) {
        guard let afloat, afloat.end == nil, afloat.hold == nil, afloat.fall == nil else { return }
        var ring = afloat.ripple(
            on: pane, elapsed: elapsed(at: now), ripples: ripples,
            reach: Self.lapping.reach, strength: Self.lapping.strength, at: now
        )
        ring.isFaint = true
        add(ring, at: now)
    }

    /// Has a finger that comes down on what floats there take it up. Tells
    /// whether it does.
    private func takeUp(with finger: SpatialEventCollection.Event, at now: Date) -> Bool {
        let elapsed = elapsed(at: now)
        guard let afloat, afloat.end == nil, afloat.hold == nil,
              afloat.isWithinReach(of: finger.location, on: pane, elapsed: elapsed, ripples: ripples, at: now)
        else { return false }

        let ripple = afloat.ripple(
            on: pane, elapsed: elapsed, ripples: ripples, strength: Self.takeUpStrength, at: now
        )
        self.afloat?.takeUp(
            with: finger.id, at: finger.location, swings: !reduceMotion,
            on: pane, elapsed: elapsed, ripples: ripples, date: now
        )
        lens?.isItemHeld = true
        // What it has yet to set off of its splash, it no longer does
        ripples.removeAll { $0.start > now }
        if (afloat.fall?.landing ?? now) <= now {
            add(ripple, at: now)
        }
        #if !os(tvOS)
        if hapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await splashHaptics.prepare() }
        }
        #endif
        return true
    }

    /// Lets what's in a hand fall onto the water.
    private func letGo(at now: Date) {
        lens?.isItemHeld = false
        guard afloat?.hold != nil else { return }
        afloat?.letGo(on: pane, elapsed: elapsed(at: now), ripples: ripples, at: now)
        addSplash(at: now)
    }

    /// A finger coming down on the water sets a ripple off, and one drawn
    /// through it leaves a wake of smaller ones. One that comes down on what
    /// floats there takes that up, and carries it until it's lifted.
    private func touched(_ events: SpatialEventCollection) {
        let now = Date()
        for event in events {
            let isHolding = afloat?.hold?.finger == event.id
            switch event.phase {
            case .active:
                if lens?.isMoving == true {
                    // One that's still there when the lens is back hasn't only
                    // just come down on the water
                    touches[event.id] = (event.location, now)
                    continue
                }
                if isHolding {
                    afloat?.carry(to: event.location, on: pane, at: now)
                    continue
                }
                if let last = touches[event.id] {
                    let moved = hypot(event.location.x - last.location.x, event.location.y - last.location.y)
                    guard moved >= Self.wakeSpacing,
                          now.timeIntervalSince(last.date) >= Self.wakeInterval else { continue }
                    addRipple(at: event.location, strength: Self.wakeStrength, date: now)
                } else if takeUp(with: event, at: now) {
                    continue
                } else {
                    addRipple(at: event.location, strength: Self.touchStrength, date: now)
                }
                touches[event.id] = (event.location, now)
            case .ended, .cancelled:
                touches[event.id] = nil
                if isHolding { letGo(at: now) }
            @unknown default:
                touches[event.id] = nil
                if isHolding { letGo(at: now) }
            }
        }
    }

    #if os(tvOS)
    /// The finger on the remote is at `place` of the water, in shares of its
    /// size, or was lifted.
    private func touchedByRemote(at place: CGPoint?) {
        let location = place.map { CGPoint(x: $0.x * pane.width, y: $0.y * pane.height) }
        touched(SpatialEventCollection(events: [
            .init(id: 0, phase: location == nil ? .ended : .active, location: location ?? .zero)
        ]))
    }
    #endif

    private func addRipple(at point: CGPoint, strength: Double, date: Date) {
        // A finger can be drawn up past the horizon
        guard CGRect(origin: .zero, size: pane).contains(point) else { return }
        add(WaterRipple(at: point, in: pane, strength: strength, date: date), at: date)
    }

    private func add(_ ripple: WaterRipple, at date: Date) {
        ripples.removeAll { $0.end <= date }
        ripples.append(ripple)
        // More than the water carries: the oldest fade out now, rather than
        // drop out once the shader has no room for them
        let fadeEnd = date.addingTimeInterval(WaterRipple.fade)
        for index in ripples.indices.dropLast(WaterRipple.fullCount) {
            ripples[index].end = min(ripples[index].end, fadeEnd)
        }
        ripples.removeFirst(max(ripples.count - WaterRipple.capacity, 0))
        rippleCount += 1
    }
}

extension View {
    /// Draws calm water in place of the view, reaching from the viewer's feet
    /// to the horizon at the view's top edge and mirroring what the view
    /// shows, as if that stood upright on the horizon. Waves cross the water,
    /// and it ripples where it's touched.
    ///
    /// The water fills `pane`, the lower half of a screen. The view is made as
    /// high, and as wide as the screen is along its longer side: the water
    /// runs on past the pane's edges, for when the screen turns.
    ///
    /// What the view leaves see-through is taken for white light in its sky.
    /// That's mirrored the fainter the nearer the viewer the water is.
    ///
    /// `zenith` and `horizon` are the colors of the sky the view shows, at
    /// its top and at its bottom. `starlight` is how bright the night sky is
    /// higher up than that, which keeps the waves from going black in the
    /// dark: 0 by day. `dimness` is how well the light of a lamp shows, from 0
    /// by day to 1 at night.
    ///
    /// `rain` is how hard it rains onto the water, in [0, 1]. It falls from as
    /// far over the view as the water reaches down, in front of what's there.
    ///
    /// `item` floats on the water, in the light of that sky. It falls onto it
    /// first, which is felt as well. A finger can take it up, and put it down
    /// somewhere else. `isCloseUp` is for when only what's around it is shown of
    /// the pane, which stays as it is then: it stays in the middle of that, and
    /// is only seen to fall.
    ///
    /// `enlargement` is how many times as large as it's laid out the water is
    /// shown. What floats and the rain are as sharp as that takes, and the water
    /// itself has no more pixels for it. `rainScale` is how large the drops are,
    /// next to what they are on an iPhone.
    ///
    /// `lens` is what the water is looked at with, where that can leave it.
    func waterSurface(
        filling pane: CGSize,
        zenith: Color,
        horizon: Color,
        starlight: Double,
        dimness: Double = 0,
        rain: Double = 0,
        item: WaterItem? = nil,
        isCloseUp: Bool = false,
        enlargement: CGFloat = 1,
        rainScale: CGFloat = 1,
        lens: WaterLens? = nil
    ) -> some View {
        modifier(WaterSurfaceEffect(
            pane: pane,
            zenith: zenith,
            horizon: horizon,
            starlight: starlight,
            dimness: dimness,
            rain: rain,
            item: item,
            isCloseUp: isCloseUp,
            enlargement: enlargement,
            rainScale: rainScale,
            lens: lens
        ))
    }
}
