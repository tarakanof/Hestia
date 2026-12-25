import Foundation

/// The Calendar screen's views. Agenda is no longer one of them; an iPad may
/// still have it saved as the last chosen.
public enum CalendarMode: String, CaseIterable, Sendable {
    case agenda, day, threeDays, week, month

    /// The views to choose from, in the order of their buttons (#53).
    public static let offered: [CalendarMode] = [.day, .threeDays, .week, .month]

    /// The view on screen for the one last chosen.
    public var shown: CalendarMode { Self.offered.contains(self) ? self : .week }

    /// The days a time-grid view shows side by side; nil for the agenda and
    /// the month.
    public var dayCount: Int? {
        switch self {
        case .day: 1
        case .threeDays: 3
        case .week: 7
        case .agenda, .month: nil
        }
    }
}

/// One page of the Calendar screen: which view, and where it starts. Weeks
/// start on the locale's first weekday (`Calendar.firstWeekday`).
public struct CalendarPage: Hashable, Sendable {
    public var mode: CalendarMode
    /// The first day shown: the day itself for the agenda, Day and 3 days
    /// (today on the current page), the week's first day, or the month's
    /// first day.
    public var anchor: Date

    public init(mode: CalendarMode, anchor: Date) {
        self.mode = mode
        self.anchor = anchor
    }

    /// The page with today on it.
    public static func current(_ mode: CalendarMode, now: Date, calendar: Calendar) -> CalendarPage {
        CalendarPage(mode: mode, anchor: start(of: mode, containing: now, calendar: calendar))
    }

    /// How `next` replaces this page on screen.
    public enum Change: Equatable, Sendable {
        /// A later or an earlier page of the same view.
        case forward, backward
        /// Another view.
        case crossfade
    }

    public func change(to next: CalendarPage) -> Change {
        guard next.mode == mode, next.anchor != anchor else { return .crossfade }
        return next.anchor > anchor ? .forward : .backward
    }

    public func next(calendar: Calendar) -> CalendarPage { moved(1, calendar) }
    public func previous(calendar: Calendar) -> CalendarPage { moved(-1, calendar) }

    /// The days the page shows; load events for this. A month page covers the
    /// whole weeks its grid shows.
    public func range(calendar: Calendar) -> DateInterval {
        switch mode {
        case .agenda, .day, .threeDays, .week:
            return DateInterval(start: anchor, end: calendar.date(byAdding: .day, value: length, to: anchor)!)
        case .month:
            let month = calendar.dateInterval(of: .month, for: anchor)!
            let first = Self.weekStart(month.start, calendar)
            let lastDay = calendar.date(byAdding: .day, value: -1, to: month.end)!
            let end = calendar.date(byAdding: .day, value: 7, to: Self.weekStart(lastDay, calendar))!
            return DateInterval(start: first, end: end)
        }
    }

    /// Whether `now` falls on this page (its own month, for a month page).
    public func contains(_ now: Date, calendar: Calendar) -> Bool {
        Self.start(of: mode, containing: now, calendar: calendar) == anchor
    }

    /// The page in another view: today's when this page shows today,
    /// otherwise the one holding this page's first day.
    public func switched(to mode: CalendarMode, now: Date, calendar: Calendar) -> CalendarPage {
        let day = contains(now, calendar: calendar) ? now : anchor
        return CalendarPage(mode: mode, anchor: Self.start(of: mode, containing: day, calendar: calendar))
    }

    private func moved(_ step: Int, _ calendar: Calendar) -> CalendarPage {
        let next: Date
        switch mode {
        case .agenda, .day, .threeDays, .week: next = calendar.date(byAdding: .day, value: length * step, to: anchor)!
        case .month: next = calendar.date(byAdding: .month, value: step, to: anchor)!
        }
        return CalendarPage(mode: mode, anchor: next)
    }

    /// Days per page, for every view but the month.
    var length: Int { mode.dayCount ?? 7 }

    private static func start(of mode: CalendarMode, containing date: Date, calendar: Calendar) -> Date {
        switch mode {
        case .agenda, .day, .threeDays: calendar.startOfDay(for: date)
        case .week: weekStart(date, calendar)
        case .month: calendar.dateInterval(of: .month, for: date)!.start
        }
    }

    static func weekStart(_ date: Date, _ calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)!.start
    }
}
