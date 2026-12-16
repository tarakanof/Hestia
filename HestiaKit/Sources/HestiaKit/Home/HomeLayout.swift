import Foundation

/// A span of time as the Home page says it: "20 min", "1 h 35 min", "4 h".
public struct HomeDuration: Equatable, Sendable {
    public var hours: Int
    public var minutes: Int

    public init(hours: Int, minutes: Int) {
        self.hours = hours
        self.minutes = minutes
    }
}

/// The line over the featured event's title on Home.
public enum HomeLead: Equatable, Sendable {
    /// "Now, 20 min left".
    case now(left: HomeDuration)
    /// Later today: "In 2 h".
    case soon(in: HomeDuration)
    case tomorrow(at: Date)
    case later(at: Date)
}

/// The day timeline inside Home's event card: the hours from 3 to 21, the
/// day's timed events as pills and now as a mark. Positions run from 0 (3:00)
/// to 1 (21:00).
public struct HomeTimeline: Equatable, Sendable {
    public static let firstHour = 3
    public static let lastHour = 21

    public struct Pill: Equatable, Identifiable, Sendable {
        public var id: String
        public var start: Double
        public var end: Double
        /// Overlapping events sit on separate rows, from 0.
        public var lane: Int
        public var isOver: Bool
    }

    public struct Tick: Equatable, Sendable {
        public var hour: Int
        public var position: Double
        /// Too close to now: NOW's label takes its place.
        public var isHidden: Bool
    }

    public var pills: [Pill]
    /// Rows the pills need, at least 1.
    public var lanes: Int
    /// Nil on another day, or before 3:00 and after 21:00.
    public var now: Double?
    public var ticks: [Tick]
}

/// One column of Home's hourly strip: a few hours in one.
public struct HomeHourColumn: Equatable, Sendable {
    public var date: Date
    public var temperature: Double
    public var condition: WeatherCondition
    public var isDaylight: Bool?
    /// The highest chance among its hours.
    public var precipitationChance: Double?
    /// Rain or snow is expected in one of its hours.
    public var isWet: Bool
}

/// A place in Home's scrolling list: an event's row on a day, the end of
/// today's rows once all its timed events are over, or today's all-day rows,
/// which sit before either (`finished` rows above them).
public enum HomeScrollTarget: Hashable, Sendable {
    case row(day: Date, id: String)
    case endOfToday
    case allDay(finished: Int)
}

public enum HomeTemperatureTone: Sendable {
    case warm, cool
}

/// Layout logic for Frame's Home page (Active's Today and Glance).
public enum HomeLayout {
    // MARK: Short lists

    /// `day` cut to `limit` rows, all-day events first: finished events give
    /// way first, the earliest one before the rest, then the latest to come.
    public static func trimmed(_ day: AgendaDay, limit: Int) -> AgendaDay {
        var excess = day.allDay.count + day.timed.count - limit
        var trimmed = day
        trimmed.timed.removeAll { entry in
            guard entry.isOver, excess > 0 else { return false }
            excess -= 1
            return true
        }
        trimmed.timed = Array(trimmed.timed.prefix(max(limit - trimmed.allDay.count, 0)))
        trimmed.allDay = Array(trimmed.allDay.prefix(max(limit, 0)))
        return trimmed
    }

    // MARK: Today's list

    /// The finished timed events, which the list draws first, above where it
    /// opens, wherever they started.
    public static func finished(_ day: AgendaDay) -> [AgendaEntry] {
        day.timed.filter(\.isOver)
    }

    /// The events on now or still to come.
    public static func unfinished(_ day: AgendaDay) -> [AgendaEntry] {
        day.timed.filter { !$0.isOver }
    }

    /// Where today's list opens (#84): at the event on now or next, so finished
    /// ones sit above, a scroll up away; at today's end when all are over.
    /// All-day events still apply, so they are drawn after the finished ones
    /// and the list opens at them. Nil (the top) while nothing is over.
    public static func scrollTarget(_ days: [AgendaDay]) -> HomeScrollTarget? {
        guard let today = days.first else { return nil }
        let over = finished(today).count
        guard over > 0 else { return nil }
        if !today.allDay.isEmpty { return .allDay(finished: over) }
        return unfinished(today).first.map { .row(day: today.day, id: $0.id) } ?? .endOfToday
    }

    /// The days Home's scrolling list shows: all but tomorrow, which has its
    /// own card.
    public static func listDays(_ days: [AgendaDay]) -> [AgendaDay] {
        days.enumerated().filter { $0.offset != 1 }.map(\.element)
    }

    public static func tomorrow(_ days: [AgendaDay]) -> AgendaDay? {
        days.count > 1 ? days[1] : nil
    }

    /// The days from `target` on: what a list opened there shows.
    public static func from(_ target: HomeScrollTarget?, in days: [AgendaDay]) -> [AgendaDay] {
        var rest = days
        guard target != nil, !rest.isEmpty else { return days }
        rest[0].timed = unfinished(rest[0])
        return rest
    }

    // MARK: The temperature

    /// From 15° on the temperature reads warm, below it cool.
    public static func tone(celsius: Double) -> HomeTemperatureTone {
        celsius.rounded() >= 15 ? .warm : .cool
    }

    // MARK: The featured event

    public static func lead(_ event: CalendarEvent, now: Date, calendar: Calendar) -> HomeLead {
        if event.start <= now && event.end > now {
            return .now(left: duration(event.end.timeIntervalSince(now)))
        }
        switch Agenda.when(event, now: now, calendar: calendar) {
        case .now(let until): return .now(left: duration(until.timeIntervalSince(now)))
        case .today(let at): return .soon(in: duration(at.timeIntervalSince(now)))
        case .tomorrow(let at): return .tomorrow(at: at)
        case .later(let at): return .later(at: at)
        }
    }

