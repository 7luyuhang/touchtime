//
//  AloftLight.swift
//  touchtime
//
//  The light the clouds are in: what comes from the sky over a city, and from the sun or the
//  moon in it.
//

import SwiftUI
import WeatherKit
import simd

nonisolated struct AloftLight: Equatable {
    /// What comes from high up in the sky, from low over the horizon, and from the sun
    /// or the moon.
    var zenith: SIMD3<Float>
    var horizon: SIMD3<Float>
    var sun: SIMD3<Float>
    /// The five colors of the sky, from its top to the horizon, in linear light.
    var sky: [SIMD3<Float>]
    /// Where the sun is: to the right, up, and away.
    var toSun: SIMD3<Float>
    /// How much the sky glows around it.
    var glow: Float
    /// How much of it is night, and how bright the stars are, from 0 to 1.
    var night: Float = 0
    var stars: Float = 0

    /// It on its way to `other`, with `share` of that done. Its colors go by how they look, as
    /// those of the sky do: by how much light they are, the darker one would be late.
    func mixed(with other: AloftLight, by share: Float) -> AloftLight {
        guard share > 0, other != self else { return self }
        guard share < 1 else { return other }

        func number(_ from: Float, _ to: Float) -> Float { from + share * (to - from) }
        func color(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> SIMD3<Float> {
            var mixed = SIMD3<Float>()
            for index in 0..<3 {
                mixed[index] = powf(number(powf(max(from[index], 0), 1 / 2.2), powf(max(to[index], 0), 1 / 2.2)), 2.2)
            }
            return mixed
        }
        return AloftLight(
            zenith: color(zenith, other.zenith),
            horizon: color(horizon, other.horizon),
            sun: color(sun, other.sun),
            sky: zip(sky, other.sky).map(color),
            toSun: simd_normalize(toSun + share * (other.toSun - toSun)),
            glow: number(glow, other.glow),
            night: number(night, other.night),
            stars: number(stars, other.stars)
        )
    }

    /// How far it is from `other`: by what share there's more or less of it, and how far what it
    /// comes from has moved.
    func difference(from other: AloftLight) -> Float {
        guard other != self else { return 0 }
        let now = sun + zenith + horizon, then = other.sun + other.zenith + other.horizon
        return (abs(now - then) / simd_max(simd_max(now, then), SIMD3(repeating: 0.0001))).max() + simd_distance(toSun, other.toSun)
    }
}

/// The light on either side of the clouds. It can rain under them, but not on top.
nonisolated struct AloftLights: Equatable {
    var below: AloftLight
    var above: AloftLight

    /// What there is of it that far up, in kilometers from the undersides of the clouds. One
    /// gives way to the other where there's nothing but mist around the lens.
    func light(at height: Float) -> AloftLight {
        below.mixed(with: above, by: simd_smoothstep(0.12, 0.42, height))
    }

    func mixed(with other: AloftLights, by share: Float) -> AloftLights {
        AloftLights(below: below.mixed(with: other.below, by: share), above: above.mixed(with: other.above, by: share))
    }
}

extension AloftLights {
    /// The light over a city at `date`, in that weather.
    init(over cityIdentifier: String, at date: Date, in weatherCondition: WeatherCondition?) {
        func light(in weatherCondition: WeatherCondition?) -> AloftLight {
            let gradient = SkyColorGradient(
                date: date, timeZoneIdentifier: cityIdentifier, weatherCondition: weatherCondition
            )
            return AloftLight(under: gradient, over: cityIdentifier, at: date)
        }
        let clear = light(in: nil)
        self.init(below: weatherCondition == nil ? clear : light(in: weatherCondition), above: clear)
    }
}

extension AloftLight {
    /// The light of `gradient`, from where the sun is over a city at `date`.
    fileprivate init(under gradient: SkyColorGradient, over cityIdentifier: String, at date: Date) {
        let altitude = gradient.solarAltitude
        let colors = gradient.colorsOverBlack(opacity: SkyBackgroundView.skyOpacity)
        let night = FocusTimeWater.night(atSolarAltitude: altitude)

        // They take on the colors of a low sun's sky in full. Under a blue one what's white is
        // to look white
        let day = Float(simd_smoothstep(2, 14, altitude))
        let lights = VesselLight(
            zenith: colors.first ?? .black, horizon: colors.last ?? .black, starlight: 0.05 * night, dimness: 0
        ).lights(colorfulness: 1.15 - 0.35 * day)
        // So much that's white would glow at night in as much light as there is for other things
        let dark = Float(night), dim = SIMD3<Float>(0.31, 0.39, 0.54), moon = SIMD3<Float>(0.50, 0.61, 0.78)

        self.init(
            zenith: lights[0] * (1 + dark * (dim - 1)),
            horizon: lights[1] * (1 + dark * (dim - 1)),
            sun: lights[2] * (1 + dark * (moon - 1)),
            sky: colors.map { color in
                let seen = color.resolve(in: EnvironmentValues())
                return SIMD3(powf(seen.red, 2.2), powf(seen.green, 2.2), powf(seen.blue, 2.2))
            },
            toSun: Self.way(over: cityIdentifier, at: date, night: dark),
            glow: 0.8 * Float(1 - simd_smoothstep(4, 30, altitude)),
            night: dark,
            stars: Float(gradient.starOpacity)
        )
    }

    /// Where the light comes from: the sun, or the moon once it's `night`. The clouds are looked
    /// at toward the south, or toward the north where the sun is there at noon. It always comes
    /// from over the horizon, and they stand out against it.
    private static func way(over cityIdentifier: String, at date: Date, night: Float) -> SIMD3<Float> {
        let place = TimeZoneCoordinates.getCoordinate(for: cityIdentifier)
            ?? (latitude: 51.5074, longitude: -0.1278)
        let ahead = place.latitude >= 0 ? 180.0 : 0.0

        func way(azimuth: Double, altitude: Double) -> SIMD3<Float> {
            let side = (azimuth - ahead) * .pi / 180
            // It stays up a little, or the shadows would never end, and doesn't get high: there'd
            // be none to see
            let up = (11 + 0.35 * max(altitude, 0)) * .pi / 180
            return simd_normalize(SIMD3(Float(0.9 * sin(side)), Float(tan(up)), 1))
        }

        let sun = SolarCalculator.position(latitude: place.latitude, longitude: place.longitude, date: date)
        let moon = MoonAstronomy.position(latitude: place.latitude, longitude: place.longitude, date: date)
        let bySun = way(azimuth: sun.azimuth, altitude: sun.altitude)
        let byMoon = way(azimuth: moon.azimuth, altitude: moon.altitude)
        // Not far to the side, and high enough for the shadows of the clouds to lie next to them
        return simd_normalize(simd_normalize(bySun + (byMoon - bySun) * night) * SIMD3(0.5, 1.35, 1))
    }
}
