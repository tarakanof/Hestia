import Foundation

/// The short note in serif on Ambient and Home: what to wear and take, when
/// rain or snow comes, and when the wind or the temperature changes ("Coat,
/// umbrella." "Rain from 18:00." "Windy until 20:00."). It looks twelve hours
/// ahead and says only what the forecast covers: a missing hour isn't dry and
/// a missing wind isn't calm. Thresholds, with examples: docs/weather-advice.md.
public struct WeatherNote: Equatable, Sendable {
    public enum Wear: Equatable, Sendable {
        case warmCoat, coat, jacket
        /// Warm for hours: said, so no line about clothes means "not known".
        case noJacket
    }

    public enum RainGear: Equatable, Sendable {
        case umbrella
        /// Strong wind while it rains: an umbrella would turn inside out.
        case hood
        /// Nobody knows the wind while it rains.
        case either
    }

    /// When something happens within the outlook.
    public enum Timing: Equatable, Sendable {
        /// Underway; the forecast doesn't show an end.
        case now
        /// Underway; the first hour without it starts at this date.
        case until(Date)
        /// Underway for at least `longSpell` hours.
        case continues
        /// Not yet; it starts in the hour at this date.
        case from(Date)
        /// The same, after hours that say nothing: it may start earlier.
        case around(Date)
    }

    public enum Sky: Equatable, Sendable {
        case falls(Precipitation, Timing)
        /// One kind (`from` nil: falling now) that runs on into the other,
        /// which starts at the last date.
        case turns(Precipitation, from: Date?, to: Precipitation, Date)
        /// One kind, then the other after dry or unknown hours, or with no
        /// exact start: each has its own timing.
        case both(Precipitation, Timing, Precipitation, Timing)
        /// Nothing for the whole outlook.
        case dry
        /// Nothing up to this date, where the known hours end.
        case dryUntil(Date)
        /// The source gives no hours, or not the next ones.
        case unavailable
        /// Nothing falls in a forecast too old to promise that.
        case outdated
    }

    public enum Swing: Equatable, Sendable {
        case warmer(Date), colder(Date)
    }

    /// How far ahead the note looks, in hours.
    public static let horizon = 12
    /// "For hours" and "no jacket" need this many hours of forecast in a row.
    public static let longSpell = 6
    /// Strong wind, in m/s: Beaufort 6 (39 km/h), or gusts of 50 km/h.
    public static let strongSpeed = 10.8
    public static let strongGust = 14.0
    /// From here (Beaufort 5) a speed without its gusts can't rule strong ones out.
    public static let freshSpeed = 8.0
    /// A change of clothes is worth a line when it is at least this many degrees.
    public static let swingDegrees = 5.0

    /// Nil when nothing is known, or it's warm now with too little forecast.
    public var wear: Wear?
    /// Nil without rain ahead.
    public var rainGear: RainGear?
    /// Snow ahead.
    public var boots: Bool
    public var sky: Sky
    /// Strong wind; nil when none is known of, which is no promise of calm.
    public var wind: Timing?
    /// When the clothes for now stop being right.
    public var swing: Swing?

    public init(_ report: WeatherReport, now: Date) {
        // An old reading isn't the weather now; the old forecast's hours still
        // say something.
        let isStale = now.timeIntervalSince(report.fetchedAt) >= WeatherRefresh().staleAfter
        let end = now.addingTimeInterval(Double(Self.horizon) * 3600)
        self.init(Outlook(report, reading: isStale ? nil : report.now, now: now, end: end), isStale: isStale)
    }

    /// The same rules over one part of a day. `reading`: the weather now, when
    /// the part is underway and the reading isn't old.
    init(_ report: WeatherReport, reading: WeatherNow?, from start: Date, to end: Date) {
        self.init(Outlook(report, reading: reading, now: start, end: end), isStale: false)
    }

    private init(_ outlook: Outlook, isStale: Bool) {
        wear = outlook.wear
        swing = outlook.swing
        rainGear = outlook.rainGear
        boots = outlook.kinds.contains(.snow)
        wind = outlook.timing(now: outlook.reading.flatMap { Self.isStrong($0.wind, $0.condition) }) {
            Self.isStrong($0.wind, $0.condition)
        }
        sky = outlook.falling ?? (isStale ? .outdated : outlook.dryness)
    }

