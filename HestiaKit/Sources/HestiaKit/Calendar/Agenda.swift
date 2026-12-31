import Foundation

/// One day of the agenda: all-day events apart, timed ones in start order.
public struct AgendaDay: Equatable, Sendable {
    /// Midnight at the start of the day, in the calendar's time zone.
    public var day: Date
    public var allDay: [CalendarEvent]
    public var timed: [AgendaEntry]
}

/// A timed event as it appears on one agenda day.
public struct AgendaEntry: Equatable, Identifiable, Sendable {
    public var event: CalendarEvent
    /// It started on an earlier day (shown as continuing).
    public var startsBeforeDay: Bool
    /// It goes on past midnight.
    public var endsAfterDay: Bool
    /// It has ended (shown faded).
    public var isOver: Bool

    public var id: String { event.id }

    /// What the row's time column says on this day.
    public enum Time: Equatable, Sendable {
        /// It starts on this day.
        case starts(Date)
        /// It started earlier and ends on this day.
        case ends(Date)
        /// It started earlier and goes on past this day.
        case allDay
    }

    public var time: Time {
        switch (startsBeforeDay, endsAfterDay) {
        case (true, true): .allDay
        case (true, false): .ends(event.end)
        case (false, _): .starts(event.start)
        }
    }
}

/// When an event happens, relative to now, for the "next event" card.
public enum AgendaWhen: Equatable, Sendable {
    case now(until: Date)
    case today(at: Date)
    case tomorrow(at: Date)
    case later(at: Date)
}

/// The agenda layout: which events show on which day.
public enum Agenda {
    /// The days the agenda shows, from the start of today; fetch events for this.
    public static func range(now: Date, count: Int, calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: count, to: start)!
        return DateInterval(start: start, end: end)
    }

    /// `count` days from today. An event shows on every day it overlaps.
    public static func days(
        _ events: [CalendarEvent], now: Date, count: Int, calendar: Calendar
    ) -> [AgendaDay] {
        days(events, from: now, count: count, now: now, calendar: calendar)
    }

    /// `count` days from the day `from` falls on; `now` decides what is over.
    public static func days(
        _ events: [CalendarEvent], from: Date, count: Int, now: Date, calendar: Calendar
    ) -> [AgendaDay] {
        let first = calendar.startOfDay(for: from)
        return (0..<count).map { offset in
            let start = calendar.date(byAdding: .day, value: offset, to: first)!
            let end = calendar.date(byAdding: .day, value: 1, to: start)!
            let interval = DateInterval(start: start, end: end)
            let onDay = events.filter { $0.falls(in: interval) }

            let allDay = onDay.filter(\.isAllDay).sorted(by: titleOrder)
            let timed = onDay.filter { !$0.isAllDay }.sorted(by: timeOrder).map {
                AgendaEntry(
                    event: $0,
                    startsBeforeDay: $0.start < start,
                    endsAfterDay: $0.end > end,
                    isOver: $0.end <= now
                )
            }
            return AgendaDay(day: start, allDay: allDay, timed: timed)
        }
    }

    /// The timed event going on now, or else the next one to start.
    public static func next(_ events: [CalendarEvent], now: Date) -> CalendarEvent? {
        events.filter { !$0.isAllDay && $0.end > now }.sorted(by: timeOrder).first
    }

    public static func when(_ event: CalendarEvent, now: Date, calendar: Calendar) -> AgendaWhen {
        if event.start <= now && event.end > now {
            return .now(until: event.end)
        }
        if calendar.isDate(event.start, inSameDayAs: now) {
            return .today(at: event.start)
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        if calendar.isDate(event.start, inSameDayAs: tomorrow) {
            return .tomorrow(at: event.start)
        }
        return .later(at: event.start)
    }

    private static func timeOrder(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end < b.end }
        return titleOrder(a, b)
    }

    private static func titleOrder(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        let order = a.title.localizedStandardCompare(b.title)
        return order == .orderedSame ? a.id < b.id : order == .orderedAscending
    }
}
