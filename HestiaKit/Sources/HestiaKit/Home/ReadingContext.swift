import Foundation

/// Whose plans the panel shows and for which day (`CONTEXT.md` › Reading
/// context). Frame's Home and Calendar share it: another person keeps the day,
/// another day keeps the person, and both end with Active. The clock and the
/// current weather never follow it.
public struct ReadingContext: Equatable, Sendable {
    /// The person picked; nobody shows everyone.
    public private(set) var filter = FamilyFilter()
    /// Home shows the school week that holds the day, in place of the day
    /// (#109). Never without a student to show: whatever changes the person or
    /// the family settles it (`settleSchoolWeek`), so nobody can pick around
    /// it. One day opened, Today or another screen closes it too.
    public private(set) var showsSchoolWeek = false
    /// The day picked, at its start; nil follows today, midnight included.
    private var picked: Date?
    /// The instant Home's time scale was moved to (#112), always on the day
    /// picked. Nil while the scale follows the clock, or stands where a day
    /// opens. Another day picked any other way lets go of it.
    public private(set) var moment: Date?
    /// The event a tap chose, among those on at `moment`.
    public private(set) var selected: String?
    /// The day of the month to find again, while paging by month has left
    /// `picked` on the last day of a shorter one. Any other move forgets it.
    private var monthDay: Int?

    public init() {}

    /// The day on screen, at its start.
    public func day(now: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: picked ?? now)
    }

    /// True as well for a picked day that midnight has turned into today.
    public func isToday(now: Date, calendar: Calendar) -> Bool {
        calendar.isDate(day(now: now, calendar: calendar), inSameDayAs: now)
    }

    /// Home is today's as it goes by: no other day and no other hour.
    public func isLive(now: Date, calendar: Calendar) -> Bool {
        moment == nil && isToday(now: now, calendar: calendar)
    }

    /// Home's time scale moved: `instant` and the day it falls on, today's
    /// included, so that midnight passing doesn't move it.
    public mutating func scrub(to instant: Date, calendar: Calendar) {
        moment = instant
        selected = nil
        picked = calendar.startOfDay(for: instant)
        monthDay = nil
    }

    /// A tap on an event, in the agenda or on the scale: `instant` is where
    /// the scale goes for it.
    public mutating func select(_ event: String, at instant: Date, calendar: Calendar) {
        scrub(to: instant, calendar: calendar)
        selected = event
    }

    /// Moves so many pages of a Calendar view on (or back): days, weeks or
    /// months. Landing on today follows the clock again. Months keep the day:
    /// from the 31st through February and back is the 31st.
    public mutating func step(_ count: Int, by mode: CalendarMode = .day, now: Date, calendar: Calendar) {
        let from = day(now: now, calendar: calendar)
        guard mode == .month else {
            let days = count * CalendarPage(mode: mode, anchor: from).length
            return show(calendar.date(byAdding: .day, value: days, to: from)!, now: now, calendar: calendar)
        }
        let wanted = monthDay ?? calendar.component(.day, from: from)
        let first = calendar.date(
            byAdding: .month, value: count, to: calendar.dateInterval(of: .month, for: from)!.start
        )!
        let landed = min(wanted, calendar.range(of: .day, in: .month, for: first)!.count)
        show(calendar.date(byAdding: .day, value: landed - 1, to: first)!, now: now, calendar: calendar)
        if picked != nil, landed < wanted { monthDay = wanted }
    }

    public mutating func show(_ day: Date, now: Date, calendar: Calendar) {
        picked = calendar.isDate(day, inSameDayAs: now) ? nil : calendar.startOfDay(for: day)
        monthDay = nil
        moment = nil
        selected = nil
    }

    /// A tap on a name: that person, or everyone when they were picked already;
    /// nil is Everyone's own button.
    public mutating func tap(_ member: UUID?, in family: Family) {
        if let member { filter.tap(member) } else { filter.clear() }
        settleSchoolWeek(in: family)
    }

    /// The rail's school week, holding the day being read.
    public mutating func openSchoolWeek(in family: Family) {
        showsSchoolWeek = true
        settleSchoolWeek(in: family)
    }

    /// Home shows the day again: the rail's action once more, HOME, or the
    /// Calendar or the house in place of Home.
    public mutating func closeSchoolWeek() {
        showsSchoolWeek = false
    }

    private mutating func settleSchoolWeek(in family: Family) {
        if !HomeSchool.isAvailable(in: family, for: filter.member) { showsSchoolWeek = false }
    }

    /// Home's arrows: a day, or a week over the school week.
    public mutating func stepHome(_ count: Int, now: Date, calendar: Calendar) {
        step(count, by: showsSchoolWeek ? .week : .day, now: now, calendar: calendar)
    }

    /// A day tapped on a school card or week.
    public mutating func open(_ day: CountdownDay, now: Date, calendar: Calendar) {
        guard let date = day.date(in: calendar) else { return }
        show(date, now: now, calendar: calendar)
        showsSchoolWeek = false
    }

    public mutating func returnToToday() {
        showsSchoolWeek = false
        picked = nil
        monthDay = nil
        moment = nil
        selected = nil
    }

    /// Someone removed in Settings can't stay picked, nor the school week stay
    /// open without a timetable.
    public mutating func familyChanged(to family: Family) {
        if filter.member != nil, family.member(filter.member) == nil { filter.clear() }
        settleSchoolWeek(in: family)
    }

    /// Nobody has touched the panel for a while: everyone and today again.
    public mutating func displayChanged(to state: DisplayState) {
        filter.displayChanged(to: state)
        if state != .active { returnToToday() }
    }
}

/// A day beside today, by the calendar's days.
public enum RelativeDay: Equatable, Sendable {
    case yesterday, today, tomorrow, other

    public init(_ day: Date, now: Date, calendar: Calendar) {
        let offset = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)
        ).day
        switch offset {
        case -1: self = .yesterday
        case 0: self = .today
        case 1: self = .tomorrow
        default: self = .other
        }
    }
}