    /// Whether the wind is strong; nil when the source doesn't say enough. A
    /// windy sky counts by itself unless the gusts are known.
    static func isStrong(_ wind: WeatherWind?, _ condition: WeatherCondition) -> Bool? {
        if let gust = wind?.gust, gust >= strongGust { return true }
        if let speed = wind?.speed, speed >= strongSpeed { return true }
        if wind?.gust != nil { return false }
        if condition == .windy { return true }
        guard let speed = wind?.speed, speed < freshSpeed else { return nil }
        return false
    }
}

/// The reading for now (nil when old) and the hours up to the horizon.
private struct Outlook {
    let reading: WeatherNow?
    let now: Date
    let end: Date
    /// The hour underway, and the ones after it.
    let underway: HourForecast?
    let later: [HourForecast]

    init(_ report: WeatherReport, reading: WeatherNow?, now: Date, end: Date) {
        self.reading = reading
        self.now = now
        self.end = end
        // By time, not by count: a source may give every third hour only.
        underway = report.hours.last { $0.isUnderway(at: now) }
        later = report.hours.filter { $0.date > now && $0.date < end }
    }

    /// Where the hour underway ends. A fresh reading stands in for a missing one.
    private var firstEnd: Date? {
        underway?.end ?? (reading == nil ? nil : now.addingTimeInterval(3600))
    }

    // MARK: Timing

    /// What holds now, from the reading and the hour underway: true when either
    /// says so. Otherwise it is the hour's word, so an hour that says nothing stays
    /// a gap; the reading stands in only where there is no hour.
    private func current(_ reading: Bool?, _ hourly: (HourForecast) -> Bool?) -> Bool? {
        guard let underway else { return reading }
        let hour = hourly(underway)
        return reading == true || hour == true ? true : hour
    }

    /// When `state` holds, for now and by the hour; nil when it never does.
    /// `state` is nil where the source doesn't say.
    func timing(now state: Bool?, _ hourly: (HourForecast) -> Bool?) -> WeatherNote.Timing? {
        let state = current(state, hourly)
        guard state == true else {
            return later.first { hourly($0) == true }.map { start(of: $0, now: state, hourly) }
        }
        var covered = firstEnd ?? now
        for hour in later {
            guard hour.date <= covered, let holds = hourly(hour) else { break }
            if !holds { return .until(hour.date) }
            covered = hour.end
        }
        return covered >= longSpellEnd ? .continues : .now
    }

    /// `hour` is where something starts: exactly there when the time right
    /// before it is known (`state` is what holds now).
    private func start(of hour: HourForecast, now state: Bool?, _ hourly: (HourForecast) -> Bool?) -> WeatherNote.Timing {
        let isKnown = if let before = later.last(where: { $0.date < hour.date }) {
            before.end >= hour.date && hourly(before) != nil
        } else {
            (firstEnd ?? now) >= hour.date && state != nil
        }
        return isKnown ? .from(hour.date) : .around(hour.date)
    }

    private var longSpellEnd: Date {
        // Counted from the hour underway, which is partly over. All that is
        // left of a day's part is long enough for that part.
        min((underway?.date ?? now).addingTimeInterval(Double(WeatherNote.longSpell) * 3600), end)
    }

    // MARK: Rain and snow

    /// What falls now: the reading says so, or else the hour underway.
    private var kindNow: Precipitation? {
        reading?.condition.precipitation ?? underway?.expected
    }

    /// Everything that falls within the outlook.
    var kinds: Set<Precipitation> {
        Set([kindNow, underway?.expected].compactMap { $0 } + later.compactMap(\.expected))
    }

    var falling: WeatherNote.Sky? {
        let wetNow = reading.flatMap(Self.isWet)
        guard let first = kindNow ?? later.lazy.compactMap(\.expected).first,
              let timing = timing(now: wetNow, Self.isWet)
        else { return nil }
        guard let turn = later.first(where: { $0.expected != nil && $0.expected != first }), let second = turn.expected
        else { return .falls(first, timing) }

        let start = kindNow == nil ? later.first { $0.expected != nil }?.date : nil
        if start == nil || timing == start.map(WeatherNote.Timing.from), runsOn(from: start, to: turn) {
            return .turns(first, from: start, to: second, turn.date)
        }
        let ownTiming = self.timing(now: wetNow.map { $0 && kindNow == first }) { hour in
            Self.isWet(hour).map { $0 && hour.expected == first }
        }
        return .both(
            first, ownTiming ?? timing, second,
            self.start(of: turn, now: current(wetNow, Self.isWet), Self.isWet)
        )
    }

