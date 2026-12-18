//
//  SunCompassMoon.swift
//  touchtime
//
//  The moon over the city for the sun compass, once its moon button brings
//  it in: where the moon is, which of the moon details' photos it looks
//  like, and its way across the sky from moonrise to moonset.
//

import Foundation

/// The moon over a place at one time, as the sun compass shows it.
struct SunCompassMoon {
    let position: MoonPosition
    /// Its altitude as it looks from the ground.
    let apparentAltitude: Double
    /// The moon details' photo of it at its age.
    let imageName: String
    /// Nil where it doesn't rise and set about then, as near the poles.
    let pass: MoonPass?

    init(latitude: Double, longitude: Double, date: Date) {
        let snapshot = MoonAstronomy.snapshot(for: date)
        position = MoonAstronomy.position(latitude: latitude, longitude: longitude, date: date)
        apparentAltitude = MoonAstronomy.apparentAltitude(
            geocentric: position.altitude,
            distanceKilometers: snapshot.distanceKilometers
        )
        // One of the moon details' 118 frames across a lunar cycle
        let frame = Int((snapshot.ageDays / MoonAstronomy.synodicMonthDays * 118).rounded()) % 118
        imageName = String(format: "moon_scrub_%03d", frame)
        pass = MoonAstronomy.pass(latitude: latitude, longitude: longitude, around: date)
    }
}

/// The moon's way across the sky, from moonrise to moonset.
struct MoonPass {
    let moonrise: Date
    let moonset: Date
    /// Degrees clockwise from north that it rises and sets at.
    let riseAzimuth: Double
    let setAzimuth: Double
    /// Degrees round from where it rises to where it sets, the way it goes:
    /// clockwise, passing south of overhead, if positive, and
    /// counterclockwise by the north if negative.
    let way: Double
}

extension MoonAstronomy {
    /// The moon's way across the sky that `date` is in, or while it's down,
    /// the nearer of its last and its next, as the sun compass's sun changes
    /// days at midnight. Nil where it doesn't rise or set within a day and a
    /// half, as near the poles.
    static func pass(latitude: Double, longitude: Double, around date: Date) -> MoonPass? {
        func isUp(at instant: Date) -> Bool {
            position(latitude: latitude, longitude: longitude, date: instant).altitude >= riseSetAltitude
        }

        // From `start`, an hour at a time forward or back, where the moon
        // first rises or sets, bisected to a fraction of a second. Its
        // instant up, so the way across the sky found from there is the same
        // one.
        func crossing(from start: Date, forward: Bool) -> Date? {
            let isUpAtStart = isUp(at: start)
            var near = start
            for _ in 0..<36 {
                let far = near.addingTimeInterval(forward ? 3600 : -3600)
                guard isUp(at: far) != isUpAtStart else {
                    near = far
                    continue
                }
                var (up, down) = isUpAtStart ? (near, far) : (far, near)
                for _ in 0..<20 {
                    let middle = up.addingTimeInterval(down.timeIntervalSince(up) / 2)
                    if isUp(at: middle) {
                        up = middle
                    } else {
                        down = middle
                    }
                }
                return up
            }
            return nil
        }

        var moonrise: Date?
        var moonset: Date?
        if isUp(at: date) {
            moonrise = crossing(from: date, forward: false)
            moonset = crossing(from: date, forward: true)
        } else {
            let lastSet = crossing(from: date, forward: false)
            let nextRise = crossing(from: date, forward: true)
            let sinceSet = lastSet.map { date.timeIntervalSince($0) } ?? .infinity
            let untilRise = nextRise.map { $0.timeIntervalSince(date) } ?? .infinity
            if let lastSet, sinceSet < untilRise {
                moonrise = crossing(from: lastSet, forward: false)
                moonset = lastSet
            } else if let nextRise {
                moonrise = nextRise
                moonset = crossing(from: nextRise, forward: true)
            }
        }
        guard let moonrise, let moonset else { return nil }

        let riseAzimuth = position(latitude: latitude, longitude: longitude, date: moonrise).azimuth
        let setAzimuth = position(latitude: latitude, longitude: longitude, date: moonset).azimuth
        // Halfway across, it's over the side of the sky it goes round by
        let middle = moonrise.addingTimeInterval(moonset.timeIntervalSince(moonrise) / 2)
        let middleAzimuth = position(latitude: latitude, longitude: longitude, date: middle).azimuth
        let clockwiseToSet = (setAzimuth - riseAzimuth + 360).truncatingRemainder(dividingBy: 360)
        let clockwiseToMiddle = (middleAzimuth - riseAzimuth + 360).truncatingRemainder(dividingBy: 360)

        return MoonPass(
            moonrise: moonrise,
            moonset: moonset,
            riseAzimuth: riseAzimuth,
            setAzimuth: setAzimuth,
            way: clockwiseToMiddle < clockwiseToSet ? clockwiseToSet : clockwiseToSet - 360
        )
    }
}
