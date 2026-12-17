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
/// range stand in, and `onUnread` hears how many failed. Those are kept per
/// calendar across reads of different ranges (Home's, a page), for the last
/// few ranges read. When the list or every calendar fails, the load throws
/// and the panel keeps what it shows.
public actor HomeAssistantCalendar: CalendarSource {
    private let ha: HARequests
    private let panel: Calendar
    private let chosenColors: @Sendable () -> [String: Int]
    private let onUnread: @Sendable (Int) -> Void
    /// The calendars the last load found, for Settings.
    public private(set) var calendars: [HACalendar] = []
    /// The last good events per calendar, over the ranges read last.
    private var lastGood: [String: Kept] = [:]

    /// How many of a calendar's latest read ranges keep their events.
    static let keptRanges = 6

    /// A calendar's last good events, for the ranges they were read for.
    private struct Kept {
        var ranges: [DateInterval] = []
        var events: [CalendarEvent] = []

        /// A good read of `range`: its events replace those it held there.
        mutating func read(_ read: [CalendarEvent], in range: DateInterval) {
            events.removeAll { $0.falls(in: range) }
            events += read
            ranges.removeAll { $0 == range }
            ranges.append(range)
            if ranges.count > HomeAssistantCalendar.keptRanges { ranges.removeFirst() }
            let kept = ranges
            events.removeAll { event in !kept.contains { event.falls(in: $0) } }
        }
    }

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
        var fresh: [String: Kept] = [:]
        var failures: [Error] = []
        for (calendar, result) in answers {
            switch result {
            case .success(let read):
                events += read
                var kept = lastGood[calendar.entityID] ?? Kept()
                kept.read(read, in: interval)
                fresh[calendar.entityID] = kept
            case .failure(let error):
                failures.append(error)
                guard let kept = lastGood[calendar.entityID] else { continue }
                events += kept.events.filter { $0.falls(in: interval) }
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

private extension CalendarEvent {
    /// Overlaps `range`; an event with no length counts at its start.
    func falls(in range: DateInterval) -> Bool {
        start < range.end && (end > range.start || start >= range.start)
    }
}
