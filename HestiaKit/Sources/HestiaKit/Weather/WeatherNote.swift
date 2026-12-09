import Foundation

/// The short note in serif on Ambient and Glance: what to wear, and when rain
/// or snow comes ("Coat. Rain from 18:00."). Looks twelve hours ahead.
public struct WeatherNote: Equatable, Sendable {
    public enum Wear: Equatable, Sendable {
        case warmCoat, coat, jacket
    }

    public enum Sky: Equatable, Sendable {
        /// Dry now; it starts in the hour at this date.
        case from(Precipitation, Date)
        /// Falling now; the first dry hour starts at this date.
        case until(Precipitation, Date)
        /// Falling now and for the whole twelve hours.
        case continues(Precipitation)
        case dry
    }

    public static let horizon = 12

    /// Nil when it's warm enough to need nothing.
    public var wear: Wear?
    public var sky: Sky

    public init(_ report: WeatherReport, now: Date) {
        let ahead = report.hours(from: now, count: Self.horizon)

        let coldest = ([report.now.temperature, report.now.feelsLike].compactMap { $0 }
            + ahead.map(\.temperature)).min() ?? report.now.temperature
        switch coldest {
        case ...0: wear = .warmCoat
        case ...10: wear = .coat
        case ...17: wear = .jacket
        default: wear = nil
        }

        // The hour underway counts as "now" when the current sky says nothing.
        let fallingNow = report.now.condition.precipitation ?? ahead.first?.precipitation
        if let falling = fallingNow {
            if let dry = ahead.first(where: { $0.precipitation == nil && $0.date > now }) {
                sky = .until(falling, dry.date)
            } else {
                sky = .continues(falling)
            }
        } else if let wet = ahead.first(where: { $0.precipitation != nil }), let kind = wet.precipitation {
            sky = .from(kind, wet.date)
        } else {
            sky = .dry
        }
    }
}
