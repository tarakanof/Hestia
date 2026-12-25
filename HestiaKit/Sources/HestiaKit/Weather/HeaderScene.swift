import Foundation

/// What Frame's illustrated header draws (#115): the light, the sky and what
/// falls from it, from the weather now and the sun's own times. A missing
/// detail takes a modest default of the condition; an old reading gives way to
/// the forecast's hour underway, and without one the sky is plain. Always the
/// real time: browsing another day doesn't touch it.
public struct HeaderScene: Equatable, Sendable {
    public enum Light: String, Sendable, CaseIterable {
        case dawn, day, dusk, night
        /// Nobody says whether it is day: a pale sky without sun or stars.
        case unknown
    }

    public enum Fall: String, Sendable, CaseIterable {
        case drizzle, rain, downpour, snow
        /// Rain and snow together (#150).
        case sleet
    }

    public struct Sun: Equatable, Sendable {
        /// 0 at sunrise to 1 at sunset; nil when those times aren't known.
        public var progress: Double?
        /// 0 to 1, less under clouds.
        public var strength: Double
    }

    /// The Moon over the weather's own place, at night (#149).
    public struct Moon: Equatable, Sendable {
        public var phase: MoonPhase
        /// 0 where things rise, on the left, to 1 where they set.
        public var across: Double
        /// 0 at the horizon to 1 overhead.
        public var height: Double
        /// 0 to 1, less under clouds.
        public var strength: Double

        public init(phase: MoonPhase, across: Double, height: Double, strength: Double) {
            (self.phase, self.across, self.height, self.strength) = (phase, across, height, strength)
        }
    }

    /// The fastest the clouds go, in m/s: the scene stays calm in a storm.
    public static let fastest = 20.0

    /// The condition drawn, for words beside it: the reading's, or the hour's
    /// underway once that is old.
    public var condition: WeatherCondition
    public var light: Light
    /// Nil when it is down, unknown, or hidden by the clouds.
    public var sun: Sun?
    /// Nil by day, when it is down, hidden by the clouds, or when nobody knows
    /// where the weather is.
    public var moon: Moon?
    /// 0 (none) to 1 (overcast).
    public var clouds: Double
    /// Nil when nothing falls, or nobody knows.
    public var fall: Fall?
    public var fog: Bool
    /// A bolt and its flash, with rain or without (#150).
    public var lightning: Bool
    /// Hailstones among the rain.
    public var hail: Bool
    /// Strong wind, by the weather note's rule.
    public var isWindy: Bool
    /// The clouds' speed, in m/s of wind.
    public var drift: Double
    /// Clouds, rain, snow and gusts go to the left, as the wind does; to the
    /// right when nobody says where it comes from.
    public var blowsLeft: Bool
    /// The wind it draws: the reading's, or the hour's underway.
    public var wind: WeatherWind?
    /// The season, the trees, the smoke, what flies and what lies (#151); nil
    /// under Calm.
    public var landscape: Landscape?

    public init(_ report: WeatherReport?, now: Date, calendar: Calendar = .autoupdatingCurrent) {
        self.init(report, now: now, calendar: calendar, snowfall: report?.snowfall(before: now) ?? 0)
    }

    /// `snowfall`: what fell as snow before `now`, when `report` holds only its hour.
    init(_ report: WeatherReport?, now: Date, calendar: Calendar, snowfall: Double) {
        let isStale = report.map { now.timeIntervalSince($0.fetchedAt) >= WeatherRefresh().staleAfter } ?? true
        let reading = isStale ? nil : report?.now
        let underway = report?.hours.last { $0.isUnderway(at: now) }

        let condition = reading?.condition ?? underway?.condition ?? .unknown
        self.condition = condition
        var wind = reading?.wind ?? underway?.wind
        if wind?.direction == nil { wind?.direction = underway?.wind?.direction }
        self.wind = wind
        blowsLeft = wind?.blowsLeft == true
        clouds = Self.clouds(condition, cover: reading?.cloudCover ?? underway?.cloudCover)
        fall = Self.fall(condition)
        fog = condition == .fog
        lightning = condition == .lightning || condition == .thunderstorm
        hail = condition == .hail
        isWindy = WeatherNote.isStrong(wind, condition) == true
        // A gust says more than nothing: the wind is a good half of it.
        drift = min(max(wind?.speed ?? wind?.gust.map { $0 * 0.6 } ?? 3, 0.5), Self.fastest)
        landscape = Landscape(
            season: Season(at: now, isSouth: (report?.location?.latitude ?? 0) < 0, calendar: calendar),
            condition: condition, temperature: reading?.temperature ?? underway?.temperature,
            wind: wind, isWindy: isWindy, snowfall: snowfall
        )

        let times = SunTimes(report)
        light = times.light(at: now) ?? (underway?.isDaylight ?? reading?.isDaylight).map { $0 ? .day : .night } ?? .unknown
        let strength = 1 - clouds
        let progress = times.progress(at: now)
        let isUp = progress != nil || (light == .day && !times.isKnown(at: now))
        let isHidden = fall != nil || fog || condition == .unknown || strength <= 0.15
        sun = isUp && !isHidden ? Sun(progress: progress, strength: strength) : nil
        // A bolt strikes in the Moon's room: they aren't shown together.
        moon = light == .night && !isHidden && !lightning ? report?.location.flatMap { place in
            let position = MoonPosition(at: now, from: place)
            guard position.isUp else { return nil }
            return Moon(
                phase: MoonPhase(at: now), across: position.across, height: min(max(position.altitude, 0) / 90, 1),
                strength: strength
            )
        } : nil
    }

