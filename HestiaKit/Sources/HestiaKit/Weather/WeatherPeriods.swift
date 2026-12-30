import Foundation

/// A quarter of the day: 06–12, 12–18, 18–24 and 00–06.
public enum DayPart: Equatable, Sendable {
    case morning, afternoon, evening, night

    fileprivate static let inOrder: [DayPart] = [.night, .morning, .afternoon, .evening]
}

extension HourForecast {
    /// What counts as falling in this hour: what `precipitation`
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

/// A part of a day and what it brings: Columns (#148) tells a day by these.
public struct WeatherPeriod: Equatable, Sendable, Identifiable {
    /// What falls of one kind, and when.
    public struct Fall: Equatable, Sendable {
        public var kind: Precipitation
        /// Nil when it falls from the part's first known hour on, or when hours
        /// missing in between leave the time open.
        public var start: Date?
        /// Nil when it falls to the last known hour, or as for `start`.
        public var end: Date?
        /// Millimetres in all, when the source gives them.
        public var amount: Double?
        /// The likeliest hour's.
        public var chance: Double?

        public init(kind: Precipitation, start: Date?, end: Date?, amount: Double? = nil, chance: Double? = nil) {
            (self.kind, self.start, self.end, self.amount, self.chance) = (kind, start, end, amount, chance)
        }
    }

    /// Strong wind by the weather note's rule, with the figure that made it so.
    public enum StrongWind: Equatable, Sendable {
        case gusts(Double), speed(Double)
        /// Only the sky's word says it.
        case unmeasured
    }

    public struct Forecast: Equatable, Sendable {
        /// From the first known hour to the end of the last.
        public var known: DateInterval
        public var low: Double
        public var high: Double
        /// The worst wet sky, or else the most common one.
        public var condition: WeatherCondition
        public var isDaylight: Bool
        /// In the order they begin; empty when the known hours are dry.
        public var falls: [Fall]
        public var wind: StrongWind?
        /// The weather note over this part alone: what to wear and take.
        public var note: WeatherNote
        public var hours: [HourForecast]
    }

    public var part: DayPart
    /// From now, for the part underway.
    public var window: DateInterval
    public var isUnderway: Bool
    /// Nil when the source's hours don't reach into it.
    public var forecast: Forecast?

    /// The small hours of today and the night after it are both nights.
    public var id: Date { window.end }
}

extension WeatherTimeline {
    /// An entry's share of a part of the day.
    private struct Piece {
        var hour: HourForecast
        var span: DateInterval
    }

    /// The parts of `day` still to come: morning, afternoon, evening and the
    /// night after it, and today in the small hours the night underway too.
    /// Empty when the source gives too few hours, and the day's summary tells it.
    public func parts(of day: Day, calendar: Calendar) -> [WeatherPeriod] {
        // By the wall clock, so a day of 23 or 25 hours keeps its parts.
        func start(_ quarter: Int) -> Date {
            let date = calendar.date(byAdding: .day, value: quarter / 4, to: day.date) ?? day.date
            return calendar.date(bySettingHour: quarter % 4 * 6, minute: 0, second: 0, of: date) ?? date
        }
        let parts = ((day.index == 0 ? 0 : 1)...4).compactMap { quarter -> WeatherPeriod? in
            let (begins, ends) = (start(quarter), start(quarter + 1))
            guard begins < ends, ends > now else { return nil }
            let isUnderway = begins <= now
            let window = DateInterval(start: max(begins, now), end: ends)
            let part = DayPart.inOrder[quarter % 4]
            return WeatherPeriod(
                part: part, window: window, isUnderway: isUnderway,
                forecast: forecast(begins: begins, window: window, isUnderway: isUnderway, part: part)
            )
        }
        // Hour by hour: `known` reaches over the ones missing between.
        let cover = parts.reduce(0) { $0 + Self.cover(of: $1.window, by: entries) }
        return cover > 0 && (day.index == 0 || cover >= Self.leastCover) ? parts : []
    }

    /// How much of `window` the entries speak for.
    private static func cover(of window: DateInterval, by entries: [Entry]) -> TimeInterval {
        entries.reduce(0) { $0 + max(min($1.end, window.end).timeIntervalSince(max($1.hour.date, window.start)), 0) }
    }

    /// A day told by its hours alone. Nil unless they are all there: the high
    /// of some of them isn't the day's.
    static func outline(of date: Date, isToday: Bool, from start: Date, to end: Date, entries: [Entry]) -> DayForecast? {
        let known = entries.filter { $0.end > start && $0.hour.date < end }
        guard let first = known.first else { return nil }
        // Today a source may begin with the next hour.
        let begins = isToday ? min(max(first.hour.date, start), start.addingTimeInterval(3600)) : start
        guard begins < end, cover(of: DateInterval(start: begins, end: end), by: known) >= end.timeIntervalSince(begins) else { return nil }
        let hours = known.map(\.hour)
        let amounts = known.compactMap { entry in
            entry.hour.precipitationAmount.map {
                $0 * min(entry.end, end).timeIntervalSince(max(entry.hour.date, start)) / entry.end.timeIntervalSince(entry.hour.date)
            }
        }
        let temperatures = hours.map(\.temperature)
        return DayForecast(
            date: date, high: temperatures.max() ?? first.hour.temperature, low: temperatures.min(), condition: sky(of: hours),
            precipitationAmount: amounts.count == hours.count ? amounts.reduce(0, +) : nil
        )
    }