    /// Minutes, rounded up so a few seconds never read "0 min"; from three
    /// hours on, whole hours.
    public static func duration(_ interval: TimeInterval) -> HomeDuration {
        let minutes = max(1, Int((interval / 60).rounded(.up)))
        if minutes < 180 {
            return HomeDuration(hours: minutes / 60, minutes: minutes % 60)
        }
        return HomeDuration(hours: Int((Double(minutes) / 60).rounded()), minutes: 0)
    }

    // MARK: The day timeline

    /// A pill is drawn at least this wide (half an hour), so short events
    /// close together take separate rows.
    static let shortestPill = 0.5 / Double(HomeTimeline.lastHour - HomeTimeline.firstHour)
    static let maxLanes = 3
    /// An hour's label this close to now (in hours) gives way to NOW.
    static let nowLabelRoom = 2.0

    public static func timeline(_ day: AgendaDay, now: Date, calendar: Calendar) -> HomeTimeline {
        let first = calendar.date(bySettingHour: HomeTimeline.firstHour, minute: 0, second: 0, of: day.day)!
        let last = calendar.date(bySettingHour: HomeTimeline.lastHour, minute: 0, second: 0, of: day.day)!
        let span = last.timeIntervalSince(first)
        func position(_ date: Date) -> Double { date.timeIntervalSince(first) / span }

        var laneEnds: [Double] = []
        var pills: [HomeTimeline.Pill] = []
        for entry in day.timed where entry.event.end > first && entry.event.start < last {
            let start = max(0, position(entry.event.start))
            let end = min(1, position(entry.event.end))
            let reach = max(end, start + shortestPill)
            let lane: Int
            if let free = laneEnds.firstIndex(where: { $0 <= start }) {
                lane = free
            } else if laneEnds.count < maxLanes {
                lane = laneEnds.count
                laneEnds.append(0)
            } else {
                // Every row is taken: the one that frees up first.
                lane = laneEnds.indices.min { laneEnds[$0] < laneEnds[$1] }!
            }
            laneEnds[lane] = reach
            pills.append(.init(id: entry.id, start: start, end: end, lane: lane, isOver: entry.isOver))
        }

        let nowPosition: Double? = calendar.isDate(now, inSameDayAs: day.day) && now >= first && now <= last
            ? position(now) : nil
        let hours = Double(HomeTimeline.lastHour - HomeTimeline.firstHour)
        let ticks = stride(from: HomeTimeline.firstHour, through: HomeTimeline.lastHour, by: 3).map { hour in
            let at = Double(hour - HomeTimeline.firstHour) / hours
            let hidden = nowPosition.map { abs($0 - at) * hours < nowLabelRoom } ?? false
            return HomeTimeline.Tick(hour: hour, position: at, isHidden: hidden)
        }
        return HomeTimeline(pills: pills, lanes: max(1, laneEnds.count), now: nowPosition, ticks: ticks)
    }

    /// The featured event's card draws today's hours whatever day the event is
    /// on, so another day's event never sits on a bar that reads as today (#79).
    public static func cardTimeline(_ days: [AgendaDay], now: Date, calendar: Calendar) -> HomeTimeline {
        let today = days.first { calendar.isDate($0.day, inSameDayAs: now) }
            ?? Agenda.days([], now: now, count: 1, calendar: calendar)[0]
        return timeline(today, now: now, calendar: calendar)
    }

    // MARK: The coming days

    /// A row says NOW only on today's day, while its event is on; the same
    /// event on a later day (it runs past midnight) shows its time there.
    public static func isNow(_ entry: AgendaEntry, on day: AgendaDay, now: Date, calendar: Calendar) -> Bool {
        calendar.isDate(day.day, inSameDayAs: now) && entry.event.start <= now && entry.event.end > now
    }

    /// Nothing at all in the days, all-day events included: only then does
    /// Home say the calendars are clear.
    public static func isFree(_ days: [AgendaDay]) -> Bool {
        days.allSatisfy { $0.allDay.isEmpty && $0.timed.isEmpty }
    }

    // MARK: The hourly strip

    /// `count` columns of `step` hours each, from the first of `hours`. A
    /// column shows its first hour, or its wettest when rain is due.
    public static func columns(_ hours: [HourForecast], step: Int, count: Int) -> [HomeHourColumn] {
        guard step > 0 else { return [] }
        return stride(from: 0, to: min(hours.count, step * count), by: step).map { index in
            let group = hours[index..<min(index + step, hours.count)]
            let first = group.first!
            let wet = group.filter { $0.precipitation != nil }
            let wettest = wet.max { ($0.precipitationChance ?? 0) < ($1.precipitationChance ?? 0) }
            let shown = wettest ?? first
            return HomeHourColumn(
                date: first.date, temperature: first.temperature, condition: shown.condition,
                isDaylight: shown.isDaylight,
                precipitationChance: group.compactMap(\.precipitationChance).max(),
                isWet: !wet.isEmpty
            )
        }
    }

    /// The temperature curve's heights, from 0 (bottom) to 1 (top): the
    /// coldest at `inset`, the warmest at `1 - inset`, a flat line in the middle.
    public static func curve(_ temperatures: [Double], inset: Double = 0.15) -> [Double] {
        guard let low = temperatures.min(), let high = temperatures.max() else { return [] }
        guard high > low else { return temperatures.map { _ in 0.5 } }
        return temperatures.map { inset + ($0 - low) / (high - low) * (1 - 2 * inset) }
    }
}
