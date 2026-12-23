import Foundation

/// A whole look for every screen (Ambient, Glance, Night, the Calendar, and
/// later the Weather screen), not only a palette: the themes differ in
/// layout. Chosen in Settings; Frame is the default.
public enum Theme: String, CaseIterable, Codable, Sendable {
    /// Warm paper, thick ink rules, narrow heavy numbers, cards.
    case frame
    /// Quiet editorial: a thin serif clock, hairlines, thin colour marks.
    case paper
    /// Time as a shape: a 24-hour ring, days as timelines.
    case dial
}

extension Theme {
    /// The Calendar views the theme offers, in the order of its buttons.
    /// Frame follows ha-frame-starter (#53); Paper and Dial keep their Agenda.
    public var calendarModes: [CalendarMode] {
        switch self {
        case .frame: [.day, .threeDays, .week, .month]
        case .paper, .dial: [.agenda, .week, .month]
        }
    }

    /// The view the theme shows for the one last chosen: itself when the
    /// theme offers it, otherwise Week. The choice is kept, so switching back
    /// to the theme it came from shows it again.
    public func calendarMode(_ chosen: CalendarMode) -> CalendarMode {
        calendarModes.contains(chosen) ? chosen : .week
    }

    /// Frame's personal views hold only what is known to be the person's
    /// (#107); Paper and Dial keep the shared calendars, dimmed.
    public var sharedInPersonalView: SharedInPersonalView {
        self == .frame ? .hidden : .dimmed
    }

    /// Lessons (#109) show in Frame only, on Home and the person page.
    public var showsSchool: Bool { self == .frame }
}

extension CalendarPage {
    /// The page as `theme` shows it: itself in a view the theme offers,
    /// otherwise the page of `Theme.calendarMode` holding this one (today's
    /// when it shows today). A page browsed in one theme stays meaningful
    /// after the theme changes.
    public func shown(in theme: Theme, now: Date, calendar: Calendar) -> CalendarPage {
        let mode = theme.calendarMode(self.mode)
        return mode == self.mode ? self : switched(to: mode, now: now, calendar: calendar)
    }
}
