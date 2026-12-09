import Foundation

/// Layout for the Dial theme: a day as a 24-hour ring, and a day as a
/// timeline. Positions are fractions from 0 to 1, so any size can draw them.
public enum DialLayout {
    /// A timed event as part of the ring or a timeline.
    public struct Span: Equatable, Sendable {
        public var event: CalendarEvent
        public var start: Double
        public var end: Double
        /// Timelines: one lane per calendar, in order of each calendar's first
        /// event. Always 0 on the ring.
        public var lane: Int
    }

    /// Where `date` falls in its day: 0 at midnight, 1 at the next midnight
    /// (days of 23 or 25 hours included).
    public static func dayFraction(_ date: Date, calendar: Calendar) -> Double {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return date.timeIntervalSince(start) / end.timeIntervalSince(start)
    }

    /// The day's timed events around the 24-hour ring, cut at midnight.
    public static func ring(_ day: AgendaDay, calendar: Calendar) -> [Span] {
        let end = calendar.date(byAdding: .day, value: 1, to: day.day)!
        return spans(day, from: day.day, to: end, calendar: calendar).map {
            var span = $0
            span.lane = 0
            return span
        }
    }

    /// The day's timed events on a timeline from `hours.lowerBound` to
    /// `hours.upperBound` o'clock, cut at both ends; events wholly outside
    /// are left out. Also returns how many lanes the spans use.
    public static func timeline(
        _ day: AgendaDay, hours: ClosedRange<Int> = 7...23, calendar: Calendar
    ) -> (spans: [Span], lanes: Int) {
        let from = calendar.date(byAdding: .hour, value: hours.lowerBound, to: day.day)!
        let to = calendar.date(byAdding: .hour, value: hours.upperBound, to: day.day)!
        let spans = spans(day, from: from, to: to, calendar: calendar)
        return (spans, (spans.map(\.lane).max() ?? -1) + 1)
    }

    /// Where `date` falls on a timeline of `hours` on the day starting at
    /// `day`: 0 at its first hour, 1 at its last; outside 0...1 beyond them.
    public static func fraction(
        of date: Date, in day: Date, hours: ClosedRange<Int> = 7...23, calendar: Calendar
    ) -> Double {
        let from = calendar.date(byAdding: .hour, value: hours.lowerBound, to: day)!
        let to = calendar.date(byAdding: .hour, value: hours.upperBound, to: day)!
        return date.timeIntervalSince(from) / to.timeIntervalSince(from)
    }

    private static func spans(_ day: AgendaDay, from: Date, to: Date, calendar: Calendar) -> [Span] {
        let length = to.timeIntervalSince(from)
        guard length > 0 else { return [] }
        var lanes: [String: Int] = [:]
        return day.timed.compactMap { entry in
            let event = entry.event
            let start = max(event.start, from), end = min(event.end, to)
            guard start < end else { return nil }
            let lane = lanes[event.calendarID] ?? lanes.count
            lanes[event.calendarID] = lane
            return Span(
                event: event,
                start: start.timeIntervalSince(from) / length,
                end: end.timeIntervalSince(from) / length,
                lane: lane
            )
        }
    }
}
