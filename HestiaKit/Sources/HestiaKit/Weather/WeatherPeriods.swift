import Foundation

/// A quarter of the day: 06–12, 12–18, 18–24 and 00–06.
public enum DayPart: Equatable, Sendable {
    case morning, afternoon, evening, night

    fileprivate static let inOrder: [DayPart] = [.night, .morning, .afternoon, .evening]
}

extension HourForecast {
    /// What the window counts as falling in this hour: what `precipitation`
    /// says, or else an amount the source expects.
    public var expected: Precipitation? {
        if let precipitation { return precipitation }
        guard let amount = precipitationAmount, amount >= RainOutlook.trace else { return nil }
        return temperature <= 0 ? .snow : .rain
    }

    public func isUnderway(at now: Date) -> Bool {
        date <= now && now < date.addingTimeInterval(3600)
    }
}

/// A source's optional numbers, each left out unless it can be what it says.
public enum WeatherAmount {
    public static func millimetres(_ value: Double) -> Double? {
        value.isFinite && value >= 0 ? value : nil
    }

    /// A share of the whole, 0 to 1 (cloud cover).
    public static func share(_ value: Double) -> Double? {
        (0...1).contains(value) ? value : nil
    }

    /// Degrees Celsius that air, or its feel, can have somewhere on Earth.
    public static func celsius(_ value: Double) -> Double? {
        (-100...100).contains(value) ? value : nil
    }
}

/// Whether rain or snow is expected over some time.
public enum RainOutlook: Equatable, Sendable {
    case dry
    /// The chance (0 to 1) and the amount (mm), when the source gives them.
    case wet(Precipitation, chance: Double?, amount: Double?)

    /// Less than this (mm) is no rain worth naming.
    static let trace = 0.1

    /// Today as a whole, from its daily forecast; nil when there is none.
    public static func today(_ report: WeatherReport, now: Date, calendar: Calendar) -> RainOutlook? {
        guard let day = report.today(now, calendar: calendar) else { return nil }
        let amount = day.precipitationAmount.flatMap { $0 >= trace ? $0 : nil }
        let chance = day.precipitationChance
        // As for an hour: the sky says so, or an even chance under a sky that
        // isn't clear.
        let expected = day.condition.precipitation != nil || (day.condition != .clear && (chance ?? 0) >= 0.5)
        guard expected || amount != nil else { return .dry }
        return .wet(day.condition.precipitation ?? .rain, chance: chance, amount: amount)
    }
}

/// One of the Weather window's cards: a part of a day and what it brings.
public struct WeatherPeriod: Equatable, Sendable {
    public struct Forecast: Equatable, Sendable {
        public var low: Double
        public var high: Double
        /// The worst wet sky, or else the most common one.
        public var condition: WeatherCondition
        public var isDaylight: Bool
        public var rain: RainOutlook
    }

    public var part: DayPart
    public var start: Date
    /// It starts on the day after now's.
    public var isTomorrow: Bool
    /// Nil when the source's hours don't reach into it.
    public var forecast: Forecast?

    /// The part of the day underway at `now` and the ones after it.
    public static func upcoming(
        _ report: WeatherReport, now: Date, calendar: Calendar, count: Int = 4
    ) -> [WeatherPeriod] {
        let today = calendar.startOfDay(for: now)
        let current = calendar.component(.hour, from: now) / 6
        // By the wall clock, so a day of 23 or 25 hours keeps its parts.
        func start(_ index: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: index / 4, to: today)!
            return calendar.date(bySettingHour: index % 4 * 6, minute: 0, second: 0, of: day)!
        }
        return (current..<(current + count)).map { index in
            let part = DayPart.inOrder[index % 4]
            let begins = start(index)
            let ends = start(index + 1)
            // Hours already over say nothing about what is coming.
            let hours = report.hours.filter {
                $0.date >= begins && $0.date < ends && $0.date.addingTimeInterval(3600) > now
            }
            return WeatherPeriod(
                part: part, start: begins, isTomorrow: !calendar.isDate(begins, inSameDayAs: now),
                forecast: Forecast(hours, part: part)
            )
        }
    }
}

extension WeatherPeriod.Forecast {
    fileprivate init?(_ hours: [HourForecast], part: DayPart) {
        let temperatures = hours.map(\.temperature)
        guard let low = temperatures.min(), let high = temperatures.max() else { return nil }
        let wet = hours.filter { $0.expected != nil }
        let condition: WeatherCondition
        if wet.isEmpty {
            condition = Self.mostCommon(hours.map(\.condition))
            rain = .dry
        } else {
            let kinds = wet.compactMap(\.expected)
            let kind: Precipitation = kinds.filter { $0 == .snow }.count > kinds.count / 2 ? .snow : .rain
            // Only a chance, under a sky that says nothing falls: name the kind.
            condition = wet.map(\.condition)
                .filter { $0.precipitation != nil }
                .max { Self.severity($0) < Self.severity($1) } ?? (kind == .snow ? .snow : .rain)
            let amounts = hours.compactMap(\.precipitationAmount)
            let amount = amounts.reduce(0, +)
            rain = .wet(
                kind, chance: wet.compactMap(\.precipitationChance).max(),
                amount: amount >= RainOutlook.trace ? amount : nil
            )
        }
        self.low = low
        self.high = high
        self.condition = condition
        let drawn = hours.first { $0.condition == condition } ?? hours.first
        isDaylight = drawn?.isDaylight ?? (part != .night)
    }

    /// Ties go to the one that comes first.
    private static func mostCommon(_ conditions: [WeatherCondition]) -> WeatherCondition {
        var counts: [WeatherCondition: Int] = [:]
        for condition in conditions { counts[condition, default: 0] += 1 }
        let most = counts.values.max() ?? 0
        return conditions.first { counts[$0] == most } ?? .unknown
    }

    private static func severity(_ condition: WeatherCondition) -> Int {
        let order: [WeatherCondition] = [.drizzle, .rain, .snow, .sleet, .heavyRain, .hail, .thunderstorm]
        return order.firstIndex(of: condition) ?? -1
    }
}

/// The shapes drawn under the hourly strip, each value 0 (bottom) to 1.
public enum WeatherChart {
    /// The temperature line. A swing of less than eight degrees isn't stretched
    /// to the full height, so a still day looks still.
    public static func temperatureCurve(_ hours: [HourForecast]) -> [Double] {
        let temperatures = hours.map(\.temperature)
        guard let low = temperatures.min(), let high = temperatures.max() else { return [] }
        let span = max(high - low, 8)
        return temperatures.map { ($0 - (low + high) / 2) / span + 0.5 }
    }

    /// Rain bars: by amount (full height at the strip's wettest hour, at least
    /// 2 mm), or by chance for wet hours when the source gives no amounts.
    public static func rainBars(_ hours: [HourForecast]) -> [Double] {
        let amounts = hours.compactMap(\.precipitationAmount)
        let full = max(amounts.max() ?? 0, 2)
        return hours.map { hour in
            if let amount = hour.precipitationAmount {
                return amount >= RainOutlook.trace ? amount / full : 0
            }
            return hour.precipitation == nil ? 0 : (hour.precipitationChance ?? 0.5)
        }
    }
}
