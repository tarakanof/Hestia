import Foundation

/// Whose plans the panel shows and for which day (`CONTEXT.md` › Reading
/// context). Frame's Home and Calendar share it: another person keeps the day,
/// another day keeps the person, and both end with Active. The clock and the
/// current weather never follow it.
public struct ReadingContext: Equatable, Sendable {
    /// The person picked; nobody shows everyone.
    public var filter = FamilyFilter()
    /// The day picked, at its start; nil follows today, midnight included.
    private var picked: Date?

    public init() {}

    /// The day on screen, at its start.
    public func day(now: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: picked ?? now)
    }

    /// True as well for a picked day that midnight has turned into today.
    public func isToday(now: Date, calendar: Calendar) -> Bool {
        calendar.isDate(day(now: now, calendar: calendar), inSameDayAs: now)
    }

    /// Moves so many pages of a Calendar view on (or back): days, weeks or
    /// months. Landing on today follows the clock again.
    public mutating func step(_ count: Int, by mode: CalendarMode = .day, now: Date, calendar: Calendar) {
        let from = day(now: now, calendar: calendar)
        let next = mode == .month
            ? calendar.date(byAdding: .month, value: count, to: from)!
            : calendar.date(byAdding: .day, value: count * CalendarPage(mode: mode, anchor: from).length, to: from)!
        show(next, now: now, calendar: calendar)
    }

    public mutating func show(_ day: Date, now: Date, calendar: Calendar) {
        picked = calendar.isDate(day, inSameDayAs: now) ? nil : calendar.startOfDay(for: day)
    }

    public mutating func returnToToday() {
        picked = nil
    }

    /// Someone removed in Settings can't stay picked.
    public mutating func familyChanged(to family: Family) {
        if filter.member != nil, family.member(filter.member) == nil { filter.clear() }
    }

    /// Nobody has touched the panel for a while: everyone and today again.
    public mutating func displayChanged(to state: DisplayState) {
        filter.displayChanged(to: state)
        if state != .active { picked = nil }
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
