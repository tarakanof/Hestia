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
/// range stand in, the read says from when they are, and `onUnread` hears how
/// many failed. Those are kept per
/// calendar across reads of different ranges (Home's, a page) for the ranges
/// read in the last half hour: Home's is reread every few minutes, so paging
/// never pushes it out. When the list or every calendar fails, the load throws
/// and the panel keeps what it shows.
public actor HomeAssistantCalendar: CalendarSource {
    private let ha: HARequests
    private let panel: Calendar
    private let chosenColors: @Sendable () -> [String: Int]
    private let onUnread: @Sendable (Int) -> Void
    /// The calendars the last load found, for Settings.
    public private(set) var calendars: [HACalendar] = []
    /// The last good events per calendar, over the ranges read lately.
    private var lastGood: [String: Kept] = [:]
    private let now: @Sendable () -> Date
    /// Reads started, and the newest of them to finish: an older one that
    /// finishes later leaves `lastGood` alone.
    private var started = 0
    private var newestFinished = 0

    /// A read range keeps its events this long after it was last read.
    static let keptFor: TimeInterval = 30 * 60

    /// A calendar's last good events, for the ranges they were read for.
    private struct Kept {
        var ranges: [CalendarLedger.Span] = []
        var events: [CalendarEvent] = []

        /// An answer for `range`: its events replace those it held there,
        /// and ranges not read for `keptFor` are forgotten. Only an answer
        /// forgets: a calendar that keeps failing keeps all it had.
        mutating func read(_ read: [CalendarEvent], isWhole: Bool, in range: DateInterval, at now: Date) {
            events.removeAll { $0.falls(in: range) }
            events += read
            ranges.removeAll { now.timeIntervalSince($0.readAt ?? now) > HomeAssistantCalendar.keptFor }
            // Never two times for one day: earlier reads keep what is left.
            ranges = ranges.flatMap { earlier in
                CalendarLedger.missing(earlier.range, from: [range]).compactMap { earlier.clipped(to: $0) }
            }
            ranges.append(.init(range: range, readAt: now, isPartial: !isWhole))
            let kept = ranges.map(\.range)
            events.removeAll { event in !kept.contains { event.falls(in: $0) } }
        }
    }

    public init(
        ha: HARequests, panel: Calendar,
        chosenColors: @escaping @Sendable () -> [String: Int] = { [:] },
        onUnread: @escaping @Sendable (Int) -> Void = { _ in },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.now = now
        self.ha = ha
        self.panel = panel
        self.chosenColors = chosenColors
        self.onUnread = onUnread
    }

    /// Reads which calendars HA has, without their events.
    public func listCalendars() async throws -> [HACalendar] {
        try await readList().calendars
    }

    private func readList() async throws -> (calendars: [HACalendar], isWhole: Bool) {
        let (data, http) = try await ha.send(path: HACalendarAPI.calendarsPath, method: "GET", body: nil)
        let list = try HACalendarAPI.readCalendars(from: data, response: http)
        calendars = list.calendars
        return list
    }

    public func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        try await read(interval).events
    }

    public func read(_ interval: DateInterval) async throws -> CalendarRead {
        started += 1
        let mine = started
        // Confirmed as of the asking: a change made meanwhile may be missing.
        let readAt = now()
        let (listed, isListWhole) = try await readList()
        let indexes = CalendarPalette.assign(listed.map(\.entityID), chosen: chosenColors())

        let ha = ha
        let panel = panel
        typealias Answer = Result<(events: [CalendarEvent], isWhole: Bool), Error>
        let answers = await withTaskGroup(of: (String, Answer).self) { group in
            for calendar in listed {
                let color = CalendarPalette.colors[indexes[calendar.entityID] ?? 0]
                group.addTask {
                    do {
                        let path = HACalendarAPI.eventsPath(entityID: calendar.entityID, in: interval)
                        let (data, http) = try await ha.send(path: path, method: "GET", body: nil)
                        return (calendar.entityID, .success(try HACalendarAPI.readEvents(
                            from: data, response: http, calendar: calendar, color: color, panel: panel
                        )))
                    } catch {
                        return (calendar.entityID, .failure(error))
                    }
                }
            }
            var answers: [String: Answer] = [:]
            for await (id, answer) in group { answers[id] = answer }
            return answers
        }

        var events: [CalendarEvent] = []
        var sources: [CalendarRead.Source] = []
        var fresh: [String: Kept] = [:]
        var failures: [Error] = []
        for calendar in listed {
            var kept = lastGood[calendar.entityID]
            var outcome = CalendarRead.Source.Outcome.read
            switch answers[calendar.entityID] {
            case .success((let read, let isWhole))?:
                events += read
                kept = kept ?? Kept()
                kept?.read(read, isWhole: isWhole, in: interval, at: readAt)
                if !isWhole { outcome = .partly }
            case .failure(let error)?:
                failures.append(error)
                events += (kept?.events ?? []).filter { $0.falls(in: interval) }
                outcome = .failed(standIn: (kept?.ranges ?? []).filter { $0.clipped(to: interval) != nil }.map { span in
                    var standIn = span
                    standIn.isStandIn = true
                    return standIn
                })
            case nil: continue
            }
            fresh[calendar.entityID] = kept
            sources.append(.init(id: calendar.entityID, name: calendar.name, outcome: outcome))
        }
        // Cut short, the calendars didn't fail; being signed out still counts.
        if Task.isCancelled, !failures.isEmpty {
            throw failures.first { ($0 as? HAAuthError) == .signedOut } ?? CancellationError()
        }
        if let first = failures.first, failures.count == listed.count { throw first }
        if !failures.isEmpty { onUnread(failures.count) }
        if mine > newestFinished {
            newestFinished = mine
            // Calendars no longer listed are forgotten.
            lastGood = fresh
        }
        return CalendarRead(events: events, calendars: sources, isListWhole: isListWhole)
    }
}
