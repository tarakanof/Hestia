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
}
