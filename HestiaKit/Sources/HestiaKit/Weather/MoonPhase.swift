import Foundation

/// The Moon's phase at an instant (#117), from the instant alone: no service,
/// no place, and nothing about whether the Moon is above the horizon
/// (`MoonPosition` says that).
///
/// The phase is the Moon's geocentric ecliptic longitude less the Sun's, by
/// the largest terms of the low-precision series in J. Meeus, *Astronomical
/// Algorithms*, chapters 25 and 47. Against the US Naval Observatory's
/// principal phases (and Meeus's examples of 1977 and 2044) the times are
/// within 15 minutes (6 at worst in those).
public struct MoonPhase: Equatable, Sendable {
    /// The Moon east of the Sun, in degrees from 0 to 360: 0 new, 90 first
    /// quarter, 180 full, 270 last quarter.
    public let elongation: Double

    public enum Name: CaseIterable, Sendable {
        case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent
    }

    /// One of the four phases that happen at an instant.
    public struct Principal: Equatable, Sendable {
        public enum Kind: Int, CaseIterable, Sendable {
            case new, firstQuarter, full, lastQuarter

            public var phase: MoonPhase { MoonPhase(elongation: Double(rawValue) * 90) }
        }

        public let kind: Kind
        public let date: Date
    }

    public init(elongation: Double) {
        let turn = elongation.truncatingRemainder(dividingBy: 360)
        self.elongation = turn < 0 ? turn + 360 : turn
    }

    public init(at date: Date) {
        self.init(elongation: Self.elongation(at: date))
    }

    /// The share of the disc lit, 0 to 1.
    public var illumination: Double { (1 - cos(elongation * .pi / 180)) / 2 }

    /// The lit part grows; north of the equator it is on the right.
    public var isWaxing: Bool { elongation < 180 }

    /// A principal phase keeps its name for about half a day either side.
    public var name: Name {
        let quarter = (elongation / 90).rounded()
        if abs(elongation - quarter * 90) <= 6 {
            return [.new, .firstQuarter, .full, .lastQuarter][Int(quarter) % 4]
        }
        return [.waxingCrescent, .waxingGibbous, .waningGibbous, .waningCrescent][Int(elongation / 90) % 4]
    }

    /// The next `count` principal phases after `date`, in order.
    public static func principals(_ count: Int, after date: Date) -> [Principal] {
        var quarter = Int(elongation(at: date) / 90)
        var guess = date
        return (0..<max(count, 0)).map { _ in
            quarter += 1
            let kind = Principal.Kind(rawValue: quarter % 4)!
            let found = instant(of: kind.phase.elongation, near: guess)
            // A quarter of the month on: near enough to start the next from.
            guess = found.addingTimeInterval(synodicMonth / 4)
            return Principal(kind: kind, date: found)
        }
    }

    private static let synodicMonth: TimeInterval = 29.530589 * 86_400

    /// When the elongation is `target`, searching from no more than half a
    /// month away. It grows by 11 to 14.5 degrees a day, so steps at the mean
    /// rate close in fast.
    private static func instant(of target: Double, near start: Date) -> Date {
        var date = start
        for _ in 0..<12 {
            let missing = (target - elongation(at: date)).remainder(dividingBy: 360)
            date += missing / 360 * synodicMonth
        }
        return date
    }

    private static func elongation(at date: Date) -> Double {
        let series = MoonSeries(at: date)
        let turn = (series.longitude - series.sunLongitude).truncatingRemainder(dividingBy: 360)
        return turn < 0 ? turn + 360 : turn
    }
}

/// Where the Moon stands in the sky of a place (#149): what the phase alone
/// doesn't say.
///
/// From the largest terms of the same series, turned to the place and lowered
/// by the Moon's parallax. Against JPL Horizons rise and set are within three
/// minutes and the altitude within 0.2 degrees.
public struct MoonPosition: Equatable, Sendable {
    /// Degrees of the disc's middle above the horizon, below it negative, without the
    /// air's refraction.
    public let altitude: Double
    /// Degrees from north through east, 0 to 360.
    public let azimuth: Double
    /// The upper edge is above the horizon, by the usual 34' of refraction.
    public let isUp: Bool

    /// From where things rise, 0, to where they set, 1: a sky seen as the sun
    /// crosses it from the left, on either side of the equator.
    public var across: Double { (1 - sin(azimuth * .pi / 180)) / 2 }

