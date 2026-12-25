import Foundation

/// When to fetch weather again, and how old kept weather may get.
///
/// - Refresh every 20 minutes (the design's 15–30; about 2,200 calls a month
///   for one panel, well inside WeatherKit's 500,000).
/// - After a failed try wait 5 minutes, or 1 minute when there is nothing to
///   show yet.
/// - Weather older than 40 minutes is marked with its age; older than a day it
///   is no longer shown.
public struct WeatherRefresh: Equatable, Sendable {
    public var interval: TimeInterval = 20 * 60
    public var retry: TimeInterval = 5 * 60
    public var firstRetry: TimeInterval = 60
    public var staleAfter: TimeInterval = 40 * 60
    public var dropAfter: TimeInterval = 24 * 60 * 60

    public init() {}

    /// The same after so many failed tries in a row: each doubles the wait, up
    /// to the usual interval.
    public func backingOff(after failures: Int) -> WeatherRefresh {
        let times = pow(2, Double(min(max(failures - 1, 0), 10)))
        var slower = self
        slower.retry = min(retry * times, interval)
        slower.firstRetry = min(firstRetry * times, interval)
        return slower
    }

    public enum Age: Equatable, Sendable {
        case fresh
        case minutes(Int)
        case hours(Int)
        case days(Int)
    }

    /// `fetchedAt` is the kept weather's time; `lastAttempt` the last try,
    /// whether it worked or not.
    public func isDue(fetchedAt: Date?, lastAttempt: Date?, now: Date) -> Bool {
        // Never more often than the retry wait, whatever the kept weather's time.
        if let lastAttempt, lastAttempt <= now {
            let wait = fetchedAt == nil ? firstRetry : retry
            if now.timeIntervalSince(lastAttempt) < wait { return false }
        }
        guard let fetchedAt else { return true }
        if fetchedAt > now { return true }  // the clock went back
        return now.timeIntervalSince(fetchedAt) >= interval
    }

    public func age(of fetchedAt: Date, now: Date) -> Age {
        let seconds = now.timeIntervalSince(fetchedAt)
        guard seconds >= staleAfter else { return .fresh }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return .minutes(minutes) }
        if minutes < 24 * 60 { return .hours(minutes / 60) }
        return .days(minutes / (24 * 60))
    }

    public func isUsable(fetchedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(fetchedAt) <= dropAfter
    }
}

/// Which source Settings picked.
public enum WeatherSourceChoice: String, Codable, CaseIterable, Sendable {
    /// Home Assistant's weather when signed in, else Apple Weather.
    case automatic
    case apple
    case homeAssistant

    /// The sources to try, in order. Automatic falls back to Apple Weather when
    /// Home Assistant has none to give.
    public func order(signedIn: Bool) -> [WeatherProvider] {
        switch self {
        case .automatic: signedIn ? [.homeAssistant, .apple] : [.apple]
        case .apple: [.apple]
        case .homeAssistant: signedIn ? [.homeAssistant] : []
        }
    }
}

/// Numbers as the panel shows them.
public enum WeatherText {
    /// Whole degrees with a degree sign, in the region's unit ("6°", "44°").
    public static func temperature(_ celsius: Double, locale: Locale) -> String {
        let unit = UnitTemperature(forLocale: locale, usage: .weather)
        var value = Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).value.rounded()
        if value == 0 { value = 0 }  // no "-0°"
        let number = NumberFormatter()
        number.locale = locale
        number.maximumFractionDigits = 0
        return (number.string(from: value as NSNumber) ?? String(Int(value))) + "°"
    }

    /// Lowest to highest as one figure: "11–13°", "13°" when they round to
    /// the same, spaced out below zero so the dash isn't read as a minus.
    public static func range(_ low: Double, _ high: Double, locale: Locale) -> String {
        let (from, to) = (temperature(low, locale: locale), temperature(high, locale: locale))
        if from == to { return to }
        if to.hasPrefix("-") || from.hasPrefix("-") { return "\(from) – \(to)" }
        return "\(from.dropLast())–\(to)"
    }

    /// The figure of `rain` without its unit, and the unit on its own: a row
    /// of bars names it once (#171).
    public static func rainParts(_ millimetres: Double, locale: Locale) -> (figure: String, unit: String) {
        let whole = rain(millimetres, locale: locale)
        let figure = String(whole.prefix { $0.isNumber || $0 == "." || $0 == "," })
        return (figure, whole.dropFirst(figure.count).trimmingCharacters(in: .whitespaces))
    }

    /// An amount of rain ("2.4 mm"), in inches where the region measures so.
    public static func rain(_ millimetres: Double, locale: Locale) -> String {
        let inches = locale.measurementSystem == .us
        let value = Measurement(value: millimetres, unit: UnitLength.millimeters)
            .converted(to: inches ? .inches : .millimeters)
        return value.formatted(
            .measurement(
                width: .abbreviated, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0...(inches ? 2 : 1)))
            )
            .locale(locale)
        )
    }

    /// Wind or gusts in whole units: "11 m/s", or miles an hour where the
    /// region measures so.
    public static func wind(_ metresPerSecond: Double, locale: Locale) -> String {
        let miles = locale.measurementSystem != .metric
        return Measurement(value: metresPerSecond, unit: UnitSpeed.metersPerSecond)
            .converted(to: miles ? .milesPerHour : .metersPerSecond)
            .formatted(
                .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
                .locale(locale)
            )
    }
}
