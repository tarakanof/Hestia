import Foundation

/// The forecast's hours as Home draws them (#116): on the scale's `TimeAxis`
/// and in the compact strip. Only what the source covered is here, so a place
/// without an hour has no forecast; the weather now never stands in.
public struct HomeForecastTrack: Equatable, Sendable {
    public struct Hour: Equatable, Sendable {
        public var date: Date
        /// How far it speaks for: one hour, or the source's step around it.
        public var end: Date
        public var temperature: Double
        public var condition: WeatherCondition
        /// The source's word, else by the report's sunrise and sunset.
        public var isDaylight: Bool?
        public var precipitationChance: Double?
        /// What is expected to fall in it.
        public var wet: Precipitation?
    }

    /// A column of the compact strip: its time and, when covered, its hour.
    public struct Slot: Equatable, Sendable {
        public var date: Date
        public var hour: Hour?
    }

    /// The names along the axis are this far apart.
    static let spacing: TimeInterval = 7200
    /// The sparsest source whose hours still join up.
    private static let longestStep: TimeInterval = 3 * 3600

    /// Those told, the ones gone by included, in order.
    public private(set) var hours: [Hour]

    public init(_ report: WeatherReport, now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let sun = SunTimes(report)
        // What the report itself says of an hour wins.
        let first = report.hours.first?.date ?? .distantFuture
        let gone = (report.past ?? []).filter { $0.date < first }.compactMap { past in
            past.hour.map { ($0, min(past.end ?? $0.date.addingTimeInterval(3600), first)) }
        }
        // An old report's own hours from before today are no record of it.
        let told = zip(report.hours, Self.ends(of: report.hours.map(\.date))).filter { $1 > today }
        hours = (gone + told).map { entry, end in
            Hour(
                date: entry.date, end: end,
                temperature: entry.temperature, condition: entry.condition,
                isDaylight: entry.isDaylight ?? sun.isUp(at: entry.date),
                precipitationChance: entry.precipitationChance, wet: entry.expected
            )
        }
    }

    /// How far each entry of a forecast reaches: as far as its nearer
    /// neighbour is away, so a forecast may thin out partway, and one hour
    /// missing from an hourly one stays missing.
    static func ends(of dates: [Date]) -> [Date] {
        dates.enumerated().map { index, date in
            let near = [
                index > 0 ? date.timeIntervalSince(dates[index - 1]) : nil,
                index + 1 < dates.count ? dates[index + 1].timeIntervalSince(date) : nil,
            ].compactMap { $0 }.filter { $0 >= 3600 }
            return date.addingTimeInterval(min(near.min() ?? 3600, longestStep))
        }
    }

    /// Only the hours reaching into `interval`, for a part drawn on its own.
    public func slice(_ interval: DateInterval) -> HomeForecastTrack {
        var part = self
        part.hours = hours.filter { $0.end > interval.start && $0.date < interval.end }
        return part
    }

    public func hour(at date: Date) -> Hour? {
        hours.last { $0.date <= date && date < $0.end }
    }

    /// The hours that join up: the temperature trace is drawn within each and
    /// never across the gap between two.
    public var runs: [[Hour]] {
        hours.reduce(into: []) { runs, hour in
            if let last = runs.last?.last, hour.date <= last.end {
                runs[runs.count - 1].append(hour)
            } else {
                runs.append([hour])
            }
        }
    }

    public var temperatures: ClosedRange<Double>? {
        let all = hours.map(\.temperature)
        guard let low = all.min(), let high = all.max() else { return nil }
        return low...high
    }

    /// The hours named with a symbol and a temperature, about every other one:
    /// the odd ones, so that none sits on a midnight line, and every one where
    /// the source skips hours.
    public func samples(calendar: Calendar) -> [Hour] {
        var last: Date?
        return hours.filter { hour in
            guard hour.end.timeIntervalSince(hour.date) > 3600 || !calendar.component(.hour, from: hour.date).isMultiple(of: 2) else { return false }
            if let last, hour.date.timeIntervalSince(last) < Self.spacing { return false }
            last = hour.date
            return true
        }
    }

    /// The axis's own hours that no sample stands near enough to name.
    public func unsampled(_ axisHours: [Date], calendar: Calendar) -> [Date] {
        let samples = samples(calendar: calendar).map(\.date)
        return axisHours.filter { hour in
            !samples.contains { abs($0.timeIntervalSince(hour)) < Self.spacing }
        }
    }

    /// The stretches of `day` with no forecast.
    public func gaps(in day: DateInterval) -> [DateInterval] {
        var from = day.start
        var gaps: [DateInterval] = []
        for hour in hours where hour.end > day.start && hour.date < day.end {
            if hour.date > from { gaps.append(DateInterval(start: from, end: hour.date)) }
            from = max(from, hour.end)
        }
        if from < day.end { gaps.append(DateInterval(start: from, end: day.end)) }
        return gaps
    }

    /// The compact strip's twelve columns: today the next twelve hours, any
    /// other day its own, two hours to each.
    public func slots(on day: Date, now: Date, calendar: Calendar) -> [Slot] {
        if calendar.isDate(day, inSameDayAs: now) {
            let first = calendar.dateInterval(of: .hour, for: now)!.start
            return (0..<12).map {
                let date = first.addingTimeInterval(Double($0) * 3600)
                return Slot(date: date, hour: hour(at: date))
            }
        }
        let midnight = calendar.startOfDay(for: day)
        let next = calendar.date(byAdding: .day, value: 1, to: midnight)!
        // By the wall clock, so each column keeps its name on a day of 23 or
        // 25 hours.
        let starts = stride(from: 0, to: 24, by: 2).map {
            calendar.date(bySettingHour: $0, minute: 0, second: 0, of: midnight)!
        }
        return starts.enumerated().map { index, start in
            let end = index + 1 < starts.count ? starts[index + 1] : next
            let within = hours.filter { $0.date < end && $0.end > start }
            let wettest = within.filter { $0.wet != nil }
                .max { ($0.precipitationChance ?? 0) < ($1.precipitationChance ?? 0) }
            return Slot(date: start, hour: wettest ?? within.first)
        }
    }
}
