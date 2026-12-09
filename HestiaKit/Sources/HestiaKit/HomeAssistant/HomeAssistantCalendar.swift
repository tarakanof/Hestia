import Foundation

/// Sends a signed-in request to an HA API path: `HASession` in the app, a
/// fake in tests.
public protocol HARequests: Sendable {
    func send(path: String, method: String, body: Data?) async throws -> (Data, HTTPURLResponse)
}

extension HASession: HARequests {}

/// The family calendars from Home Assistant's `calendar.*` entities (ADR 0008).
///
/// Each load lists the calendars, then reads every calendar's events for the
/// range. One calendar failing (say, its account needs signing in again in
/// HA) doesn't blank or freeze the others: its last events that fall in the
/// range stand in, and `onUnread` hears how many failed. When the list or
/// every calendar fails, the load throws and the panel keeps what it shows.
public actor HomeAssistantCalendar: CalendarSource {
    private let ha: HARequests
    private let panel: Calendar
    private let chosenColors: @Sendable () -> [String: Int]
    private let onUnread: @Sendable (Int) -> Void
    /// The calendars the last load found, for Settings.
    public private(set) var calendars: [HACalendar] = []
    /// The last good answer per calendar, for the range it was read for.
    private var lastGood: [String: (range: DateInterval, events: [CalendarEvent])] = [:]

    public init(
        ha: HARequests, panel: Calendar,
        chosenColors: @escaping @Sendable () -> [String: Int] = { [:] },
        onUnread: @escaping @Sendable (Int) -> Void = { _ in }
    ) {
        self.ha = ha
        self.panel = panel
        self.chosenColors = chosenColors
        self.onUnread = onUnread
    }

    /// Reads which calendars HA has, without their events.
    public func listCalendars() async throws -> [HACalendar] {
        let (data, http) = try await ha.send(path: HACalendarAPI.calendarsPath, method: "GET", body: nil)
        calendars = try HACalendarAPI.calendars(from: data, response: http)
        return calendars
    }

    public func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        let listed = try await listCalendars()
        let indexes = CalendarPalette.assign(listed.map(\.entityID), chosen: chosenColors())

        let ha = ha
        let panel = panel
        let answers = await withTaskGroup(of: (HACalendar, Result<[CalendarEvent], Error>).self) { group in
            for calendar in listed {
                let color = CalendarPalette.colors[indexes[calendar.entityID] ?? 0]
                group.addTask {
                    do {
                        let path = HACalendarAPI.eventsPath(entityID: calendar.entityID, in: interval)
                        let (data, http) = try await ha.send(path: path, method: "GET", body: nil)
                        return (calendar, .success(try HACalendarAPI.events(
                            from: data, response: http, calendar: calendar, color: color, panel: panel
                        )))
                    } catch {
                        return (calendar, .failure(error))
                    }
                }
            }
            var answers: [(HACalendar, Result<[CalendarEvent], Error>)] = []
            for await answer in group { answers.append(answer) }
            return answers
        }

        var events: [CalendarEvent] = []
        var fresh: [String: (range: DateInterval, events: [CalendarEvent])] = [:]
        var failures: [Error] = []
        for (calendar, result) in answers {
            switch result {
            case .success(let read):
                events += read
                fresh[calendar.entityID] = (interval, read)
            case .failure(let error):
                failures.append(error)
                guard let kept = lastGood[calendar.entityID] else { continue }
                events += kept.events.filter { $0.start < interval.end && $0.end > interval.start }
                fresh[calendar.entityID] = kept
            }
        }
        if let first = failures.first, failures.count == answers.count { throw first }
        if !failures.isEmpty { onUnread(failures.count) }
        // Calendars no longer listed are forgotten.
        lastGood = fresh
        return events
    }
}
