import Foundation

/// The legend under a Calendar page: one swatch per calendar on the page, so
/// everyone can tell whose colour is whose.
public enum CalendarLegend {
    public struct Entry: Equatable, Sendable {
        /// The calendar's name, usually a person ("Mila").
        public var title: String
        public var color: EventColor
    }

    /// The calendars with an event in `range`, by name, each with the colour
    /// of its first event. Calendars without a name are left out.
    public static func entries(_ events: [CalendarEvent], in range: DateInterval) -> [Entry] {
        var colors: [String: EventColor] = [:]
        for event in events where !event.calendarTitle.isEmpty && event.falls(in: range) && colors[event.calendarTitle] == nil {
            colors[event.calendarTitle] = event.color
        }
        return colors.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { Entry(title: $0, color: colors[$0]!) }
    }
}
