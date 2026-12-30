import Foundation

/// A forecast's quantity as a line over time: through every known hour, never
/// beyond two neighbours, and broken where an hour is missing.
public struct WeatherTrace: Equatable, Sendable {
    struct Knot: Equatable, Sendable {
        var date: Date
        /// How far it speaks for (`HomeForecastTrack.Hour.end`).
        var end: Date
        var value: Double
        /// Per second, where the line passes through it.
        var slope = 0.0
    }

    public struct Point: Equatable, Sendable {
        public var date: Date
        public var value: Double
    }

    private let runs: [[Knot]]

    init(_ knots: [Knot]) {
        let joined = knots.reduce(into: [[Knot]]()) { runs, knot in
            if let last = runs.last?.last, knot.date <= last.end {
                runs[runs.count - 1].append(knot)
            } else {
                runs.append([knot])
            }
        }
        runs = joined.map(Self.sloped)
    }

    /// Fritsch and Butland's slopes: the weighted harmonic mean of the two
    /// sides, or level at a high or a low, so the curve can't overshoot.
    private static func sloped(_ run: [Knot]) -> [Knot] {
        guard run.count > 1 else { return run }
        let steps = zip(run, run.dropFirst()).map { $1.date.timeIntervalSince($0.date) }
        let rises = zip(run, run.dropFirst()).enumerated().map { ($1.1.value - $1.0.value) / steps[$0] }
        var run = run
        run[0].slope = rises[0]
        run[run.count - 1].slope = rises[rises.count - 1]
        for index in 1..<(run.count - 1) {
            let (before, after) = (rises[index - 1], rises[index])
            guard before * after > 0 else { continue }
            let (near, far) = (2 * steps[index] + steps[index - 1], steps[index] + 2 * steps[index - 1])
            run[index].slope = (near + far) / (near / before + far / after)
        }
        return run
    }

    /// Nil where no hour speaks for `date`.
    public func value(at date: Date) -> Double? {
        guard let run = runs.last(where: { $0[0].date <= date }), date < run[run.count - 1].end,
              let index = run.lastIndex(where: { $0.date <= date })
        else { return nil }
        let from = run[index]
        guard index + 1 < run.count else { return from.value }
        let to = run[index + 1]
        let step = to.date.timeIntervalSince(from.date)
        let t = date.timeIntervalSince(from.date) / step
        let (t2, t3) = (t * t, t * t * t)
        return from.value * (2 * t3 - 3 * t2 + 1) + from.slope * step * (t3 - 2 * t2 + t)
            + to.value * (3 * t2 - 2 * t3) + to.slope * step * (t3 - t2)
    }

    /// The stretches it covers.
    var spans: [DateInterval] { runs.map { DateInterval(start: $0[0].date, end: $0[$0.count - 1].end) } }

    /// Whether it says anything in `window`.
    public func reaches(into window: DateInterval) -> Bool {
        spans.contains { ($0.intersection(with: window)?.duration ?? 0) > 0 }
    }

    /// The parts of `window` it says nothing about.
    public func gaps(in window: DateInterval) -> [DateInterval] {
        var from = window.start
        var gaps: [DateInterval] = []
        for span in spans where span.end > window.start && span.start < window.end {
            if span.start > from { gaps.append(DateInterval(start: from, end: span.start)) }
            from = max(from, span.end)
        }
        if from < window.end { gaps.append(DateInterval(start: from, end: window.end)) }
        return gaps
    }

    /// The line's points in `window`, close enough to draw, one list to each
    /// unbroken piece.
    public func pieces(in window: DateInterval, every step: TimeInterval = 900) -> [[Point]] {
        spans.compactMap { span in
            guard let part = span.intersection(with: window), part.duration > 0 else { return nil }
            let dates = Array(stride(from: part.start, to: part.end, by: step))
            var points = dates.compactMap { date in value(at: date).map { Point(date: date, value: $0) } }
            // Up to the very end, where the last hour's word runs out.
            if let last = value(at: part.end) ?? points.last?.value { points.append(Point(date: part.end, value: last)) }
            return points
        }
    }
}

