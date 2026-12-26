//
//  Season.swift
//  touchtime
//
//  Created on 21/12/2026.
//

import Foundation

enum Season {
    case spring
    case summer
    case autumn
    case winter

    /// SF Symbol of the season.
    var symbolName: String {
        switch self {
        case .spring:
            return "camera.macro" // A flower
        case .summer:
            return "beach.umbrella.fill"
        case .autumn:
            return "leaf.fill"
        case .winter:
            return "snowflake"
        }
    }

    /// User-facing name of the season.
    var localizedName: String {
        switch self {
        case .spring:
            return String(localized: "Spring")
        case .summer:
            return String(localized: "Summer")
        case .autumn:
            return String(localized: "Autumn")
        case .winter:
            return String(localized: "Winter")
        }
    }
}

/// The astronomical season of one whole local day, which runs from an equinox
/// or solstice to the next. The day one of them falls in is the first day of
/// the season it starts.
struct SeasonPeriod {
    let season: Season
    /// The equinox or solstice that starts the season.
    let start: Date
    /// The one that ends it, and starts the next.
    let end: Date

    /// The season of the local day containing `date` in `timeZone`. South of
    /// the equator it's the opposite one.
    init(containing date: Date, latitude: Double, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let year = calendar.component(.year, from: date)
        let dayEnd = calendar.dateInterval(of: .day, for: date)?.end ?? date

        // Winter spans the new year, so the years on either side too
        let turningPoints = (year - 1...year + 1).flatMap { Self.turningPoints(in: $0) }
        let index = turningPoints.lastIndex { $0 < dayEnd } ?? 0
        start = turningPoints[index]
        end = turningPoints[index + 1]

        // Every year's first turning point is the March equinox
        let seasonsFromMarch: [Season] = latitude < 0
            ? [.autumn, .winter, .spring, .summer]
            : [.spring, .summer, .autumn, .winter]
        season = seasonsFromMarch[index % 4]
    }

    /// All four seasons in order, from the one of the local day containing
    /// `date` in `timeZone`.
    static func cycle(from date: Date, latitude: Double, timeZone: TimeZone) -> [SeasonPeriod] {
        let current = SeasonPeriod(containing: date, latitude: latitude, timeZone: timeZone)
        // The day a season ends is the first day of the next
        let periods = sequence(first: current) { period in
            SeasonPeriod(containing: period.end, latitude: latitude, timeZone: timeZone)
        }
        return Array(periods.prefix(4))
    }

    // MARK: - Equinoxes and solstices

    /// A year's March equinox, June solstice, September equinox and December
    /// solstice, to within a minute. Meeus, Astronomical Algorithms, chapter 27.
    private static func turningPoints(in year: Int) -> [Date] {
        let millennia = Double(year - 2000) / 1000

        return meanTurningPoints.map { coefficients in
            let meanJulianDay = coefficients.reversed().reduce(0) { $0 * millennia + $1 }

            // The moon and the planets pull the Earth a few minutes off the mean
            let centuries = (meanJulianDay - 2451545) / 36525
            let anomaly = (35999.373 * centuries - 2.47) * .pi / 180
            let speed = 1 + 0.0334 * cos(anomaly) + 0.0007 * cos(2 * anomaly)
            let perturbation = periodicTerms.reduce(0) { sum, term in
                sum + term.amplitude * cos((term.phase + term.rate * centuries) * .pi / 180)
            }
            let julianDay = meanJulianDay + 0.00001 * perturbation / speed

            // Terrestrial Time, 69 s ahead of the clock in the 2020s
            return Date(timeIntervalSince1970: (julianDay - 2440587.5) * 86400 - 69)
        }
    }

    /// Mean Julian day of each turning point, as a polynomial in millennia
    /// since 2000, for the years 1000 to 3000.
    private static let meanTurningPoints: [[Double]] = [
        [2451623.80984, 365242.37404, 0.05169, -0.00411, -0.00057],
        [2451716.56767, 365241.62603, 0.00325, 0.00888, -0.00030],
        [2451810.21715, 365242.01767, -0.11575, 0.00337, 0.00078],
        [2451900.05952, 365242.74049, -0.06223, -0.00823, 0.00032]
    ]

    /// Amplitudes in 0.00001 days, phases in degrees, rates in degrees a century.
    private static let periodicTerms: [(amplitude: Double, phase: Double, rate: Double)] = [
        (485, 324.96, 1934.136),
        (203, 337.23, 32964.467),
        (199, 342.08, 20.186),
        (182, 27.85, 445267.112),
        (156, 73.14, 45036.886),
        (136, 171.52, 22518.443),
        (77, 222.54, 65928.934),
        (74, 296.72, 3034.906),
        (70, 243.58, 9037.513),
        (58, 119.81, 33718.147),
        (52, 297.17, 150.678),
        (50, 21.02, 2281.226),
        (45, 247.54, 29929.562),
        (44, 325.15, 31555.956),
        (29, 60.93, 4443.417),
        (18, 155.12, 67555.328),
        (17, 288.79, 4562.452),
        (16, 198.04, 62894.029),
        (14, 199.76, 31436.921),
        (12, 95.39, 14577.848),
        (12, 287.11, 31931.756),
        (12, 320.81, 34777.259),
        (9, 227.73, 1222.114),
        (8, 15.45, 16859.074)
    ]
}