    private func forecast(begins: Date, window: DateInterval, isUnderway: Bool, part: DayPart) -> WeatherPeriod.Forecast? {
        // Hours already over say nothing about what is coming.
        var pieces = entries.filter { $0.end > window.start && $0.hour.date < window.end }.map { entry in
            let span = DateInterval(start: max(entry.hour.date, begins), end: min(entry.end, window.end))
            var hour = entry.hour
            // An entry of several hours may reach into the part next to it.
            hour.precipitationAmount = hour.precipitationAmount.map {
                $0 * span.duration / entry.end.timeIntervalSince(entry.hour.date)
            }
            hour.date = span.start
            hour.isDaylight = hour.isDaylight ?? sun.isUp(at: span.start)
            return Piece(hour: hour, span: span)
        }
        guard let first = pieces.first, let last = pieces.last else { return nil }
        let reading = isUnderway && !isStale ? report.now : nil
        // As in the note: what falls now counts, whatever the hour says. Its
        // figures were for other weather.
        if let reading, let kind = reading.condition.precipitation, first.span.start <= now, first.hour.expected != kind {
            pieces[0].hour.condition = reading.condition
            pieces[0].hour.precipitationChance = nil
            pieces[0].hour.precipitationAmount = nil
        }
        let hours = pieces.map(\.hour)
        let temperatures = hours.map(\.temperature)
        let condition = Self.sky(of: hours)

        // The note counts in hours, so an entry of three speaks three times.
        var advised = report
        advised.hours = pieces.flatMap { piece in
            stride(from: piece.span.start, to: piece.span.end, by: 3600).map { date in
                var hour = piece.hour
                hour.date = date
                return hour
            }
        }
        let note = WeatherNote(advised, reading: reading, from: window.start, to: window.end)
        return WeatherPeriod.Forecast(
            known: DateInterval(start: max(first.span.start, window.start), end: last.span.end),
            low: temperatures.min() ?? first.hour.temperature, high: temperatures.max() ?? first.hour.temperature,
            condition: condition,
            isDaylight: (hours.first { $0.condition == condition } ?? hours[0]).isDaylight ?? (part != .night),
            falls: Self.falls(pieces), wind: note.wind.map { _ in Self.strongWind(hours.map(\.wind) + [reading?.wind]) },
            note: note, hours: hours
        )
    }

    /// From its first wet hour to its last one: showers with dry hours between
    /// are one spell.
    private static func falls(_ pieces: [Piece]) -> [WeatherPeriod.Fall] {
        let isUnbroken = zip(pieces, pieces.dropFirst()).allSatisfy { $1.span.start <= $0.span.end }
        let kinds = pieces.compactMap(\.hour.expected).reduce(into: [Precipitation]()) { if !$0.contains($1) { $0.append($1) } }
        return kinds.map { kind in
            let wet = pieces.filter { $0.hour.expected == kind }
            let (start, end) = (wet[0].span.start, wet[wet.count - 1].span.end)
            let amount = wet.compactMap(\.hour.precipitationAmount).reduce(0, +)
            return WeatherPeriod.Fall(
                kind: kind,
                start: isUnbroken && start > pieces[0].span.start ? start : nil,
                end: isUnbroken && end < pieces[pieces.count - 1].span.end ? end : nil,
                amount: amount >= RainOutlook.trace ? amount : nil,
                chance: wet.compactMap(\.hour.precipitationChance).max()
            )
        }
    }

    private static func strongWind(_ winds: [WeatherWind?]) -> WeatherPeriod.StrongWind {
        let (gust, speed) = (winds.compactMap { $0?.gust }.max(), winds.compactMap { $0?.speed }.max())
        if let gust, gust >= WeatherNote.strongGust { return .gusts(gust) }
        if let speed, speed >= WeatherNote.strongSpeed { return .speed(speed) }
        return .unmeasured
    }

    private static func sky(of hours: [HourForecast]) -> WeatherCondition {
        let kinds = hours.compactMap(\.expected)
        guard !kinds.isEmpty else { return mostCommon(hours.map(\.condition)) }
        let isSnow = kinds.filter { $0 == .snow }.count > kinds.count / 2
        // Only a chance, under a sky that says nothing falls: name the kind.
        return hours.map(\.condition).filter { $0.precipitation != nil }.max { severity($0) < severity($1) }
            ?? (isSnow ? .snow : .rain)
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

/// What names a wet hour's bar.
public enum RainFigure: Equatable, Sendable {
    case millimetres(Double)
    /// 0 to 1.
    case chance(Double)
}

/// The shapes drawn under the line, each value 0 (bottom) to 1.
public enum WeatherChart {
    /// The amount where the source gives it, else the chance.
    public static func rainFigure(_ hour: HourForecast) -> RainFigure? {
        if let amount = hour.precipitationAmount, amount >= RainOutlook.trace { return .millimetres(amount) }
        // Too little to measure, the chance still says something.
        guard let chance = hour.precipitationChance, hour.precipitationAmount == nil || chance > 0 else { return nil }
        return .chance(chance)
    }

    /// One figure for a whole spell: its largest amount, else its highest chance.
    public static func peakFigure(_ hours: [HourForecast]) -> RainFigure? {
        let figures = hours.compactMap(rainFigure)
        let amounts = figures.compactMap { if case .millimetres(let amount) = $0 { amount } else { nil } }
        if let amount = amounts.max() { return .millimetres(amount) }
        return figures.compactMap { if case .chance(let chance) = $0 { chance } else { nil } }.max().map(RainFigure.chance)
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
