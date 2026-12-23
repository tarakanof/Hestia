import Foundation

/// A calendar's colour, in sRGB components from 0 to 1.
public struct EventColor: Equatable, Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// One event from the iPad's calendars, read only. Never logged or sent anywhere.
public struct CalendarEvent: Equatable, Identifiable, Codable, Sendable {
    /// Unique per occurrence, so repeating events don't collide.
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarID: String
    /// The calendar's name; calendars are usually one per person ("Mila").
    public var calendarTitle: String
    public var color: EventColor
    /// Where it happens, as the calendar wrote it; nil when blank. Shown on
    /// the event card only.
    public var location: String?
    /// Shown faded: a shared calendar's event while a family member's
    /// filter is on (`Family.events(_:for:)`).
    public var isDimmed = false
    /// Set on a row made from a school timetable (`Family.lessons`), which no
    /// calendar has: it is only ever shown, never kept or sent.
    public var school: SchoolMark?

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool,
        calendarID: String, calendarTitle: String = "", color: EventColor, location: String? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.color = color
        let place = location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.location = place.isEmpty ? nil : place
    }

    /// Whether any part of the event falls in `[start, end)`. A zero-length event
    /// counts when it starts inside.
    func overlaps(_ interval: DateInterval) -> Bool {
        if end <= start {
            return start >= interval.start && start < interval.end
        }
        return start < interval.end && end > interval.start
    }

    /// Under way at `instant`; one with no length lasts its minute.
    public func isOn(at instant: Date) -> Bool {
        start <= instant && max(end, start.addingTimeInterval(60)) > instant
    }

    /// Overlaps `range`, for keeping a loaded range's events: one with no
    /// length counts at its start.
    public func falls(in range: DateInterval) -> Bool {
        start < range.end && (end > range.start || start >= range.start)
    }
}

/// Where the events come from (EventKit in the app, a fake in tests).
public protocol CalendarSource: Sendable {
    /// Events overlapping `interval`, from the calendars Hestia shows, and how
    /// reading each calendar went. Throws when none could be read.
    func read(_ interval: DateInterval) async throws -> CalendarRead
}
