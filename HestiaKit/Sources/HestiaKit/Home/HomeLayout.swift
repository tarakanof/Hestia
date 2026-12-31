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

/// Layout logic for Home page (Active's Today and Glance).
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

    // MARK: Home's list

    /// The events on now or still to come.
    public static func unfinished(_ day: AgendaDay) -> [AgendaEntry] {
        day.timed.filter { !$0.isOver }
    }

    /// What Home's list shows of today: its all-day events and the timed ones
    /// not over.
    public static func ahead(_ days: [AgendaDay]) -> [AgendaDay] {
        var ahead = days
        if !ahead.isEmpty { ahead[0].timed = unfinished(ahead[0]) }
        return ahead
    }

    /// The event Home features (#91): the one on now, or the next one today;
    /// nil once today has nothing left.
    public static func today(_ days: [AgendaDay]) -> CalendarEvent? {
        days.first.flatMap { unfinished($0).first?.event }
    }

    // MARK: The temperature

    /// From 15° on the temperature reads warm, below it cool.
    public static func tone(celsius: Double) -> HomeTemperatureTone {
        celsius.rounded() >= 15 ? .warm : .cool
    }

    // MARK: The featured event

    /// For `today(_:)`'s event: on now, or later today.
    public static func lead(_ event: CalendarEvent, now: Date) -> HomeLead {
        event.start <= now
            ? .now(left: duration(event.end.timeIntervalSince(now)))
            : .soon(in: duration(event.start.timeIntervalSince(now)))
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

    // MARK: The compact forecast

    /// The temperature curve's heights, from 0 (bottom) to 1 (top): the
    /// coldest at `inset`, the warmest at `1 - inset`, a flat line in the middle.
    public static func curve(_ temperatures: [Double], inset: Double = 0.15) -> [Double] {
        guard let low = temperatures.min(), let high = temperatures.max() else { return [] }
        guard high > low else { return temperatures.map { _ in 0.5 } }
        return temperatures.map { inset + ($0 - low) / (high - low) * (1 - 2 * inset) }
    }
}
