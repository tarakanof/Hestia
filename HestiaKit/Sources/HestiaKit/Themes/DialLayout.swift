import Foundation

/// Layout for the Dial theme: a day as a 24-hour ring, and a day as a
/// timeline. Positions are fractions from 0 to 1, so any size can draw them.
public enum DialLayout {
    /// A timed event as part of the ring or a timeline. A zero-length event is
    /// a point (`start == end`); the view draws it at a minimum size.
    public struct Span: Equatable, Sendable {
        public var event: CalendarEvent
        public var start: Double
        public var end: Double
        /// Timelines: a lane per calendar, and more while its events overlap,
        /// in order of first use. Always 0 on the ring.
        public var lane: Int
        /// Timelines: the room after the span for its label, up to the next
        /// span in its lane or the end of the timeline. 0 on the ring.
        public var room: Double
        /// The event began on an earlier day (the second day of a night train),
        /// so its own start time is not this day's.
        public var startsBeforeDay = false
        /// The event goes on past this day's midnight.
        public var endsAfterDay = false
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
        let end = calendar.date(byAdding: .day, value: 1, to: day.day)!
        return spans(day, from: day.day, to: end).map {
            var span = $0
            span.lane = 0
            span.room = 0
            return span
        }
    }

    /// The day's timed events on a timeline from `hours.lowerBound` to
    /// `hours.upperBound` o'clock (wall-clock hours), cut at both ends; events
    /// wholly outside are left out. Also returns how many lanes the spans use.
    public static func timeline(
        _ day: AgendaDay, hours: ClosedRange<Int> = 7...23, calendar: Calendar
    ) -> (spans: [Span], lanes: Int) {
        let (from, to) = bounds(day.day, hours: hours, calendar: calendar)
        var spans = spans(day, from: from, to: to)
        for index in spans.indices {
            let span = spans[index]
            let next = spans.filter { $0.lane == span.lane && $0.start >= span.end && $0.event.id != span.event.id }
                .map(\.start).min() ?? 1
            spans[index].room = max(0, next - span.end)
        }
        return (spans, (spans.map(\.lane).max() ?? -1) + 1)
    }

    /// Where `date` falls on a timeline of `hours` on the day starting at
    /// `day`: 0 at its first hour, 1 at its last; outside 0...1 beyond them.
    public static func fraction(
        of date: Date, in day: Date, hours: ClosedRange<Int> = 7...23, calendar: Calendar
    ) -> Double {
        let (from, to) = bounds(day, hours: hours, calendar: calendar)
        return date.timeIntervalSince(from) / to.timeIntervalSince(from)
    }

    /// How far apart a timeline's lanes are and how tall each bar is, for
    /// `count` lanes in `height` points: at most 36 apart and 22 tall, and
    /// always a visible bar however many calendars share the row.
    public static func lanes(height: Double, count: Int) -> (pitch: Double, bar: Double) {
        let pitch = min(36, max(0, height) / Double(max(1, count)))
        return (pitch, min(22, pitch - min(6, pitch * 0.3)))
    }

    /// A part of a Month cell's ring: fractions of the way round, from the top.
    public struct Segment: Equatable, Sendable {
        public var start: Double
        public var end: Double
    }

    /// More events than this still draw this many segments, so each stays
    /// long enough to see.
    public static let maxSegments = 8

    /// A Month cell's ring split into one equal segment per event (up to
    /// `maxSegments`), each followed by a `gap`; a single event closes the ring.
    public static func segments(count: Int, gap: Double) -> [Segment] {
        let count = min(count, maxSegments)
        guard count > 0 else { return [] }
        guard count > 1 else { return [Segment(start: 0, end: 1)] }
        let length = 1 / Double(count)
        return (0..<count).map { index in
            let start = Double(index) * length
            return Segment(start: start, end: start + length - gap)
        }
    }

    private static func wallClock(_ hour: Int, on day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
            ?? calendar.date(byAdding: .hour, value: hour, to: day)!
    }

    private static func bounds(_ day: Date, hours: ClosedRange<Int>, calendar: Calendar) -> (Date, Date) {
        let start = calendar.startOfDay(for: day)
        let from = wallClock(hours.lowerBound, on: start, calendar: calendar)
        let to = hours.upperBound >= 24
            ? calendar.date(byAdding: .day, value: 1, to: start)!
            : wallClock(hours.upperBound, on: start, calendar: calendar)
        return (from, to)
    }

    private static func spans(_ day: AgendaDay, from: Date, to: Date) -> [Span] {
        let length = to.timeIntervalSince(from)
        guard length > 0 else { return [] }
        // Each lane's calendar, and where its last span ends.
        var lanes: [(calendarID: String, end: Double)] = []
        return day.timed.compactMap { entry in
            let event = entry.event
            let start = max(event.start, from)
            let end = max(start, min(event.end, to))
            // A zero-length event counts when it is inside; others must overlap.
            let inside = event.end <= event.start ? (event.start >= from && event.start < to) : start < end
            guard inside else { return nil }
            let left = start.timeIntervalSince(from) / length
            let right = end.timeIntervalSince(from) / length
            // A calendar with one lane runs events back to back in it. Once it
            // has more, a lane is taken again only after a gap, so the title
            // after its last bar still shows.
            let stacked = lanes.filter { $0.calendarID == event.calendarID }.count > 1
            let lane = lanes.firstIndex {
                $0.calendarID == event.calendarID && (stacked ? $0.end < left : $0.end <= left)
            } ?? lanes.count
            if lane == lanes.count {
                lanes.append((event.calendarID, right))
            } else {
                lanes[lane].end = right
            }
            return Span(
                event: event,
                start: left,
                end: right,
                lane: lane,
                room: 0,
                startsBeforeDay: entry.startsBeforeDay,
                endsAfterDay: entry.endsAfterDay
            )
        }
    }
}