/// The weather at one instant, as the weather screens' one reading says it.
public struct WeatherReading: Equatable, Sendable {
    public var date: Date
    public var isNow: Bool
    /// Nil when nobody says and the sun isn't known.
    public var isDaylight: Bool?
    public var temperature: Double
    public var condition: WeatherCondition
    public var feelsLike: Double?
    /// In m/s: gusts or the wind, by `isGusts`.
    public var wind: Double?
    /// `wind` is a gust. Not every hour has one, even from a source with gusts.
    public var isGusts: Bool { air?.gust != nil }
    /// The whole wind, its direction too.
    public var air: WeatherWind?
    /// What falls in its hour; nil when nobody says.
    public var rain: RainOutlook?
}

/// Rain or snow over a while.
public struct WetStretch: Equatable, Sendable {
    public var falls: Precipitation
    public var hours: DateInterval
    /// The hours in it forecast to be wet, the ones with figures of their own:
    /// an hour wet only by the sky now has a forecast for dry weather.
    public var forecast: [HourForecast]
}

/// A sunrise or a sunset inside a day's window.
public struct SunTurn: Equatable, Sendable {
    public var date: Date
    public var isSunrise: Bool
    /// The source's own time. Otherwise it is guessed from a day nearby: near
    /// enough to shade a night, not to be named to the minute.
    public var isExact: Bool
}

