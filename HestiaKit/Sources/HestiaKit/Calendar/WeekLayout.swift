import Foundation

/// A timed event's part on one day of the week grid.
public struct WeekBlock: Equatable, Identifiable, Sendable {
    public var event: CalendarEvent
    /// Where the block sits on this day: the event clipped to the day.
    public var start: Date
    public var end: Date
    /// Overlapping events share the day's width: this one's column, of how many.
    public var column: Int
    public var columns: Int
    public var startsBeforeDay: Bool
    public var endsAfterDay: Bool
    public var isOver: Bool

    public var id: String { event.id }
}

/// One day's column of the time grid.
public struct WeekDay: Equatable, Sendable {
    /// Midnight at the start of the day.
    public var day: Date
    public var isToday: Bool
    /// All-day events, and timed ones that cover the whole day.
    public var allDay: [CalendarEvent]
    public var blocks: [WeekBlock]
}

/// The time grid of the Week, 3 days and Day views: a column per day.
public struct WeekLayout: Equatable, Sendable {
    /// Hours the grid shows, by default 7 to 23, widened to fit every event.
    public static let defaultHours = 7...23
    /// A block is drawn at least this tall, so it also takes this long when
    /// deciding what overlaps.
    static let shortest: TimeInterval = 15 * 60

    public var days: [WeekDay]
    /// The first and last hour lines: the grid runs from `lowerBound`:00 to
    /// `upperBound`:00.
    public var hours: ClosedRange<Int>

    /// `days` columns from `start`'s day; the hours widen to fit their events.
    public static func make(
        _ events: [CalendarEvent], start: Date, days count: Int = 7, now: Date, calendar: Calendar
    ) -> WeekLayout {
        let first = calendar.startOfDay(for: start)
        var low = defaultHours.lowerBound
        var high = defaultHours.upperBound
        let days = (0..<max(count, 1)).map { offset -> WeekDay in
            let day = calendar.date(byAdding: .day, value: offset, to: first)!
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let interval = DateInterval(start: day, end: next)
            let onDay = events.filter { $0.overlaps(interval) }
            let wholeDay = onDay.filter { $0.isAllDay || ($0.start <= day && $0.end >= next) }
            let timed = onDay.filter { event in !wholeDay.contains { $0.id == event.id } }

            var blocks = timed.map { event in
                WeekBlock(
                    event: event, start: max(event.start, day), end: min(event.end, next),
                    column: 0, columns: 1,
                    startsBeforeDay: event.start < day, endsAfterDay: event.end > next,
                    isOver: event.end <= now
                )
            }
            blocks.sort { a, b in
                a.start != b.start ? a.start < b.start : (a.end != b.end ? a.end > b.end : a.event.id < b.event.id)
            }
            placeSideBySide(&blocks)

            for block in blocks {
                low = min(low, calendar.component(.hour, from: block.start))
                // Ending at (or after) the next midnight fills the day to 24.
                let endHour = block.endsAfterDay || block.end >= next
                    ? 24
                    : calendar.component(.hour, from: block.end) + (calendar.component(.minute, from: block.end) > 0 ? 1 : 0)
                high = max(high, endHour)
            }
            return WeekDay(
                day: day, isToday: calendar.isDate(day, inSameDayAs: now),
                allDay: wholeDay.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending },
                blocks: blocks
            )
        }
        return WeekLayout(days: days, hours: low...min(high, 24))
    }

    /// Where `date` falls on `day`'s grid, in clock hours from midnight (0 to
    /// 24): by the clock, not elapsed time, so the day clocks change still
    /// lines up with the hour lines.
    public static func hour(of date: Date, in day: Date, calendar: Calendar) -> Double {
        let start = calendar.startOfDay(for: day)
        guard date > start else { return 0 }
        guard let next = calendar.date(byAdding: .day, value: 1, to: start), date < next else { return 24 }
        let clock = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(clock.hour ?? 0) + Double(clock.minute ?? 0) / 60 + Double(clock.second ?? 0) / 3600
    }

    /// Groups blocks that overlap, directly or through others, and gives each
    /// the first column free at its start; a group shares out the width.
    private static func placeSideBySide(_ blocks: inout [WeekBlock]) {
        var group: [Int] = []
        var groupEnd = Date.distantPast
        var columnEnds: [Date] = []

        func close() {
            for i in group { blocks[i].columns = columnEnds.count }
            group = []
            columnEnds = []
        }

        for i in blocks.indices {
            let start = blocks[i].start
            let end = max(blocks[i].end, start.addingTimeInterval(shortest))
            if start >= groupEnd { close() }
            if let free = columnEnds.firstIndex(where: { $0 <= start }) {
                blocks[i].column = free
                columnEnds[free] = end
            } else {
                blocks[i].column = columnEnds.count
                columnEnds.append(end)
            }
            group.append(i)
            groupEnd = group.count == 1 ? end : max(groupEnd, end)
        }
        close()
    }
}

/// One day of the month grid.
public struct MonthCell: Equatable, Identifiable, Sendable {
    public var day: Date
    /// False for the days of the months before and after.
    public var inMonth: Bool
    public var isToday: Bool
    /// All-day events by title, then timed ones by start.
    public var events: [CalendarEvent]

    public var id: Date { day }
}

/// The Month view: whole weeks, from the locale's first weekday.
public struct MonthLayout: Equatable, Sendable {
    /// The month's first day.
    public var month: Date
    public var weeks: [[MonthCell]]

    public static func make(_ events: [CalendarEvent], month: Date, now: Date, calendar: Calendar) -> MonthLayout {
        let page = CalendarPage(mode: .month, anchor: calendar.dateInterval(of: .month, for: month)!.start)
        let range = page.range(calendar: calendar)
        var cells: [MonthCell] = []
        var day = range.start
        while day < range.end {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let interval = DateInterval(start: day, end: next)
            let onDay = events.filter { $0.overlaps(interval) }
            let allDay = onDay.filter(\.isAllDay).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            let timed = onDay.filter { !$0.isAllDay }.sorted { a, b in a.start != b.start ? a.start < b.start : a.id < b.id }
            cells.append(MonthCell(
                day: day,
                inMonth: calendar.isDate(day, equalTo: page.anchor, toGranularity: .month),
                isToday: calendar.isDate(day, inSameDayAs: now),
                events: allDay + timed
            ))
            day = next
        }
        let weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
        return MonthLayout(month: page.anchor, weeks: weeks)
    }
}

extension Agenda {
    /// The Agenda view's days in two columns, in order: the split that makes
    /// the longer column shortest (a day counts its label and its events).
    /// Days without events are left out, except `keeping` (usually today).
    public static func columns(_ days: [AgendaDay], keeping: Date? = nil) -> ([AgendaDay], [AgendaDay]) {
        let shown = shown(days, keeping: keeping)
        let rows = shown.map { 1 + max(1, $0.allDay.count + $0.timed.count) }
        let total = rows.reduce(0, +)
        var best = 0
        var bestLength = Int.max
        var left = 0
        for split in 0...shown.count {
            if split > 0 { left += rows[split - 1] }
            let longer = max(left, total - left)
            if longer < bestLength {
                bestLength = longer
                best = split
            }
        }
        return (Array(shown[..<best]), Array(shown[best...]))
    }

    /// The days the Agenda view lists: those with events, and `keeping`
    /// (usually today) even when it has none.
    public static func shown(_ days: [AgendaDay], keeping: Date? = nil) -> [AgendaDay] {
        days.filter { !$0.allDay.isEmpty || !$0.timed.isEmpty || $0.day == keeping }
    }
}
