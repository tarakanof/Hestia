import Foundation

/// Where an instant lies across the page: the one horizontal axis of Frame's
/// Home, for the scale's hours and bars (#112) and whatever else lines up with
/// them. It runs by elapsed time, so an hour is as wide on the day clocks
/// change, and the hour that comes twice has room for both.
public struct TimeAxis: Equatable, Sendable {
    /// The hours across a page, whatever its width.
    public static let hoursShown = 30.0

    /// The instant at x = 0.
    public var origin: Date
    public var hourWidth: Double

    public init(origin: Date, hourWidth: Double) {
        self.origin = origin
        self.hourWidth = hourWidth
    }

    public static func hourWidth(page: Double) -> Double { page / hoursShown }

    public func x(of date: Date) -> Double {
        date.timeIntervalSince(origin) / 3600 * hourWidth
    }

    public func date(at x: Double) -> Date {
        origin.addingTimeInterval(x / hourWidth * 3600)
    }

    public func length(of interval: DateInterval) -> Double {
        interval.duration / 3600 * hourWidth
    }
}

/// What Home's time scale draws: a few local days in a row and the timed
/// events on them. All-day events stay in the agenda.
public struct HomeTimeline: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        /// Its midnight, and the next one.
        public var start: Date
        public var end: Date
        /// The hours to name. One that a clock change leaves out isn't there;
        /// one that comes twice is named once.
        public var hours: [Date]
    }

    /// One event, whole: through midnight it is still one bar.
    public struct Bar: Equatable, Identifiable, Sendable {
        public var event: CalendarEvent
        public var start: Date
        public var end: Date
        /// Events at the same time share the height: this one's row, of how many.
        public var row: Int
        public var rows: Int

        public var id: String { event.id }

        /// A student's school from first bell to last: time taken, breaks and
        /// all, under its lessons. No agenda row is the whole of it, so a tap
        /// never chooses it.
        public var isSchoolDay: Bool {
            if case .day = event.school?.part { return true }
            return false
        }
    }

    public enum LaneOwner: Equatable, Sendable {
        /// The one lane: a picked person's, or a household's without members.
        case all
        case member(UUID)
        /// What no member was given: shared and unassigned calendars.
        case household
    }

    /// One row of the scale, on the axis all of them share.
    public struct Lane: Equatable, Sendable {
        public var owner: LaneOwner
        public var bars: [Bar]
        /// For each of `days`: only where confirmed is a gap one in recorded
        /// plans.
        public var coverage: [ScheduleCoverage]
        /// For each of `days`: its all-day plans. They have no bar, and are
        /// still recorded.
        public var allDay: [[CalendarEvent]]
    }

    /// Days drawn on each side of the one read: more than the page shows, so
    /// that a drag has the next day's before it gets there.
    static let margin = 2

    public var days: [Day]
    /// Everyone has a lane for each member and one for the household; a picked
    /// person, or a household without members, has one.
    public var lanes: [Lane]

    /// Every lane's, so an event two members were given is there twice.
    public var bars: [Bar] { lanes.flatMap(\.bars) }

    /// The days around the one `day` falls on, `margin` of them each side
    /// (two unless said), with the same events and
    /// lessons as the agenda. `coverage` answers for one lane and one day's
    /// range.
    public init(
        _ events: [CalendarEvent], family: Family, member: UUID?, theme: Theme, around day: Date,
        calendar: Calendar, margin: Int? = nil, coverage: (LaneOwner, DateInterval) -> ScheduleCoverage
    ) {
        let margin = margin ?? Self.margin
        let first = calendar.startOfDay(for: day)
        let days = (-margin...margin).map { offset in
            let start = calendar.date(byAdding: .day, value: offset, to: first)!
            let end = calendar.date(byAdding: .day, value: 1, to: start)!
            let hours = stride(from: 1, to: 24, by: 2).compactMap { hour -> Date? in
                let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start)
                return date.flatMap { calendar.component(.hour, from: $0) == hour ? $0 : nil }
            }
            return Day(start: start, end: end, hours: hours)
        }
        self.days = days
        let span = DateInterval(start: days.first!.start, end: days.last!.end)
        let theirs = family.events(events, for: member, shared: theme.sharedInPersonalView)
        let shown = theirs.filter { $0.overlaps(span) }
        // Rows are shared out among all that overlaps, however far it reaches
        // past these days: a bar over a midnight keeps its height on each.
        let reach = Self.reach(of: span, over: theirs.filter { !$0.isAllDay })
        let timed = theirs.filter { !$0.isAllDay && $0.overlaps(reach) }
        let school = Self.schoolReach(reach, near: span, calendar: calendar)
        let reached = sequence(first: calendar.startOfDay(for: school.start)) {
            calendar.date(byAdding: .day, value: 1, to: $0)
        }.prefix { $0 < school.end }

        func lane(
            _ owner: LaneOwner, school student: UUID?, ofAll: Bool = false, holds: (CalendarEvent) -> Bool
        ) -> Lane {
            let events = timed.filter(holds)
            let allDay = shown.filter { $0.isAllDay && holds($0) }
            var lessons: [CalendarEvent] = []
            var schooldays: [CalendarEvent] = []
            if theme.showsSchool, student != nil || ofAll {
                for day in reached {
                    lessons += family.lessons(on: day, for: student, calendar: calendar)
                    schooldays += family.schoolDays(on: day, for: student, calendar: calendar)
                }
            }
            return Lane(
                owner: owner,
                bars: Self.bars(events + schooldays, lessons: lessons)
                    .filter { $0.start < span.end && ($0.end > span.start || $0.start >= span.start) },
                coverage: days.map { coverage(owner, DateInterval(start: $0.start, end: $0.end)) },
                allDay: days.map { day in
                    allDay.filter { $0.overlaps(DateInterval(start: day.start, end: day.end)) }
                }
            )
        }

        let picked = family.member(member)
        guard picked == nil, !family.members.isEmpty else {
            lanes = [lane(.all, school: picked?.id, ofAll: picked == nil) { _ in true }]
            return
        }
        lanes = family.members.map { member in
            let own = Set(member.calendars)
            return lane(.member(member.id), school: member.id) { own.contains($0.calendarID) }
        }
        let household = lane(.household, school: nil) { family.owner(of: $0.calendarID) == nil }
        // By its calendars, not the days' plans, so that a drag keeps the height.
        if !household.bars.isEmpty || household.allDay.contains(where: { !$0.isEmpty }) || !household.coverage.allSatisfy(\.hasNoCalendars) {
            lanes.append(household)
        }
    }

    /// `span`, grown until nothing that overlaps it reaches past it.
    static func reach(of span: DateInterval, over events: [CalendarEvent]) -> DateInterval {
        var reach = span
        while true {
            let touching = events.filter { $0.overlaps(reach) }
            let grown = DateInterval(
                start: min(reach.start, touching.map(\.start).min() ?? reach.start),
                end: max(reach.end, touching.map(\.end).max() ?? reach.end)
            )
            if grown == reach { return reach }
            reach = grown
        }
    }

    /// The part of `reach` to lay school days out over, two weeks past `span`
    /// each way at most: an event's length is the calendar's word.
    static func schoolReach(_ reach: DateInterval, near span: DateInterval, calendar: Calendar) -> DateInterval {
        DateInterval(
            start: max(reach.start, calendar.date(byAdding: .day, value: -14, to: span.start)!),
            end: min(reach.end, calendar.date(byAdding: .day, value: 14, to: span.end)!)
        )
    }

    /// One lane's: what overlaps shares its height. A lesson is drawn on its
    /// school day, in that one's row.
    private static func bars(_ events: [CalendarEvent], lessons: [CalendarEvent]) -> [Bar] {
        let bars = WeekLayout.sideBySide(events).map {
            Bar(event: $0.event, start: $0.start, end: $0.end, row: $0.column, rows: $0.columns)
        }
        return bars + lessons.compactMap { lesson in
            let school = bars.first {
                $0.isSchoolDay && $0.event.school?.student == lesson.school?.student
                    && $0.start <= lesson.start && $0.end >= lesson.end
            }
            return school.map {
                Bar(event: lesson, start: lesson.start, end: lesson.end, row: $0.row, rows: $0.rows)
            }
        }
    }

    /// The events to have loaded around `day`: its week and the ones beside it,
    /// so that a drag asks for more once a week and not once a day.
    public static func loaded(around day: Date, calendar: Calendar) -> DateInterval {
        let week = calendar.dateInterval(of: .weekOfYear, for: day)!
        return DateInterval(
            start: calendar.date(byAdding: .day, value: -7, to: week.start)!,
            end: calendar.date(byAdding: .day, value: 7, to: week.end)!
        )
    }

    public var span: DateInterval {
        DateInterval(start: days.first!.start, end: days.last!.end)
    }

    /// The event a tap means: the bar under it, or the nearest one near enough
    /// for the smallest touch target, in its own lane before a neighbour's.
    /// `y` is how far below the first lane's top the finger was.
    public func event(at date: Date, y: Double, rowHeight: Double, gap: Double, hourWidth: Double) -> CalendarEvent? {
        func points(_ interval: TimeInterval) -> Double { interval / 3600 * hourWidth }
        let y = min(max(y, 0), Double(lanes.count) * (rowHeight + gap) - gap)
        let near = lanes.enumerated().flatMap { index, lane -> [(event: CalendarEvent, away: Double, beside: Double, across: Double)] in
            let top = Double(index) * (rowHeight + gap)
            let away = max(top - y, y - top - rowHeight, 0)
            guard away <= max((RailMetrics.target - rowHeight) / 2, 0) else { return [] }
            let share = min(max((y - top) / rowHeight, 0), 1)
            return lane.bars.compactMap { bar in
                guard !bar.isSchoolDay else { return nil }
                let beside = max(points(bar.start.timeIntervalSince(date)), points(date.timeIntervalSince(bar.end)), 0)
                let reach = max((RailMetrics.target - points(bar.end.timeIntervalSince(bar.start))) / 2, 0)
                guard beside <= reach else { return nil }
                return (bar.event, away, beside, abs((Double(bar.row) + 0.5) / Double(bar.rows) - share))
            }
        }
        return near.min { ($0.away, $0.beside, $0.across) < ($1.away, $1.beside, $1.across) }?.event
    }

    // MARK: Where the scale stands

    /// The instant under the cursor: the one browsed to, else now on today,
    /// else where the day's plans begin (noon on a day without any).
    public static func center(of day: AgendaDay, moment: Date?, now: Date, calendar: Calendar) -> Date {
        if let moment { return moment }
        if calendar.isDate(day.day, inSameDayAs: now) { return now }
        if let first = day.timed.first { return start(of: first.event, on: day.day, calendar: calendar) }
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day.day) ?? day.day
    }

    /// Where choosing `event` puts the cursor: its start, or the day's own for
    /// one that began before it, so that the day stays.
    public static func start(of event: CalendarEvent, on day: Date, calendar: Calendar) -> Date {
        let midnight = calendar.startOfDay(for: day)
        return event.start < midnight && event.end > midnight ? midnight : event.start
    }

    /// The next half hour, or the one before, for a step without a drag.
    public static func step(from date: Date, forward: Bool, calendar: Calendar) -> Date {
        let half: TimeInterval = 1800
        let day = calendar.startOfDay(for: date)
        let halves = date.timeIntervalSince(day) / half
        // Back from a midnight is the day before's last half hour.
        return day.addingTimeInterval((forward ? halves.rounded(.down) + 1 : halves.rounded(.up) - 1) * half)
    }
}