/// The weather screens' logic (#145): the reading at an instant, each day's
/// window, and whether a day is told by its hours or by its summary. Hours the
/// source doesn't give are never invented.
public struct WeatherTimeline: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        /// 0 is today.
        public var index: Int
        /// Its midnight.
        public var date: Date
        /// Today the 24 hours from the one underway, another day midnight to
        /// midnight: no source gives the hours already past.
        public var window: DateInterval
        public var summary: DayForecast?
        /// The day in a few figures: its summary or, from a source without
        /// one, its hours when all of them (today, all still to come) are known.
        public var outline: DayForecast?
        /// The window's hours; empty when too few are known to draw the day,
        /// and its summary tells it.
        public var hours: [HourForecast]
        /// How long each of `hours` speaks for, inside the window: to the next
        /// one, or less where some are missing between.
        public var spans: [DateInterval]
        public var nights: [DateInterval]
        public var turns: [SunTurn]

        public var id: Int { index }
    }

    struct Entry: Equatable, Sendable {
        var hour: HourForecast
        var end: Date
    }

    /// The instants a finger can choose are this far apart.
    public static let step: TimeInterval = 600
    /// Less than this of another day says little about it.
    static let leastCover: TimeInterval = 6 * 3600

    public let now: Date
    public let days: [Day]
    public let temperature: WeatherTrace
    public let wind: WeatherTrace
    /// `wind` holds gusts: the source gives them.
    public let windIsGusts: Bool
    private let speed: WeatherTrace
    private let feelsLike: WeatherTrace
    let entries: [Entry]
    public let report: WeatherReport
    let isStale: Bool
    let sun: SunTimes
    private let calendar: Calendar

    public init(_ report: WeatherReport, now: Date, calendar: Calendar, count: Int = 6) {
        let entries = zip(report.hours, HomeForecastTrack.ends(of: report.hours.map(\.date))).map(Entry.init)
        func trace(_ value: (HourForecast) -> Double?) -> WeatherTrace {
            WeatherTrace(entries.compactMap { entry in
                value(entry.hour).map { WeatherTrace.Knot(date: entry.hour.date, end: entry.end, value: $0) }
            })
        }
        self.now = now
        self.report = report
        self.calendar = calendar
        self.entries = entries
        isStale = now.timeIntervalSince(report.fetchedAt) >= WeatherRefresh().staleAfter
        temperature = trace(\.temperature)
        feelsLike = trace(\.feelsLike)
        let gusts = report.hours.isEmpty ? report.now.wind?.gust != nil : report.hours.contains { $0.wind?.gust != nil }
        windIsGusts = gusts
        speed = trace { $0.wind?.speed }
        wind = gusts ? trace { $0.wind?.gust } : speed

        let sun = SunTimes(report)
        self.sun = sun
        let today = calendar.startOfDay(for: now)
        let thisHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        days = (0..<count).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: date)
            else { return nil }
            let window = index == 0
                ? DateInterval(start: thisHour, duration: 24 * 3600)
                : DateInterval(start: date, end: next)
            let known = entries.filter { $0.end > window.start && $0.hour.date < window.end }
            let spans = known.map { DateInterval(start: max($0.hour.date, window.start), end: min($0.end, window.end)) }
            let isDrawn = index == 0 ? known.count > 1 : spans.reduce(0) { $0 + $1.duration } >= Self.leastCover
            let summary = report.days.first { calendar.isDate($0.date, inSameDayAs: date) }
            guard index == 0 || summary != nil || isDrawn else { return nil }
            return Day(
                index: index, date: date, window: window, summary: summary,
                outline: summary ?? Self.outline(of: date, isToday: index == 0, from: index == 0 ? thisHour : date, to: next, entries: entries),
                hours: isDrawn ? known.map(\.hour) : [],
                spans: isDrawn ? spans : [],
                nights: sun.nights(in: window), turns: sun.turns(in: window)
            )
        }
    }

    /// Nil where the source's hours don't reach. Up to now it is the reading,
    /// or the hour underway once that is old.
    public func reading(at date: Date) -> WeatherReading? {
        let isNow = date <= now
        let date = max(date, now)
        let hour = hour(at: date)
        let forecastGust = windIsGusts ? wind.value(at: date) : nil
        let forecastSpeed = speed.value(at: date)
        /// The same figure as `wind` says, so the two never disagree.
        func air(_ now: WeatherWind?, gust: Double?, shown: Double?) -> WeatherWind? {
            WeatherWind(
                speed: gust != nil ? now?.speed ?? forecastSpeed : shown, gust: gust,
                direction: now?.direction ?? hour?.wind?.direction
            )
        }
        if isNow, !isStale || hour == nil {
            let current = report.now
            // The forecast's gust can't be weaker than the wind that blows.
            let gust = windIsGusts
                ? current.wind?.gust ?? forecastGust.map { max($0, current.wind?.speed ?? $0) }
                : nil
            let shown = gust ?? current.wind?.speed ?? forecastSpeed
            var rain = hour.flatMap(Self.rain)
            // The sky now has the last word on whether anything falls.
            if let kind = current.condition.precipitation, rain == nil || rain == .dry {
                rain = .wet(kind, chance: nil, amount: nil)
            }
            return WeatherReading(
                date: date, isNow: true, isDaylight: current.isDaylight ?? sun.isUp(at: date), temperature: current.temperature, condition: current.condition,
                feelsLike: current.feelsLike ?? feelsLike.value(at: date), wind: shown,
                air: air(current.wind, gust: gust, shown: shown), rain: rain
            )
        }
        guard let hour, let temperature = temperature.value(at: date) else { return nil }
        // The wind may have passed the last known gust: that is no gust then.
        let gust = forecastGust.flatMap { $0 >= forecastSpeed ?? $0 ? $0 : nil }
        return WeatherReading(
            date: date, isNow: isNow, isDaylight: sun.isUp(at: date) ?? hour.isDaylight, temperature: temperature, condition: hour.condition,
            feelsLike: feelsLike.value(at: date), wind: gust ?? forecastSpeed,
            air: air(nil, gust: gust, shown: gust ?? forecastSpeed),
            rain: Self.rain(hour)
        )
    }

    /// The source's entry for that instant; it may speak for several hours.
    private func hour(at date: Date) -> HourForecast? {
        entries.last { $0.hour.date <= date && date < $0.end }?.hour
    }

    /// What falls in this hour; nil when the source says nothing about it.
    public static func rain(_ hour: HourForecast) -> RainOutlook? {
        guard let kind = hour.expected else {
            let isSaid = hour.condition != .unknown || hour.precipitationAmount != nil || hour.precipitationChance != nil
            return isSaid ? .dry : nil
        }
        let amount = hour.precipitationAmount.flatMap { $0 >= RainOutlook.trace ? $0 : nil }
        return .wet(kind, chance: hour.precipitationChance, amount: amount)
    }

    /// What falls in each of a day's hours. As in `reading`, the sky now has
    /// the last word on the hour underway.
    public func rain(of day: Day) -> [RainOutlook?] {
        zip(day.hours, day.spans).map { hour, span in
            let rain = Self.rain(hour)
            guard !isStale, span.start <= now, now < span.end, rain == nil || rain == .dry,
                  let kind = report.now.condition.precipitation
            else { return rain }
            return .wet(kind, chance: nil, amount: nil)
        }
    }

    /// Hours of the same rain or snow as one stretch.
    public func wetStretches(of day: Day) -> [WetStretch] {
        zip(rain(of: day), zip(day.hours, day.spans)).reduce(into: []) { stretches, next in
            let (rain, (hour, span)) = next
            guard case .wet(let falls, _, _) = rain else { return }
            let forecast = hour.expected == nil ? [] : [hour]
            if let last = stretches.last, last.falls == falls, last.hours.end >= span.start {
                stretches[stretches.count - 1].hours.end = span.end
                stretches[stretches.count - 1].forecast += forecast
            } else {
                stretches.append(WetStretch(falls: falls, hours: span, forecast: forecast))
            }
        }
    }

    /// The stretches of a day whose hours are all known to be dry (#171): an
    /// hour the source says nothing about, or has none for, is not one.
    public func dryStretches(of day: Day) -> [DateInterval] {
        zip(rain(of: day), day.spans).reduce(into: []) { stretches, next in
            guard next.0 == .dry else { return }
            if let last = stretches.last, last.end >= next.1.start {
                stretches[stretches.count - 1].end = max(last.end, next.1.end)
            } else {
                stretches.append(next.1)
            }
        }
    }

    /// Where the handle stands when a day opens: now, or noon.
    public func start(of day: Day) -> Date {
        guard day.index > 0 else { return now }
        // By length, so a day of 23 or 25 hours has its noon at 12 too.
        let noon = day.window.end.addingTimeInterval(-12 * 3600)
        return day.hours.isEmpty ? noon : instant(near: noon, in: day)
    }

    /// The instant to show of `day`: the chosen one while it lies ahead in that
    /// day, else where the day opens. The clock may have passed it, or midnight
    /// moved the days along.
    public func shown(_ chosen: Date?, in day: Day) -> Date {
        guard let chosen, chosen > now, day.window.start <= chosen, chosen < day.window.end else { return start(of: day) }
        return chosen
    }

    /// The instant a finger at `date` chooses: in steps, not before now, and
    /// where the source has an hour to say something about.
    public func instant(near date: Date, in day: Day) -> Date {
        let first = max(day.window.start, day.index == 0 ? now : day.window.start)
        let choices = temperature.spans
            .compactMap { $0.intersection(with: DateInterval(start: first, end: day.window.end)) }
            .map { span -> Date in
                let steps = (date.timeIntervalSince(day.window.start) / Self.step).rounded()
                let snapped = day.window.start.addingTimeInterval(steps * Self.step)
                // The end belongs to what comes next.
                return max(min(snapped, span.end.addingTimeInterval(-Self.step)), span.start)
            }
        return choices.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) } ?? first
    }

    /// The header scene's sky at that instant, or a day's own sky when only
    /// its summary is known.
    public func scene(at date: Date, in day: Day) -> HeaderScene {
        var report = report
        let date = max(date, now)
        let snowfall = report.snowfall(before: date)
        if day.index > 0, day.hours.isEmpty {
            report.hours = []
            report.fetchedAt = date
            report.now = WeatherNow(
                temperature: day.summary?.high ?? 0, condition: day.summary?.condition ?? .unknown, isDaylight: true
            )
        } else {
            // The entry the reading speaks from, however long it lasts.
            report.hours = hour(at: date).map { hour in
                var hour = hour
                hour.date = date
                return [hour]
            } ?? []
            // The words are the forecast's then, and so is the sky.
            if date > now { report.fetchedAt = .distantPast }
        }
        return HeaderScene(report, now: date, calendar: calendar, snowfall: snowfall)
    }
}
