import Foundation

/// One of Home Assistant's `calendar.*` entities.
public struct HACalendar: Equatable, Hashable, Sendable {
    public var entityID: String
    /// Its friendly name, usually one per person ("Mila").
    public var name: String

    public init(entityID: String, name: String) {
        self.entityID = entityID
        self.name = name
    }
}

/// Home Assistant's calendar REST API, read strictly (ADR 0008):
/// `GET /api/calendars` and `GET /api/calendars/<entity_id>?start=&end=`.
/// A malformed answer throws; a malformed event or calendar is dropped, and
/// the answer says that it isn't whole.
/// https://developers.home-assistant.io/docs/api/rest
public enum HACalendarAPI {
    public static let calendarsPath = "/api/calendars"

    /// The calendar entities, in HA's order. Entries that aren't calendar
    /// entities in HA's ID form are dropped: the ID goes into a URL path.
    public static func calendars(from data: Data, response: HTTPURLResponse) throws -> [HACalendar] {
        try readCalendars(from: data, response: response).calendars
    }

    /// The same, and whether every entry could be read.
    static func readCalendars(
        from data: Data, response: HTTPURLResponse
    ) throws -> (calendars: [HACalendar], isWhole: Bool) {
        let items = try list(from: data, response: response)
        let calendars = items.compactMap { item -> HACalendar? in
            guard let object = item as? [String: Any],
                  let id = object["entity_id"] as? String, isCalendarID(id)
            else { return nil }
            let name = (object["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return HACalendar(entityID: id, name: name ?? String(id.dropFirst("calendar.".count)))
        }
        return (calendars, calendars.count == items.count)
    }

    /// The events request for `interval`, both ends in UTC.
    public static func eventsPath(entityID: String, in interval: DateInterval) -> String {
        "/api/calendars/\(entityID)?start=\(utcText(interval.start))&end=\(utcText(interval.end))"
    }

    /// The calendar's events. All-day dates are midnights in `panel`'s time
    /// zone, the end day exclusive, as HA sends them.
    public static func events(
        from data: Data, response: HTTPURLResponse,
        calendar: HACalendar, color: EventColor, panel: Calendar
    ) throws -> [CalendarEvent] {
        try readEvents(from: data, response: response, calendar: calendar, color: color, panel: panel).events
    }

    /// The same, and whether every event could be read.
    static func readEvents(
        from data: Data, response: HTTPURLResponse,
        calendar: HACalendar, color: EventColor, panel: Calendar
    ) throws -> (events: [CalendarEvent], isWhole: Bool) {
        let items = try list(from: data, response: response)
        let read = items.compactMap { item in
            event(item, calendar: calendar, color: color, panel: panel)
        }
        // Events without a uid that also share title and times get a counter,
        // so the screens never see two events with one ID.
        var seen: [String: Int] = [:]
        let events = read.map { event in
            seen[event.id, default: 0] += 1
            guard let count = seen[event.id], count > 1 else { return event }
            var renamed = event
            renamed.id += "#\(count)"
            return renamed
        }
        return (events, read.count == items.count)
    }

    /// `calendar.` and a lowercase object ID: letters, digits and underscores.
    static func isCalendarID(_ id: String) -> Bool {
        guard id.hasPrefix("calendar.") else { return false }
        let object = id.dropFirst("calendar.".count)
        return !object.isEmpty && object.allSatisfy {
            $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_")
        }
    }

    private static func list(from data: Data, response: HTTPURLResponse) throws -> [Any] {
        guard response.statusCode == 200 else { throw HAAuthError.server(response.statusCode) }
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
            throw HAAuthError.malformedResponse
        }
        return list
    }

    private static func event(_ item: Any, calendar: HACalendar, color: EventColor, panel: Calendar) -> CalendarEvent? {
        guard let object = item as? [String: Any],
              let title = object["summary"] as? String,
              let start = object["start"] as? [String: Any],
              let end = object["end"] as? [String: Any]
        else { return nil }

        let startDate: Date, endDate: Date, isAllDay: Bool, startText: String, endText: String
        if let s = start["dateTime"] as? String, let e = end["dateTime"] as? String {
            guard let from = dateTime(s), let to = dateTime(e), to >= from else { return nil }
            (startDate, endDate, isAllDay, startText, endText) = (from, to, false, s, e)
        } else if let s = start["date"] as? String, let e = end["date"] as? String {
            guard let from = day(s, panel), let to = day(e, panel), to > from else { return nil }
            (startDate, endDate, isAllDay, startText, endText) = (from, to, true, s, e)
        } else {
            return nil
        }

        // One ID per occurrence: a repeating event's occurrences share a uid.
        let uid = (object["uid"] as? String) ?? "\(title)|\(endText)"
        let occurrence = (object["recurrence_id"] as? String) ?? startText
        return CalendarEvent(
            id: "\(calendar.entityID)|\(uid)|\(occurrence)",
            title: title, start: startDate, end: endDate, isAllDay: isAllDay,
            calendarID: calendar.entityID, calendarTitle: calendar.name, color: color,
            location: object["location"] as? String
        )
    }

    /// An RFC 3339 time with an offset or `Z`; one without a zone is refused.
    private static func dateTime(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }

    /// `yyyy-MM-dd` (an ISO, so Gregorian, date) as that day's midnight in the
    /// panel's time zone; nil for a day that doesn't exist.
    private static func day(_ text: String, _ panel: Calendar) -> Date? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = panel.timeZone
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard components.isValidDate(in: gregorian) else { return nil }
        return gregorian.date(from: components).map { gregorian.startOfDay(for: $0) }
    }

    private static func utcText(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}
