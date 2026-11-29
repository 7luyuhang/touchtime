//
//  SkyColorGradient.swift
//  touchtime
//
//  Physically based sky gradient: the sun's elevation over the city, seen
//  through the air and weather that city has.
//
//  Astronomy — the sky's appearance is, to first order, a pure function of how
//  far the sun sits above or below the horizon. Solar elevation is computed
//  with the NOAA equations in SolarCalculator (microseconds, no Foundation
//  date parsing), so seasons, latitude, polar day/night and "white nights"
//  all fall out correctly with no special cases. After dark the moon takes
//  over: its phase and its height over the city (MoonAstronomy) set how far
//  the night sky lifts off black.
//
//  Atmospheric optics — the color keyframes below encode:
//  - Rayleigh scattering (λ⁻⁴): saturated blue zenith, paler horizon where the
//    slant path and multiple scattering desaturate the blue.
//  - Ozone Chappuis-band absorption: keeps the twilight zenith blue instead of
//    gray once direct sunlight only grazes the stratosphere.
//  - Mie/aerosol scattering: bright whitish horizon haze by day, and the
//    amplified gold/orange of the twilight arch near sunrise/sunset.
//  - Airglow + scattered starlight: the near-black blue floor of true night.
//  They were checked against a spectral scattering model (Rayleigh, Mie and
//  ozone on a spherical Earth, with multiple scattering), which also gave
//  the sizes of the ozone and haze effects below.
//
//  Climate — no two cities sit under the same air. Latitude and season set
//  how much ozone is overhead (bluer twilights toward the poles and in
//  spring) and how much dust and water vapor the air carries (milkier skies
//  in the tropics, deeper ones in polar and southern-ocean air).
//
//  Meteorology — dawn and dusk are intentionally asymmetric: aerosols settle
//  overnight so dawns run cooler and pinker, while daytime convection loads
//  the boundary layer with dust and moisture, making dusks warmer and more
//  orange. The weather then puts cloud, fog, haze, smoke, dust or snow into
//  the sky, each by what it does to the light: see `Atmosphere`. A reported
//  condition says what kind of sky it is; the report's own cloud cover and
//  visibility, where a target supplies them (`measurementsLookup`), say how
//  much of it.
//
//  Rendering — keyframes are interpolated with smoothstep easing in the OKLab
//  perceptual color space, so the whole day is one continuous, seam-free ramp
//  with no muddy gray dead zones between hues.
//

import SwiftUI
import WeatherKit

struct SkyColorGradient {
    let date: Date
    let timeZoneIdentifier: String
    let weatherCondition: WeatherCondition?

    // Solar elevation in degrees above the horizon (negative below it).
    let solarAltitude: Double

    // 0 = pure dawn palette, 1 = pure dusk palette. Crosses 0.5 exactly at
    // solar noon and solar midnight so the handoff never produces a seam.
    private let duskFactor: Double

    // The air and cloud the light crosses on its way down to the city.
    let atmosphere: Atmosphere

    // Moonlight on the night sky: 0 with no moon up, 1 under a high full moon.
    let moonlight: Double

    init(
        date: Date,
        timeZoneIdentifier: String,
        weatherCondition: WeatherCondition? = nil
    ) {
        self.date = date
        self.timeZoneIdentifier = timeZoneIdentifier
        self.weatherCondition = weatherCondition

        let coords = TimeZoneCoordinates.getCoordinate(for: timeZoneIdentifier)
            ?? (latitude: 51.5074, longitude: -0.1278)
        let altitude = SolarCalculator.position(
            latitude: coords.latitude,
            longitude: coords.longitude,
            date: date
        ).altitude
        let solarAltitude = altitude.isFinite ? altitude : 40.0
        self.solarAltitude = solarAltitude

        let hourAngle = SolarCalculator.hourAngle(longitude: coords.longitude, date: date)
        let hoursFromNoon = hourAngle.isFinite ? hourAngle / 15.0 : -6.0
        self.duskFactor = Self.duskFactor(hoursFromSolarNoon: hoursFromNoon)

        var atmosphere = Atmosphere(latitude: coords.latitude, date: date)
        if let weatherCondition {
            atmosphere.apply(
                weatherCondition,
                measured: Self.measurementsLookup?(timeZoneIdentifier, weatherCondition)
            )
        }
        self.atmosphere = atmosphere

        // The moon only tells on the sky once the sun's own light has drained
        // from it, so by day its position is not worked out at all.
        self.moonlight = solarAltitude < Self.moonlightSunLimit
            ? Self.moonlight(latitude: coords.latitude, longitude: coords.longitude, date: date)
            : 0.0
    }

    // MARK: - Public API

    // Star visibility: stars wash out as twilight sky brightness overtakes
    // them — fully visible in astronomical night, mostly gone by mid-nautical
    // twilight, only planets left near civil twilight. At latitudes where the
    // sun never drops below -16° (white nights), stars correctly never reach
    // full strength. Cloud, fog and haze take them away in step with how much
    // of the sky they hide, moonlight drowns the faint ones, and none show
    // through rain.
    var starOpacity: Double {
        if weatherCondition?.isRainy ?? false { return 0.0 }
        let twilight = 1.0 - Self.smoothstep(from: -16.0, to: -4.5, value: solarAltitude)
        let hidden = Self.smoothstep(from: 0.1, to: 0.95, value: atmosphere.cloud)
        let murk = (1.0 - atmosphere.fog) * (1.0 - 0.5 * Self.clamp01(atmosphere.haze))
        return twilight * (1.0 - hidden) * murk * (1.0 - 0.3 * moonlight)
    }

    // How far the cloud has closed into a deck that grays the whole sky,
    // gaps and all: 0 under broken cloud, 1 under overcast and rain.
    var cloudDeck: Double {
        Self.deckShare(cloud: atmosphere.cloud)
    }

