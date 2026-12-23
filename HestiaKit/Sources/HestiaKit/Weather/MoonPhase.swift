import Foundation

/// The Moon's phase at an instant (#117), from the instant alone: no service,
/// no place, and nothing about whether the Moon is above the horizon.
///
/// The phase is the Moon's geocentric ecliptic longitude less the Sun's, by
/// the largest terms of the low-precision series in J. Meeus, *Astronomical
/// Algorithms*, chapters 25 and 47. Against the US Naval Observatory's
/// principal phases (and Meeus's examples of 1977 and 2044) the times are
/// within 15 minutes (6 at worst in those), so a phase that close to midnight
/// may show the neighbouring date.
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
        // Julian centuries from J2000 in Terrestrial Time, 69 s ahead of UTC.
        let days = (date.timeIntervalSince1970 + 69) / 86_400 + 2_440_587.5 - 2_451_545
        let t = days / 36_525
        func sine(_ degrees: Double) -> Double { sin(degrees.truncatingRemainder(dividingBy: 360) * .pi / 180) }

        // The Moon's mean longitude, mean elongation, the Sun's and the
        // Moon's mean anomalies and the argument of latitude.
        let mean = 218.3164477 + 481_267.88123421 * t
        let d = 297.8501921 + 445_267.1114034 * t
        let sun = 357.5291092 + 35_999.0502909 * t
        let moon = 134.9633964 + 477_198.8675055 * t
        let f = 93.2720950 + 483_202.0175233 * t

        let moonTerms: [(Double, Double)] = [
            (6.288774, moon), (1.274027, 2 * d - moon), (0.658314, 2 * d), (0.213618, 2 * moon),
            (-0.185116, sun), (-0.114332, 2 * f), (0.058793, 2 * d - 2 * moon), (0.057066, 2 * d - sun - moon),
            (0.053322, 2 * d + moon), (0.045758, 2 * d - sun), (-0.040923, sun - moon), (-0.034720, d),
            (-0.030383, sun + moon), (0.015327, 2 * d - 2 * f),
        ]
        let moonLongitude = moonTerms.reduce(mean) { $0 + $1.0 * sine($1.1) }
        // Less 0.00569° of aberration.
        let sunLongitude = 280.46646 + 36_000.76983 * t - 0.00569
            + (1.914602 - 0.004817 * t) * sine(sun) + 0.019993 * sine(2 * sun) + 0.000289 * sine(3 * sun)

        let turn = (moonLongitude - sunLongitude).truncatingRemainder(dividingBy: 360)
        return turn < 0 ? turn + 360 : turn
    }
}