    public init(at date: Date, from place: WeatherLocation) {
        func radians(_ degrees: Double) -> Double { degrees.truncatingRemainder(dividingBy: 360) * .pi / 180 }
        let series = MoonSeries(at: date)
        let (longitude, latitude) = (radians(series.longitude), radians(series.latitude))
        let tilt = radians(23.4393 - 0.0130 * series.centuries)
        // Along the equator, then west of the place's meridian.
        let ascension = atan2(sin(longitude) * cos(tilt) - tan(latitude) * sin(tilt), cos(longitude))
        let declination = asin(sin(latitude) * cos(tilt) + cos(latitude) * sin(tilt) * sin(longitude))
        let days = date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545
        let hour = radians(280.46061837 + 360.98564736629 * days + place.longitude) - ascension
        let north = radians(place.latitude)
        let high = asin(sin(north) * sin(declination) + cos(north) * cos(declination) * cos(hour))
        let south = atan2(sin(hour) * cos(declination), cos(hour) * cos(declination) * sin(north) - sin(declination) * cos(north))
        let turn = south * 180 / .pi + 180
        altitude = (high - radians(series.parallax) * cos(high)) * 180 / .pi
        azimuth = turn >= 360 ? turn - 360 : turn
        // The disc's half is 0.2725 of the parallax.
        isUp = altitude > -(34.0 / 60 + 0.2725 * series.parallax)
    }
}

/// The Moon's and the Sun's places among the stars at an instant, seen from
/// the Earth's middle, in degrees.
private struct MoonSeries {
    /// Julian centuries from J2000 in Terrestrial Time.
    let centuries: Double
    let longitude: Double
    let latitude: Double
    /// How far the Moon at the horizon stands lower for someone on the ground.
    let parallax: Double
    let sunLongitude: Double

    init(at date: Date) {
        // Terrestrial Time is 69 s ahead of UTC.
        let t = ((date.timeIntervalSince1970 + 69) / 86_400 + 2_440_587.5 - 2_451_545) / 36_525
        centuries = t
        func sine(_ degrees: Double) -> Double { sin(degrees.truncatingRemainder(dividingBy: 360) * .pi / 180) }
        func cosine(_ degrees: Double) -> Double { sine(degrees + 90) }

        // The Moon's mean longitude, mean elongation, the Sun's and the
        // Moon's mean anomalies and the argument of latitude.
        let mean = 218.3164477 + 481_267.88123421 * t
        let d = 297.8501921 + 445_267.1114034 * t
        let sun = 357.5291092 + 35_999.0502909 * t
        let moon = 134.9633964 + 477_198.8675055 * t
        let f = 93.2720950 + 483_202.0175233 * t

        let longitudes: [(Double, Double)] = [
            (6.288774, moon), (1.274027, 2 * d - moon), (0.658314, 2 * d), (0.213618, 2 * moon),
            (-0.185116, sun), (-0.114332, 2 * f), (0.058793, 2 * d - 2 * moon), (0.057066, 2 * d - sun - moon),
            (0.053322, 2 * d + moon), (0.045758, 2 * d - sun), (-0.040923, sun - moon), (-0.034720, d),
            (-0.030383, sun + moon), (0.015327, 2 * d - 2 * f),
        ]
        longitude = longitudes.reduce(mean) { $0 + $1.0 * sine($1.1) }
        let latitudes: [(Double, Double)] = [
            (5.128122, f), (0.280602, moon + f), (0.277693, moon - f), (0.173237, 2 * d - f),
            (0.055413, 2 * d - moon + f), (0.046271, 2 * d - moon - f), (0.032573, 2 * d + f), (0.017198, 2 * moon + f),
        ]
        latitude = latitudes.reduce(0) { $0 + $1.0 * sine($1.1) }
        parallax = 0.9508 + 0.0518 * cosine(moon) + 0.0095 * cosine(2 * d - moon)
            + 0.0078 * cosine(2 * d) + 0.0028 * cosine(2 * moon)
        // Less 0.00569° of aberration.
        sunLongitude = 280.46646 + 36_000.76983 * t - 0.00569
            + (1.914602 - 0.004817 * t) * sine(sun) + 0.019993 * sine(2 * sun) + 0.000289 * sine(3 * sun)
    }
}