    // Five vertical stops, zenith → horizon.
    var colors: [Color] {
        labStops.map { Self.color(fromOKLab: $0) }
    }

    // The same five stops in OKLab, zenith → horizon, for callers that need
    // to run their own color math (e.g. smoothing across time samples)
    // before converting to display colors.
    var oklabStops: [SIMD3<Double>] {
        labStops
    }

    // The sky between the clouds, in OKLab, zenith → horizon, for clouds
    // drawn over this sky (SkyCloudsView): the clear sky, with the broken
    // cloud left out as the drawn clouds stand for it, graying only as the
    // cloud closes into a deck. It lights them. The sky itself is drawn in
    // `oklabStops`, with all its cloud, so it is the same sky whether clouds
    // are drawn over it or not.
    var oklabStopsBetweenClouds: [SIMD3<Double>] {
        Self.stops(
            solarAltitude: solarAltitude,
            duskFactor: duskFactor,
            atmosphere: atmosphere,
            moonlight: moonlight,
            cloudsDrawnOver: true
        )
    }

    // Converts an OKLab value (such as a smoothed `oklabStops` sample) into
    // a display color.
    static func color(fromOKLab lab: SIMD3<Double>) -> Color {
        let rgb = labToSrgb(lab)
        return Color(red: rgb.x, green: rgb.y, blue: rgb.z)
    }

    private var labStops: [Lab] {
        Self.stops(
            solarAltitude: solarAltitude,
            duskFactor: duskFactor,
            atmosphere: atmosphere,
            moonlight: moonlight,
            cloudsDrawnOver: false
        )
    }