/// Which agenda row belongs to an instant: what is on then, else what comes
/// next that day.
public struct HomeFocus: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        case on, next
        /// The day's last event is over, or it has none.
        case after, empty
    }

    /// The event to light and bring into view.
    public var row: String?
    public var place: Place
    /// The others on at the same time.
    public var alongside: Set<String> = []

    init(row: String?, place: Place, alongside: Set<String> = []) {
        self.row = row
        self.place = place
        self.alongside = alongside
    }

    /// Of several on at once the last to begin leads, so a lesson isn't lost in
    /// a whole day's event; `selected`, chosen by a tap, comes before it.
    public init(at moment: Date, in day: AgendaDay, selected: String?) {
        let events = day.timed.map(\.event)
        let on = events.filter { $0.isOn(at: moment) }
        let latest = on.map(\.start).max()
        if let lead = on.first(where: { $0.id == selected }) ?? on.first(where: { $0.start == latest }) {
            self.init(row: lead.id, place: .on, alongside: Set(on.map(\.id)).subtracting([lead.id]))
        } else if let next = events.first(where: { $0.start > moment }) {
            self.init(row: next.id, place: .next)
        } else {
            self.init(row: nil, place: events.isEmpty ? .empty : .after)
        }
    }

    /// While Home follows the clock its lit row is `HomeLayout.today`'s; these
    /// are the others on now.
    public static func alongsideNow(_ days: [AgendaDay], now: Date) -> Set<String> {
        guard let today = days.first, let lead = HomeLayout.today(days)?.id else { return [] }
        let focus = HomeFocus(at: now, in: today, selected: lead)
        return focus.row == lead ? focus.alongside : []
    }
}
