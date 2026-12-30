import Foundation

/// Layout for the Dial theme: a day as a 24-hour ring. Positions are fractions
/// from 0 to 1, so any size can draw them.
public enum DialLayout {
    /// A timed event as part of the ring. A zero-length event is
    /// a point (`start == end`); the view draws it at a minimum size.
    public struct Span: Equatable, Sendable {
        public var event: CalendarEvent
        public var start: Double
        public var end: Double
    }

    /// Where `date` falls in its day: 0 at midnight, 1 at the next midnight
    /// (days of 23 or 25 hours included).
    public static func dayFraction(_ date: Date, calendar: Calendar) -> Double {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return date.timeIntervalSince(start) / end.timeIntervalSince(start)
    }

    /// Where each wall-clock hour 0...23 of `day` sits on the ring, so ticks
    /// stay with the events on a day the clocks change.
    public static func hourTicks(on day: Date, calendar: Calendar) -> [Double] {
        let start = calendar.startOfDay(for: day)
        return (0..<24).map { hour in
            dayFraction(wallClock(hour, on: start, calendar: calendar), calendar: calendar)
        }
    }

    /// The day's timed events around the 24-hour ring, cut at midnight.
    public static func ring(_ day: AgendaDay, calendar: Calendar) -> [Span] {
        let from = day.day
        let to = calendar.date(byAdding: .day, value: 1, to: from)!
        let length = to.timeIntervalSince(from)
        return day.timed.compactMap { entry in
            let event = entry.event
            let start = max(event.start, from)
            let end = max(start, min(event.end, to))
            // A zero-length event counts when it is inside; others must overlap.
            let inside = event.end <= event.start ? (event.start >= from && event.start < to) : start < end
            guard inside else { return nil }
            return Span(
                event: event, start: start.timeIntervalSince(from) / length, end: end.timeIntervalSince(from) / length
            )
        }
    }

    private static func wallClock(_ hour: Int, on day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
            ?? calendar.date(byAdding: .hour, value: hour, to: day)!
    }
}