    /// Whether it falls without a break or a gap from `start` (nil: now) up to `hour`.
    private func runsOn(from start: Date?, to hour: HourForecast) -> Bool {
        var covered = start ?? firstEnd ?? now
        for wet in later where wet.date >= (start ?? now) && wet.date <= hour.date {
            guard wet.date <= covered, wet.expected != nil else { return false }
            covered = wet.end
        }
        return true
    }

    /// How far nothing is known to fall.
    var dryness: WeatherNote.Sky {
        guard var dry = firstEnd, current(reading.flatMap(Self.isWet), Self.isWet) == false
        else { return .unavailable }
        // The reading alone promises nothing about the next hour.
        var isForecast = underway != nil
        for hour in later {
            guard hour.date <= dry, Self.isWet(hour) == false else { break }
            dry = hour.end
            isForecast = true
        }
        if dry >= end { return .dry }
        return isForecast && dry >= now.addingTimeInterval(3600) ? .dryUntil(dry) : .unavailable
    }

    private static func isWet(_ reading: WeatherNow) -> Bool? {
        reading.condition == .unknown ? nil : reading.condition.precipitation != nil
    }

    private static func isWet(_ hour: HourForecast) -> Bool? {
        if hour.expected != nil { return true }
        let says = hour.condition != .unknown || hour.precipitationChance != nil || hour.precipitationAmount != nil
        return says ? false : nil
    }

    var rainGear: WeatherNote.RainGear? {
        guard kinds.contains(.rain) else { return nil }
        var winds = later.filter { $0.expected == .rain }.map { WeatherNote.isStrong($0.wind, $0.condition) }
        if kindNow == .rain || underway?.expected == .rain {
            winds.append(current(reading.flatMap { WeatherNote.isStrong($0.wind, $0.condition) }) {
                WeatherNote.isStrong($0.wind, $0.condition)
            })
        }
        if winds.contains(true) { return .hood }
        return winds.contains(nil) ? .either : .umbrella
    }

    // MARK: Clothes

    private struct Feel {
        var temperature: Double
        var feelsLike: Double?
        var coldest: Double { min(temperature, feelsLike ?? temperature) }
    }

    private var feelNow: Feel? {
        reading.map { Feel(temperature: $0.temperature, feelsLike: $0.feelsLike) } ?? underway.map(Self.feel)
    }

    private static func feel(_ hour: HourForecast) -> Feel {
        Feel(temperature: hour.temperature, feelsLike: hour.feelsLike)
    }

    /// By the coldest it gets.
    var wear: WeatherNote.Wear? {
        let feels = [feelNow, underway.map(Self.feel)].compactMap { $0 } + later.map(Self.feel)
        guard let coldest = feels.map(\.coldest).min() else { return nil }
        let wear = Self.wear(coldest)
        return wear == .noJacket && !coversLongSpell ? nil : wear
    }

    private var coversLongSpell: Bool {
        guard var covered = firstEnd else { return false }
        for hour in later {
            guard hour.date <= covered else { break }
            covered = hour.end
        }
        return covered >= longSpellEnd
    }

    /// The first hour that asks for other clothes than now and is clearly
    /// warmer or colder.
    var swing: WeatherNote.Swing? {
        guard let feelNow else { return nil }
        for hour in later {
            let feel = Self.feel(hour)
            // Like with like: a feels-like against a plain temperature would
            // show a change that is only the wind.
            let (before, after) = if let before = feelNow.feelsLike, let after = feel.feelsLike {
                (before, after)
            } else {
                (feelNow.temperature, feel.temperature)
            }
            guard abs(after - before) >= WeatherNote.swingDegrees, Self.wear(after) != Self.wear(before) else { continue }
            return after > before ? .warmer(hour.date) : .colder(hour.date)
        }
        return nil
    }

    private static func wear(_ celsius: Double) -> WeatherNote.Wear {
        switch celsius {
        case ...0: .warmCoat
        case ...10: .coat
        case ...17: .jacket
        default: .noJacket
        }
    }
}

extension HourForecast {
    fileprivate var end: Date { date.addingTimeInterval(3600) }
}
