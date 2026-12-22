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

public enum HomeTemperatureTone: Sendable {
    case warm, cool
}

/// Home's two columns under the header. No side column when it has nothing.
public struct HomeColumnWidths: Equatable, Sendable {
    public var agenda: Double
    public var side: Double?

    public init(agenda: Double, side: Double?) {
        self.agenda = agenda
        self.side = side
    }
}

/// Layout logic for Frame's Home page (Active's Today and Glance).
public enum HomeLayout {
    // MARK: The page

    /// The header's share of the screen (#105), with room for the city under
    /// its text (#115).
    public static func headerHeight(screen: Double) -> Double {
        (screen * 0.25).rounded()
    }

    /// The agenda and the side column, about 60:40. With nothing for the side
    /// there is no column.
    public static func columnWidths(total: Double, spacing: Double, hasSide: Bool) -> HomeColumnWidths {
        guard hasSide else { return HomeColumnWidths(agenda: total, side: nil) }
        let agenda = ((total - spacing) * 0.6).rounded()
        return HomeColumnWidths(agenda: agenda, side: total - spacing - agenda)
    }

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

    // MARK: Home's list

    /// The events on now or still to come.
    public static func unfinished(_ day: AgendaDay) -> [AgendaEntry] {
        day.timed.filter { !$0.isOver }
    }

    /// What Home's list shows, as in the prototype: what is left of today
    /// (its all-day events and the timed ones not over), then the days after,
    /// tomorrow included.
    public static func ahead(_ days: [AgendaDay]) -> [AgendaDay] {
        var ahead = days
        if !ahead.isEmpty { ahead[0].timed = unfinished(ahead[0]) }
        return ahead
    }

    /// What the page lists: `ahead` when it starts today; any other day whole
    /// (#107), so yesterday isn't emptied for being over.
    public static func listed(_ days: [AgendaDay], now: Date, calendar: Calendar) -> [AgendaDay] {
        guard let first = days.first, calendar.isDate(first.day, inSameDayAs: now) else { return days }
        return ahead(days)
    }

    /// What the Today card names (#91): the event on now, or the next one
    /// today; nil once today has nothing left (tomorrow is the list's).
    /// With a name picked, their own event comes before a shared one, which
    /// the list shows dimmed (#92 review).
    public static func today(_ days: [AgendaDay]) -> CalendarEvent? {
        guard let today = days.first else { return nil }
        let left = unfinished(today).map(\.event)
        return left.first { !$0.isDimmed } ?? left.first
    }

    /// What the Today card says when nothing timed is left today: today's
    /// all-day event when it has one, else whether the day is done or was
    /// empty. Only asked when `today(_:)` is nil.
    public static func free(_ days: [AgendaDay]) -> HomeFreeDay {
        guard let today = days.first else { return .empty }
        if let first = today.allDay.first { return .allDay(first.title, more: today.allDay.count - 1) }
        return today.timed.isEmpty ? .empty : .done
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

/// The Today card's headline when nothing timed is left today.
public enum HomeFreeDay: Equatable, Sendable {
    /// Today's first all-day event, and how many more there are.
    case allDay(String, more: Int)
    /// Today had timed events and all of them are over: "Nothing more today".
    case done
    /// Today has nothing at all: "Nothing planned today".
    case empty
}