    private static func fall(_ condition: WeatherCondition) -> Fall? {
        switch condition {
        case .drizzle: .drizzle
        case .rain, .hail: .rain
        case .heavyRain, .thunderstorm: .downpour
        case .snow: .snow
        case .sleet: .sleet
        case .clear, .partlyCloudy, .cloudy, .fog, .windy, .lightning, .unknown: nil
        }
    }

    /// The reported cover, kept to what the condition's name allows: the page
    /// says the name, and the sky over it mustn't disagree.
    private static func clouds(_ condition: WeatherCondition, cover: Double?) -> Double {
        let (usual, allowed): (Double, ClosedRange<Double>) = switch condition {
        case .clear: (0.05, 0...0.3)
        case .partlyCloudy: (0.45, 0.2...0.75)
        case .cloudy: (0.85, 0.6...1)
        case .fog: (0.7, 0.4...1)
        case .lightning: (0.85, 0.6...1)
        case .drizzle: (0.85, 0.7...1)
        case .rain, .hail, .snow, .sleet: (0.92, 0.7...1)
        case .heavyRain, .thunderstorm: (1, 0.85...1)
        case .windy: (0.3, 0...1)
        // No made-up clouds for a sky nobody described.
        case .unknown: (0, 0...1)
        }
        guard let cover, cover.isFinite else { return usual }
        return min(max(cover, allowed.lowerBound), allowed.upperBound)
    }
}

/// The sunrises and sunsets a report knows of, around a time. The header's
/// light, the forecast's night hours and the weather screens' nights come from
/// them.
struct SunTimes: Equatable, Sendable {
    private let rises: [Date]
    private let sets: [Date]
    /// The source's own; the others are guessed from them.
    private let given: Set<Date>
    private static let day: TimeInterval = 24 * 3600

    init(_ report: WeatherReport?) {
        // A day's difference moves either by a few minutes at most where people
        // live: near enough for the light and the night hours, as far as a
        // forecast reaches, when a source names only the next.
        func around(_ next: Date?) -> [Date] {
            next.map { next in (-1...10).map { next.addingTimeInterval(Double($0) * Self.day) } } ?? []
        }
        let days = report?.days ?? []
        let (daysRises, daysSets) = (days.compactMap(\.sunrise), days.compactMap(\.sunset))
        rises = (daysRises.isEmpty ? around(report?.sun?.nextSunrise) : daysRises).sorted()
        sets = (daysSets.isEmpty ? around(report?.sun?.nextSunset) : daysSets).sorted()
        given = Set(daysRises + daysSets + [report?.sun?.nextSunrise, report?.sun?.nextSunset].compactMap { $0 })
    }

    /// The sunrises and sunsets inside `window`, in order.
    func turns(in window: DateInterval) -> [SunTurn] {
        func turns(_ dates: [Date], isSunrise: Bool) -> [SunTurn] {
            dates.filter { window.start < $0 && $0 < window.end }
                .map { SunTurn(date: $0, isSunrise: isSunrise, isExact: given.contains($0)) }
        }
        return (turns(rises, isSunrise: true) + turns(sets, isSunrise: false)).sorted { $0.date < $1.date }
    }

    /// The parts of `window` the sun is down in, where that is known.
    func nights(in window: DateInterval) -> [DateInterval] {
        let edges = [window.start] + turns(in: window).map(\.date) + [window.end]
        return zip(edges, edges.dropFirst()).filter { $0 < $1 }
            .map { DateInterval(start: $0, end: $1) }
            .filter { isUp(at: $0.start.addingTimeInterval($0.duration / 2)) == false }
    }

    /// Dawn from half an hour before the sunrise to 40 minutes after it, dusk
    /// the same way round the sunset; nil when neither is near enough to tell.
    func light(at now: Date) -> HeaderScene.Light? {
        let (dark, golden) = (30.0 * 60, 40.0 * 60)
        if rises.contains(where: { $0.addingTimeInterval(-dark) <= now && now < $0.addingTimeInterval(golden) }) { return .dawn }
        if sets.contains(where: { $0.addingTimeInterval(-golden) <= now && now < $0.addingTimeInterval(dark) }) { return .dusk }
        return isUp(at: now).map { $0 ? .day : .night }
    }

    func isKnown(at now: Date) -> Bool { isUp(at: now) != nil }

    /// How far between today's sunrise and sunset; nil when the sun is down or
    /// either isn't known.
    func progress(at now: Date) -> Double? {
        guard let rise = rises.last(where: { $0 <= now }), let set = sets.first(where: { $0 >= now }),
              set.timeIntervalSince(rise) < Self.day, isUp(at: now) == true
        else { return nil }
        return now.timeIntervalSince(rise) / set.timeIntervalSince(rise)
    }

    /// Seconds to the nearest sunrise or sunset, before or after.
    func distance(to now: Date) -> TimeInterval? { (rises + sets).map { abs($0.timeIntervalSince(now)) }.min() }

    /// By the last sunrise or sunset, or else the next, within a day.
    func isUp(at now: Date) -> Bool? {
        let recent = now.addingTimeInterval(-Self.day)
        let soon = now.addingTimeInterval(Self.day)
        let (rise, set) = (rises.last { $0 <= now && $0 > recent }, sets.last { $0 <= now && $0 > recent })
        if rise != nil || set != nil { return (rise ?? .distantPast) > (set ?? .distantPast) }
        let (nextRise, nextSet) = (rises.first { $0 > now && $0 < soon }, sets.first { $0 > now && $0 < soon })
        if nextRise == nil, nextSet == nil { return nil }
        return (nextSet ?? .distantFuture) < (nextRise ?? .distantFuture)
    }
}