    // Get linear gradient with specified opacity (default 1.0 for full opacity)
    func linearGradient(opacity: Double = 1.0) -> LinearGradient {
        let gradientColors = opacity < 1.0 ? colors.map { $0.opacity(opacity) } : colors
        return LinearGradient(
            colors: gradientColors,
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // The stops at `opacity` over black, as opaque colors
    func colorsOverBlack(opacity: Double) -> [Color] {
        labStops.map { lab in
            let rgb = Self.labToSrgb(lab) * opacity
            return Color(red: rgb.x, green: rgb.y, blue: rgb.z)
        }
    }

    // The gradient at `opacity` over black, as opaque colors
    func linearGradientOverBlack(opacity: Double) -> LinearGradient {
        LinearGradient(
            colors: colorsOverBlack(opacity: opacity),
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // Animation trigger quantized to 0.5° of solar elevation: fires every few
    // minutes during fast twilight color changes, almost never at midday or
    // deep night when the sky is static. Takes in the weather, so a change
    // of weather animates too.
    var animationValue: Int {
        var hasher = Hasher()
        hasher.combine(Int(((solarAltitude + 90.0) * 2.0).rounded()))
        hasher.combine(weatherCondition)
        return hasher.finalize()
    }

    // MARK: - Atmosphere

    // What the light meets between the top of the air and the ground. Starts
    // from the climate of the city's latitude and season, then takes on the
    // weather reported there.
    struct Atmosphere {
        // Aerosol and humidity load on a log scale: 0 is ordinary clear air,
        // -1 the cleanest polar air, +1 thick haze, smoke or dust.
        var haze = 0.0
        // Ozone column as a share of 300 Dobson units.
        var ozone = 1.0
        // Share of the sky under cloud, 0...1.
        var cloud = 0.0
        // How thick that cloud is: 0 a bright veil, 0.7 a rain cloud, 1 a
        // storm's base.
        var depth = 0.0
        // Fog or blown snow around the observer, 0...1.
        var fog = 0.0
        // Snow in the air and on the ground, lighting the cloud from below.
        var snow = 0.0
        // Wood smoke, which lets only the sun's reds and oranges through.
        var smoke = 0.0
        // Mineral dust, which turns the sky tan.
        var dust = 0.0

        // Climate — the air over a city depends on where it is and on the
        // time of year, before any weather:
        // - Ozone is carried poleward (Brewer-Dobson circulation) and piles
        //   up through each hemisphere's winter, to peak in early spring:
        //   about 255 DU over the equator all year, over 420 DU in the far
        //   north in March, less of a swing in the south.
        // - Aerosols and water vapor are thickest in the northern tropics and
        //   subtropics (desert dust, monsoon humidity), with a second, smaller
        //   rise over the industrial mid-latitudes; polar air and the southern
        //   oceans are the cleanest on Earth. Summer air holds more of both.
        init(latitude: Double, date: Date) {
            let degToRad = Double.pi / 180.0
            // Sun's mean ecliptic longitude: 0° at the March equinox, 90° at
            // the June solstice.
            let daysSinceJ2000 = date.timeIntervalSince1970 / 86400.0 - 10957.5
            let season = (280.460 + 0.9856474 * daysSinceJ2000) * degToRad

            let isNorth = latitude >= 0.0
            let sinLatitude = sin(latitude * degToRad)
            let poleward = sinLatitude * sinLatitude

            let ozoneMean = 255.0 + (isNorth ? 125.0 : 95.0) * poleward
            let ozoneSwing = (isNorth ? 80.0 : 45.0) * poleward
            // Late March in the north, mid-October in the south
            let ozonePeak = (isNorth ? 10.0 : 200.0) * degToRad
            ozone = (ozoneMean + ozoneSwing * cos(season - ozonePeak)) / 300.0

            // Zonal-mean aerosol optical depth at 550 nm
            func bell(_ center: Double, _ width: Double) -> Double {
                let x = (latitude - center) / width
                return exp(-x * x)
            }
            var opticalDepth = 0.05 + 0.19 * bell(15.0, 21.0) + 0.04 * bell(38.0, 14.0)
            // Summer peaks a month after the solstice, as the air lags the
            // sun, and tells most outside the tropics
            let summer = cos(season - (isNorth ? 120.0 : 300.0) * degToRad)
            let seasonal = SkyColorGradient.smoothstep(from: 10.0, to: 40.0, value: abs(latitude))
            opticalDepth *= 1.0 + 0.25 * seasonal * summer
            // Three doublings from clear air (0.12) to the thickest haze. A
            // climate is an average, of clear days and hazy ones alike, so
            // it moves the sky only part of the way.
            haze = 0.6 * log2(opticalDepth / 0.12) / 3.0
        }

        // Weather — what each reported condition puts in the sky. A
        // condition names a kind of sky, and stands here for a typical one
        // of its kind; what the report measured, where that is at hand,
        // says which one this is.
        mutating func apply(_ condition: WeatherCondition, measured: Measurements? = nil) {
            // The least and most of the sky the condition can have under
            // cloud. One that says nothing of cloud leaves it open.
            var coverRange = 0.0...1.0
            switch condition {
            case .clear:
                coverRange = 0.0...0.12
            case .mostlyClear:
                cloud = 0.08; depth = 0.15; coverRange = 0.03...0.25
            case .partlyCloudy:
                cloud = 0.25; depth = 0.2; coverRange = 0.15...0.5
            case .mostlyCloudy:
                cloud = 0.6; depth = 0.25; coverRange = 0.45...0.85
            case .cloudy:
                cloud = 0.92; depth = 0.3; coverRange = 0.8...1.0

            case .foggy:
                fog = 1.0
            case .haze:
                haze += 0.7
            case .smoky:
                haze += 0.85; smoke = 1.0
            case .blowingDust:
                haze += 0.9; dust = 1.0
            case .hot:
                haze += 0.15
            case .frigid:
                haze -= 0.2
            case .breezy, .windy:
                haze -= 0.08

            case .sunShowers:
                cloud = 0.45; depth = 0.4
            case .drizzle, .freezingDrizzle:
                cloud = 1.0; depth = 0.5
            case .rain, .freezingRain, .sleet, .wintryMix:
                cloud = 1.0; depth = 0.7
            case .heavyRain, .hail:
                cloud = 1.0; depth = 0.9
            case .isolatedThunderstorms:
                cloud = 0.7; depth = 0.75
            case .scatteredThunderstorms:
                cloud = 0.8; depth = 0.85
            case .thunderstorms:
                cloud = 1.0; depth = 0.95
            case .strongStorms, .tropicalStorm, .hurricane:
                cloud = 1.0; depth = 1.0

            case .sunFlurries:
                cloud = 0.4; depth = 0.25; snow = 0.5
            case .flurries:
                cloud = 0.85; depth = 0.3; snow = 0.6
            case .snow:
                cloud = 1.0; depth = 0.4; snow = 1.0
            case .heavySnow:
                cloud = 1.0; depth = 0.55; snow = 1.0
            case .blowingSnow:
                cloud = 0.9; depth = 0.3; snow = 1.0; fog = 0.35
            case .blizzard:
                cloud = 1.0; depth = 0.5; snow = 1.0; fog = 0.5

            @unknown default:
                break
            }
            // Rain, snow and hail fall out of no less cloud than they stand
            // for here
            let isFalling = condition.isRainy || snow > 0.0 || condition == .hail
            if isFalling {
                coverRange = cloud...1.0
            }

            guard let measured else { return }

            cloud = min(max(measured.cloudCover, coverRange.lowerBound), coverRange.upperBound)
            if cloud > 0.0 && depth == 0.0 {
                // Cloud the condition didn't mention, as over a windy or a
                // hazy day: fair-weather cloud, for want of knowing more
                depth = 0.25
            }

            let kilometers = max(measured.visibility, 50.0) / 1000.0
            if condition == .foggy {
                // Fog proper closes the view in to under a kilometer; mist
                // lets some of the sky through
                fog = max(1.0 - SkyColorGradient.smoothstep(from: 1.0, to: 8.0, value: kilometers), 0.5)
            } else if !isFalling {
                // One sees as far as 3.912 over the air's extinction
                // (Koschmieder). Clear air's own scattering takes 0.012 per
                // km of that; the rest is aerosol, and takes over from the
                // climate's guess at it. WeatherKit gives ordinary clear air
                // about 25 km, polar air nearer 40 and a haze under 10, so
                // 25 km is the reference here.
                let aerosol = max(3.912 / kilometers - 0.012, 0.01)
                let seen = min(max(log2(aerosol / 0.1445) / 3.0, -0.5), 1.3)
                // A condition named for what is in the air has at least a
                // haze's worth of it, whatever the view
                let named = max(smoke, dust) > 0.0 ? 0.6 : (condition == .haze ? 0.45 : -1.0)
                haze = max(seen, named)
            }
        }
    }

    // MARK: - Measured weather

    // What a weather report measured, where its condition only names the
    // kind of sky. Codable, for the widgets' stores to keep with the
    // condition.
    struct Measurements: Equatable, Codable {
        // Share of the sky under cloud, 0...1, with thin high cloud counted
        // for less than the low cloud that grays a sky.
        var cloudCover: Double
        // How far one can see through the air, in meters.
        var visibility: Double

        init(cloudCover: Double, visibility: Double) {
            self.cloudCover = cloudCover
            self.visibility = visibility
        }

        init(_ weather: CurrentWeather) {
            // Cirrus veils the sky more than it hides it, so the share of
            // the cover that is high cloud counts for 70%
            let layers = weather.cloudCoverByAltitude
            let layered = layers.low + layers.medium + layers.high
            let highShare = layered > 0.0 ? layers.high / layered : 0.0
            cloudCover = weather.cloudCover * (1.0 - 0.3 * highShare)
            visibility = weather.visibility.converted(to: .meters).value
        }
    }

    // Looks up what was measured where `timeZoneIdentifier` is, by the
    // report that gave its weather as `condition`. Each target points this
    // at its own weather store as it launches. Where that has nothing, or
    // the condition isn't the one it last had from a report, the sky goes
    // by the condition alone.
    static var measurementsLookup: (@MainActor (_ timeZoneIdentifier: String, _ condition: WeatherCondition) -> Measurements?)?

    // MARK: - Moonlight

    // Above this solar elevation the sky is too bright for the moon to show
    // on it.
    private static let moonlightSunLimit = -6.0

    // How much the moon lights the night sky, 0...1. Its brightness falls
    // off steeply away from full (a half moon gives a tenth of a full moon's
    // light: Krisciunas & Schaefer 1991), and its light reaches the ground
    // in proportion to the sine of its altitude. Both go through a square
    // root, for the eye's compressive response in the dark.
    private static func moonlight(latitude: Double, longitude: Double, date: Date) -> Double {
        let altitude = MoonAstronomy.position(latitude: latitude, longitude: longitude, date: date).altitude
        guard altitude > -1.0 else { return 0.0 }
        // 0° at full moon, 180° at new moon
        let phaseAngle = abs(180.0 - MoonAstronomy.snapshot(for: date).ageDegrees)
        let magnitudes = 0.026 * phaseAngle + 4.0e-9 * pow(phaseAngle, 4)
        let brightness = pow(10.0, -0.4 * magnitudes)
        let reach = clamp01(sin((altitude + 1.0) * .pi / 180.0))
        return sqrt(brightness * reach)
    }

    // MARK: - Dawn/dusk blending

    // Smooth crossfade between the dawn and dusk palettes. Away from solar
    // noon/midnight the branches are used pure; within ±1 h of either the
    // weights ease through 0.5 so high-latitude low-noon days and midnight-sun
    // nights blend instead of snapping.
    private static func duskFactor(hoursFromSolarNoon t: Double) -> Double {
        let u = abs(t)
        if u <= 1.0 {
            let s = smoothstep01(u)
            return t >= 0 ? 0.5 + 0.5 * s : 0.5 - 0.5 * s
        }
        if u >= 11.0 {
            let s = smoothstep01(u - 11.0)
            return t >= 0 ? 1.0 - 0.5 * s : 0.5 * s
        }
        return t >= 0 ? 1.0 : 0.0
    }

    // MARK: - Sky model

    private typealias RGB = SIMD3<Double> // sRGB, 0...1
    private typealias Lab = SIMD3<Double> // OKLab (L, a, b)

    // The five stops, zenith → horizon, for a sun at `solarAltitude` over
    // `atmosphere`: the clear-air sky first, then what the air and the
    // weather each do to it. A pure function of its inputs.
    private static func stops(
        solarAltitude: Double,
        duskFactor: Double,
        atmosphere: Atmosphere,
        moonlight: Double,
        cloudsDrawnOver: Bool
    ) -> [Lab] {
        var sky = clearStops(solarAltitude: solarAltitude, duskFactor: duskFactor)
        applyOzone(atmosphere.ozone, to: &sky, solarAltitude: solarAltitude)
        applyHaze(atmosphere, to: &sky, solarAltitude: solarAltitude)
        applyMoonlight(moonlight, to: &sky, solarAltitude: solarAltitude)
        if atmosphere.cloud > 0.0 || atmosphere.fog > 0.0 {
            applyCloud(
                atmosphere,
                to: &sky,
                solarAltitude: solarAltitude,
                moonlight: moonlight,
                cloudsDrawnOver: cloudsDrawnOver
            )
        }
        return sky
    }

    // Clear air — the reference sky (aerosol optical depth 0.12, 300 DU of
    // ozone), from the keyframes below.
    private static func clearStops(solarAltitude: Double, duskFactor: Double) -> [Lab] {
        if duskFactor <= 0.0 {
            return interpolatedStops(at: solarAltitude, in: clearDawnFrames)
        }
        if duskFactor >= 1.0 {
            return interpolatedStops(at: solarAltitude, in: clearDuskFrames)
        }
        let dawn = interpolatedStops(at: solarAltitude, in: clearDawnFrames)
        let dusk = interpolatedStops(at: solarAltitude, in: clearDuskFrames)
        return zip(dawn, dusk).map { $0 + ($1 - $0) * duskFactor }
    }

    // Ozone — the Chappuis band soaks up orange light along the long,
    // grazing paths of twilight, and is what keeps the sky blue once the sun
    // has set: with none, the zenith would turn a dull straw-gray. In the
    // scattering model the twilight zenith's chroma rises nearly in
    // proportion to the column, so the far north's spring twilights are the
    // bluest on Earth and the tropics' the palest. Applied at 0.6 of that:
    // enough to tell one from the other without leaving the palette. By day
    // the paths are too short for the column to show.
    private static func applyOzone(_ ozone: Double, to sky: inout [Lab], solarAltitude: Double) {
        let twilight = smoothstep(from: -14.0, to: -7.0, value: solarAltitude)
            * (1.0 - smoothstep(from: 0.0, to: 8.0, value: solarAltitude))
        let gain = 0.6 * (ozone - 1.0) * twilight
        guard gain != 0.0 else { return }
        for index in sky.indices where sky[index].z < 0.0 {
            // Only a stop's blue: its warm glow is the sun's own color
            let blueness = clamp01(-sky[index].z / 0.05)
            let scale = 1.0 + gain * blueness
            sky[index].y *= scale
            sky[index].z *= scale
        }
    }

    // Haze — aerosols scatter all colors alike, and mostly forward (Mie).
    // By day they pour white light into the blue overhead, so the zenith
    // pales and brightens, while the horizon gives up its blue for the warm
    // gray of the dust along the long path to it. At twilight they stand
    // between the glow and the eye: the arch sinks into a dull rose murk.
    // Air cleaner than the reference does the opposite by half as much — a
    // deeper zenith, a sharper glow. Smoke and dust then color what light
    // they pass.
    private static func applyHaze(_ atmosphere: Atmosphere, to sky: inout [Lab], solarAltitude: Double) {
        let haze = min(max(atmosphere.haze, -1.0), 1.3)
        let thick = max(haze, 0.0)
        let clean = max(-haze, 0.0)
        let tint = max(atmosphere.smoke, atmosphere.dust)
        guard thick > 0.0 || clean > 0.0 || tint > 0.0 else { return }

        // How much sunlight there is in the air to scatter
        let daylight = smoothstep(from: -7.0, to: 8.0, value: solarAltitude)
        // Where the low sun's glow stands on the horizon
        let glow = smoothstep(from: -11.0, to: -4.0, value: solarAltitude)
            * (1.0 - smoothstep(from: 3.0, to: 11.0, value: solarAltitude))
        let lowSun = 1.0 - smoothstep(from: 2.0, to: 14.0, value: solarAltitude)

        // The color the haze itself takes in the light that reaches it: beige
        // under a high sun, dusty orange under a low one, mauve-gray after
        // sunset, and a faint warm gray off the city's lights at night.
        let veilA = 0.003 + 0.011 * lowSun * daylight + 0.004 * (1.0 - daylight)
        let veilB = 0.003 + (0.016 + 0.008 * lowSun) * daylight - 0.004 * glow * (1.0 - daylight)

        for index in sky.indices {
            let low = Double(index) / Double(sky.count - 1) // 0 zenith, 1 horizon
            var stop = sky[index]

            if thick > 0.0 {
                let lift = 0.12 * (1.0 - low) * (1.0 - 0.35 * low) - 0.012 * low * low
                stop.x += thick * (lift * daylight + 0.018 * (1.0 - daylight))
                stop.x -= thick * 0.085 * low * low * glow
                let fade = max(1.0 - thick * (0.56 - 0.12 * low), 0.2)
                stop.y *= fade
                stop.z *= fade
                let veil = thick * (0.3 + 0.7 * low * low)
                stop.y += veil * veilA
                stop.z += veil * veilB
            } else if clean > 0.0 {
                stop.x -= clean * 0.03 * (1.0 - low) * daylight
                stop.x += clean * 0.02 * low * glow
                let gain = 1.0 + clean * (0.12 + 0.12 * low * glow)
                stop.y *= gain
                stop.z *= gain
            }

            // Smoke soaks up blue light and passes the rest: an orange-brown
            // pall, darker than haze alone. Mineral dust scatters the long
            // wavelengths back as well: tan, and no darker.
            if tint > 0.0 {
                let lit = 0.25 + 0.75 * daylight
                if stop.z < 0.0 {
                    stop.y *= 1.0 - 0.7 * tint
                    stop.z *= 1.0 - 0.7 * tint
                }
                stop.x -= atmosphere.smoke * 0.05 * daylight
                stop.y += (atmosphere.smoke * 0.022 + atmosphere.dust * 0.013) * lit
                stop.z += (atmosphere.smoke * 0.046 + atmosphere.dust * 0.048) * lit
            }
            sky[index] = stop
        }
    }

    // Moonlight — the moon's light is sunlight, and the air scatters it the
    // same way: a moonlit sky is the day's blue, a few hundred thousand
    // times fainter. It lifts the night off black and toward blue, most
    // near the horizon where there is more air to scatter it.
    private static func applyMoonlight(_ moonlight: Double, to sky: inout [Lab], solarAltitude: Double) {
        let amount = moonlight * nightShare(solarAltitude: solarAltitude)
        guard amount > 0.0 else { return }
        for index in sky.indices {
            let low = Double(index) / Double(sky.count - 1)
            sky[index].x += amount * (0.040 + 0.030 * low)
            sky[index].y -= amount * 0.004
            sky[index].z -= amount * (0.030 + 0.012 * low)
        }
    }

    // 1 once the sun's light has gone from the sky, 0 while any of it shows.
    private static func nightShare(solarAltitude: Double) -> Double {
        1.0 - smoothstep(from: -13.0, to: moonlightSunLimit, value: solarAltitude)
    }

    // Cloud — water droplets scatter every wavelength alike, so cloud takes
    // its color from the light that falls on it. Broken cloud is lit by the
    // sun directly: white by day, gold to coral around sunrise and sunset.
    // A full deck is lit only from inside, by light that has lost its
    // direction and its color: grays whose brightness follows the sun's
    // elevation and thins with the deck's depth. Fog is the same cloud from
    // the inside.
    private static func applyCloud(
        _ atmosphere: Atmosphere,
        to sky: inout [Lab],
        solarAltitude: Double,
        moonlight: Double,
        cloudsDrawnOver: Bool
    ) {
        let daylight = smoothstep(from: -6.0, to: 12.0, value: solarAltitude)
        // A moonlit deck glows a little too
        let moonlit = 0.02 * moonlight * nightShare(solarAltitude: solarAltitude)

        if atmosphere.cloud > 0.0 {
            var deck = deckStops(
                solarAltitude: solarAltitude,
                depth: atmosphere.depth,
                snow: atmosphere.snow,
                daylight: daylight
            )
            for index in deck.indices {
                deck[index].x += moonlit
            }
            let grayed = deckShare(cloud: atmosphere.cloud)

            if cloudsDrawnOver {
                // The broken cloud is drawn over this sky: what is left to
                // it is the gray that shows in the gaps as the deck closes
                for index in sky.indices {
                    sky[index] += (deck[index] - sky[index]) * grayed
                }
            } else {
                // The sky's light as a whole: clear air and cloud by their
                // shares of it, with less and less clear air as the deck
                // closes
                let closed = grayed.squareRoot()
                let share = atmosphere.cloud + (1.0 - atmosphere.cloud) * grayed
                let horizon = sky[sky.count - 1]
                for index in sky.indices {
                    let low = Double(index) / Double(sky.count - 1)
                    // Sunlit cloud: the horizon's color, whitened by day, a
                    // little darker the higher up it is seen from below, and
                    // never darker than the sky behind it
                    var sunlit = horizon + (Lab(1.0, 0.0, 0.0) - horizon) * (0.06 + 0.54 * daylight)
                    sunlit.x -= (0.10 - 0.05 * daylight) * (1.0 - low)
                    sunlit.x = max(sunlit.x, sky[index].x + 0.03)
                    let cloud = sunlit + (deck[index] - sunlit) * closed
                    sky[index] += (cloud - sky[index]) * share
                }
            }
        }

        if atmosphere.fog > 0.0 {
            // Fog is a cloud seen from inside: its light comes from all
            // around, so it is brighter than a deck's base, nearly without
            // color, and evened out from top to bottom
            let deck = deckStops(
                solarAltitude: solarAltitude,
                depth: fogDepth,
                snow: atmosphere.snow,
                daylight: daylight
            )
            let mean = deck.reduce(Lab(), +) / Double(deck.count)
            for index in sky.indices {
                var fog = mean + (deck[index] - mean) * 0.4
                fog.x += 0.02 + 0.03 * daylight + moonlit
                fog.y *= 0.35
                fog.z *= 0.35
                sky[index] += (fog - sky[index]) * atmosphere.fog
            }
        }
    }

    // How thick a cloud fog is taken for.
    private static let fogDepth = 0.4

    // How much of the sky's color a deck takes over, gaps included, with
    // `cloud` of the sky under it: none while the cloud is broken, all of it
    // once it has closed.
    private static func deckShare(cloud: Double) -> Double {
        let closed = smoothstep(from: 0.4, to: 0.85, value: cloud)
        return closed * closed
    }

    // The base of a cloud deck of the given depth. The keyframes are a rain
    // deck (depth 0.7): thinner cloud passes more light and a trace of the
    // sky's blue, thicker less, and a storm's base turns slate blue by day.
    // Snow on the ground sends the light back up to the cloud, so a snow sky
    // is the brightest and whitest overcast.
    private static func deckStops(solarAltitude: Double, depth: Double, snow: Double, daylight: Double) -> [Lab] {
        var deck = interpolatedStops(at: solarAltitude, in: deckFrames)
        let thin = 0.7 - depth
        let storm = max(-thin, 0.0) / 0.3
        let chroma = 1.0 + 0.9 * storm * (0.3 + 0.7 * daylight) - 0.45 * snow
        for index in deck.indices {
            let low = Double(index) / Double(deck.count - 1)
            deck[index].x += thin * (0.06 + 0.22 * daylight) + snow * (0.015 + 0.055 * daylight)
            deck[index].y *= chroma
            deck[index].z *= chroma
            deck[index].z -= max(thin, 0.0) * 0.022 * daylight * (1.0 - 0.5 * low) * (1.0 - snow)
        }
        return deck
    }

    // MARK: - Palette keyframes

    private struct Keyframe {
        let altitude: Double // solar elevation in degrees
        let stops: [Lab]     // 5 stops, zenith → horizon, pre-converted to OKLab
    }

    private static func lab(_ r: Double, _ g: Double, _ b: Double) -> Lab {
        srgbToLab(RGB(r, g, b))
    }

    // Shared anchors: below -18° there is no solar contribution, so dawn and
    // dusk converge on the same night sky; above +15° both converge on the
    // same daytime Rayleigh blue. This guarantees seam-free branch blending.

    // Deep night (sun ≤ -24°): airglow, starlight and typical skyglow only.
    private static let deepNightStops: [Lab] = [
        lab(0.003, 0.005, 0.014),
        lab(0.005, 0.008, 0.022),
        lab(0.008, 0.012, 0.032),
        lab(0.012, 0.018, 0.045),
        lab(0.018, 0.026, 0.058),
    ]

    // Astronomical night boundary (-18°): last measurable trace of twilight.
    private static let nightStops: [Lab] = [
        lab(0.004, 0.007, 0.019),
        lab(0.007, 0.011, 0.029),
        lab(0.011, 0.017, 0.042),
        lab(0.017, 0.025, 0.058),
        lab(0.025, 0.035, 0.076),
    ]

    // Low sun (+15°): the zenith stands 75° from the sun, where Rayleigh
    // scattering is weakest — the day's deepest blue — while the long path
    // to the horizon keeps a last trace of warmth.
    private static let dayLowStops: [Lab] = [
        lab(0.139, 0.381, 0.736),
        lab(0.276, 0.511, 0.821),
        lab(0.475, 0.657, 0.885),
        lab(0.686, 0.794, 0.913),
        lab(0.860, 0.890, 0.922),
    ]

    // Mid sun (+30°): fully developed clear-sky Rayleigh gradient, at its
    // most saturated.
    private static let dayMidStops: [Lab] = [
        lab(0.110, 0.395, 0.785),
        lab(0.238, 0.517, 0.857),
        lab(0.427, 0.650, 0.908),
        lab(0.656, 0.797, 0.946),
        lab(0.835, 0.906, 0.976),
    ]

    // High sun (+50°): more light from overhead, shorter paths everywhere.
    private static let dayHighStops: [Lab] = [
        lab(0.137, 0.424, 0.809),
        lab(0.270, 0.544, 0.882),
        lab(0.464, 0.683, 0.933),
        lab(0.687, 0.824, 0.956),
        lab(0.851, 0.919, 0.980),
    ]

    // Overhead sun (≥ +70°, tropical and summer noons): the sun's aureole
    // reaches the zenith, which brightens and pales toward it, and the sky
    // evens out from top to bottom.
    private static let dayOverheadStops: [Lab] = [
        lab(0.196, 0.462, 0.822),
        lab(0.318, 0.579, 0.896),
        lab(0.502, 0.711, 0.945),
        lab(0.713, 0.841, 0.964),
        lab(0.861, 0.927, 0.985),
    ]

    // Dawn branch: overnight aerosol settling gives a cleaner atmosphere —
    // cooler, rosier, more delicate colors than the evening equivalents.
    private static let clearDawnFrames: [Keyframe] = [
        Keyframe(altitude: -24.0, stops: deepNightStops),
        Keyframe(altitude: -18.0, stops: nightStops),
        // Astronomical → nautical dawn: first scattered light, deep indigo.
        Keyframe(altitude: -12.0, stops: [
            lab(0.014, 0.028, 0.095),
            lab(0.026, 0.048, 0.145),
            lab(0.045, 0.075, 0.210),
            lab(0.080, 0.110, 0.285),
            lab(0.130, 0.155, 0.350),
        ]),
        // Civil dawn / blue hour: Chappuis-band blue with first warm hint.
        Keyframe(altitude: -6.0, stops: [
            lab(0.045, 0.095, 0.27),
            lab(0.085, 0.150, 0.37),
            lab(0.160, 0.230, 0.49),
            lab(0.300, 0.320, 0.57),
            lab(0.520, 0.410, 0.54),
        ]),
        // Dawn glow: rose-lavender twilight arch over a coral horizon.
        Keyframe(altitude: -4.0, stops: [
            lab(0.08, 0.16, 0.37),
            lab(0.17, 0.25, 0.48),
            lab(0.37, 0.35, 0.57),
            lab(0.64, 0.47, 0.59),
            lab(0.90, 0.59, 0.50),
        ]),
        // Sunrise (disc on horizon, -0.833° = refraction + solar radius):
        // the rose thins to lavender overhead as peach spreads below.
        Keyframe(altitude: -0.833, stops: [
            lab(0.142, 0.280, 0.535),
            lab(0.324, 0.402, 0.616),
            lab(0.615, 0.528, 0.643),
            lab(0.877, 0.634, 0.550),
            lab(0.993, 0.719, 0.465),
        ]),
        // Morning golden hour: long slant path still reddens the horizon.
        Keyframe(altitude: 2.0, stops: [
            lab(0.174, 0.346, 0.633),
            lab(0.371, 0.488, 0.716),
            lab(0.639, 0.652, 0.766),
            lab(0.870, 0.781, 0.717),
            lab(0.989, 0.846, 0.643),
        ]),
        // Low morning sun: warmth drains, ivory haze lingers at the horizon.
        Keyframe(altitude: 6.0, stops: [
            lab(0.159, 0.374, 0.705),
            lab(0.318, 0.507, 0.785),
            lab(0.545, 0.664, 0.847),
            lab(0.766, 0.798, 0.855),
            lab(0.938, 0.886, 0.809),
        ]),
        Keyframe(altitude: 15.0, stops: dayLowStops),
        Keyframe(altitude: 30.0, stops: dayMidStops),
        Keyframe(altitude: 50.0, stops: dayHighStops),
        Keyframe(altitude: 70.0, stops: dayOverheadStops),
    ]

    // Dusk branch: daytime convection loads the air with aerosols and
    // moisture — richer golds, burnt oranges and violet in the twilight arch.
    private static let clearDuskFrames: [Keyframe] = [
        Keyframe(altitude: -24.0, stops: deepNightStops),
        Keyframe(altitude: -18.0, stops: nightStops),
        // Nautical dusk: last violet glow, slightly warmer than dawn indigo.
        Keyframe(altitude: -12.0, stops: [
            lab(0.015, 0.027, 0.090),
            lab(0.028, 0.046, 0.140),
            lab(0.050, 0.072, 0.200),
            lab(0.088, 0.100, 0.270),
            lab(0.150, 0.140, 0.320),
        ]),
        // Civil dusk / blue hour: fading rose-violet over deep blue.
        Keyframe(altitude: -6.0, stops: [
            lab(0.040, 0.085, 0.25),
            lab(0.075, 0.135, 0.35),
            lab(0.150, 0.200, 0.46),
            lab(0.310, 0.280, 0.52),
            lab(0.570, 0.370, 0.44),
        ]),
        // Sunset afterglow: violet arch over rose-red and burnt orange. The
        // purple light peaks here, with the sun 4° down.
        Keyframe(altitude: -4.0, stops: [
            lab(0.075, 0.145, 0.34),
            lab(0.160, 0.220, 0.44),
            lab(0.390, 0.310, 0.52),
            lab(0.700, 0.410, 0.47),
            lab(0.940, 0.510, 0.35),
        ]),
        // Sunset (disc on horizon): maximum reddening, air mass ≈ 38. Still
        // more orange than rose: the pinks belong to the afterglow.
        Keyframe(altitude: -0.833, stops: [
            lab(0.163, 0.270, 0.497),
            lab(0.355, 0.373, 0.555),
            lab(0.668, 0.495, 0.534),
            lab(0.945, 0.576, 0.407),
            lab(1.00, 0.62, 0.33),
        ]),
        // Evening golden hour: aerosol-rich gold, warmer than the morning.
        Keyframe(altitude: 2.0, stops: [
            lab(0.200, 0.346, 0.606),
            lab(0.410, 0.483, 0.673),
            lab(0.698, 0.622, 0.670),
            lab(0.909, 0.739, 0.595),
            lab(0.996, 0.797, 0.517),
        ]),
        // Low evening sun: warm ivory horizon under a softening blue.
        Keyframe(altitude: 6.0, stops: [
            lab(0.176, 0.377, 0.688),
            lab(0.352, 0.509, 0.769),
            lab(0.582, 0.661, 0.819),
            lab(0.821, 0.781, 0.749),
            lab(0.968, 0.872, 0.721),
        ]),
        Keyframe(altitude: 15.0, stops: dayLowStops),
        Keyframe(altitude: 30.0, stops: dayMidStops),
        Keyframe(altitude: 50.0, stops: dayHighStops),
        Keyframe(altitude: 70.0, stops: dayOverheadStops),
    ]

    // Cloud deck (nimbostratus, the base of a rain cloud): droplet Mie
    // scattering is wavelength-independent, so hue collapses to cool neutral
    // grays whose brightness simply tracks solar elevation. Warm
    // sunrise/sunset hues never reach the cloud base. Symmetric — no
    // dawn/dusk split.
    private static let deckFrames: [Keyframe] = [
        // Night: dark slate, cloud base faintly lit by skyglow.
        Keyframe(altitude: -18.0, stops: [
            lab(0.070, 0.080, 0.110),
            lab(0.090, 0.100, 0.135),
            lab(0.110, 0.120, 0.160),
            lab(0.135, 0.145, 0.190),
            lab(0.165, 0.175, 0.225),
        ]),
        // Nautical twilight: darkness lifts into cold steel-blue.
        Keyframe(altitude: -12.0, stops: [
            lab(0.085, 0.095, 0.130),
            lab(0.105, 0.115, 0.155),
            lab(0.130, 0.140, 0.185),
            lab(0.160, 0.170, 0.220),
            lab(0.195, 0.205, 0.255),
        ]),
        // Civil twilight: diffuse light grows, still neutral-cool.
        Keyframe(altitude: -6.0, stops: [
            lab(0.115, 0.125, 0.170),
            lab(0.145, 0.155, 0.205),
            lab(0.175, 0.185, 0.240),
            lab(0.215, 0.225, 0.280),
            lab(0.255, 0.265, 0.315),
        ]),
        // Sun at horizon: brighter from geometry alone, no warmth.
        Keyframe(altitude: -0.833, stops: [
            lab(0.175, 0.190, 0.245),
            lab(0.220, 0.235, 0.290),
            lab(0.265, 0.280, 0.335),
            lab(0.315, 0.330, 0.380),
            lab(0.365, 0.375, 0.420),
        ]),
        // Low sun: silver-blue overcast building toward full daylight.
        Keyframe(altitude: 6.0, stops: [
            lab(0.285, 0.305, 0.365),
            lab(0.345, 0.365, 0.420),
            lab(0.405, 0.425, 0.475),
            lab(0.465, 0.485, 0.525),
            lab(0.515, 0.535, 0.575),
        ]),
        // Mid sun: high diffuse skylight through the cloud deck.
        Keyframe(altitude: 15.0, stops: [
            lab(0.365, 0.385, 0.450),
            lab(0.430, 0.450, 0.505),
            lab(0.490, 0.510, 0.555),
            lab(0.545, 0.565, 0.605),
            lab(0.590, 0.610, 0.650),
        ]),
        // High sun: brightest the overcast sky gets, still desaturated.
        Keyframe(altitude: 30.0, stops: [
            lab(0.420, 0.440, 0.510),
            lab(0.480, 0.500, 0.545),
            lab(0.530, 0.550, 0.590),
            lab(0.575, 0.595, 0.630),
            lab(0.610, 0.630, 0.670),
        ]),
    ]

    // MARK: - Keyframe interpolation

    // Smoothstep easing inside each altitude segment gives zero-slope joins
    // at every keyframe, so the ramp is C¹-continuous across the whole day.
    private static func interpolatedStops(at altitude: Double, in frames: [Keyframe]) -> [Lab] {
        guard let first = frames.first, let last = frames.last else { return [] }
        if altitude <= first.altitude { return first.stops }
        if altitude >= last.altitude { return last.stops }
        for index in 1..<frames.count where altitude < frames[index].altitude {
            let lower = frames[index - 1]
            let upper = frames[index]
            let t = smoothstep01((altitude - lower.altitude) / (upper.altitude - lower.altitude))
            return zip(lower.stops, upper.stops).map { $0 + ($1 - $0) * t }
        }
        return last.stops
    }

    // MARK: - OKLab color space (Björn Ottosson)

    // Interpolating in OKLab keeps perceived lightness and hue moving
    // uniformly — sRGB lerps would pass through muddy gray between the
    // saturated twilight hues.

    private static func srgbToLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func linearToSrgb(_ c: Double) -> Double {
        let v = max(0.0, c)
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055
    }

    private static func srgbToLab(_ rgb: RGB) -> Lab {
        let r = srgbToLinear(rgb.x)
        let g = srgbToLinear(rgb.y)
        let b = srgbToLinear(rgb.z)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return Lab(
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    private static func labToLinear(_ lab: Lab) -> RGB {
        let l0 = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z
        let m0 = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z
        let s0 = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z
        let l = l0 * l0 * l0
        let m = m0 * m0 * m0
        let s = s0 * s0 * s0
        return RGB(
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        )
    }

    // A color the air or the weather has pushed past what sRGB can show is
    // brought back by giving up chroma, not by clipping its channels, which
    // would swing its hue.
    private static func labToSrgb(_ lab: Lab) -> RGB {
        var color = Lab(clamp01(lab.x), lab.y, lab.z)
        var linear = labToLinear(color)
        var passes = 0
        while (linear.min() < -0.0005 || linear.max() > 1.0005) && passes < 12 {
            color.y *= 0.92
            color.z *= 0.92
            linear = labToLinear(color)
            passes += 1
        }
        return RGB(
            clamp01(linearToSrgb(linear.x)),
            clamp01(linearToSrgb(linear.y)),
            clamp01(linearToSrgb(linear.z))
        )
    }

    // MARK: - Math helpers

    private static func clamp01(_ value: Double) -> Double {
        min(max(value, 0.0), 1.0)
    }

    private static func smoothstep01(_ x: Double) -> Double {
        let t = clamp01(x)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func smoothstep(from edge0: Double, to edge1: Double, value: Double) -> Double {
        smoothstep01((value - edge0) / (edge1 - edge0))
    }
}
