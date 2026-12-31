import Foundation
import Testing
@testable import HestiaKit

/// Plays Home Assistant: answers by path (query included) from a queue, and
/// records what was asked.
private final class FakeHA: HARequests, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: [Result<(Int, String), Error>]] = [:]
    private(set) var asked: [String] = []

    func answer(_ path: String, _ json: String, status: Int = 200) {
        lock.withLock { answers[path, default: []].append(.success((status, json))) }
    }

    func fail(_ path: String, _ error: Error = URLError(.notConnectedToInternet)) {
        lock.withLock { answers[path, default: []].append(.failure(error)) }
    }

    func send(path: String, method: String, body: Data?) async throws -> (Data, HTTPURLResponse) {
        let next = lock.withLock { () -> Result<(Int, String), Error>? in
            asked.append(path)
            guard var queue = answers[path], !queue.isEmpty else { return nil }
            let first = queue.removeFirst()
            answers[path] = queue
            return first
        }
        guard let next else { throw URLError(.badServerResponse) }
        let (status, json) = try next.get()
        let http = HTTPURLResponse(url: URL(string: "http://ha.local:8123" + path)!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(json.utf8), http)
    }
}

private let range = DateInterval(start: at(0), end: at(0, day: 2))
private let list = "/api/calendars"
private let familyPath = "/api/calendars/calendar.family?start=2026-12-08T00:00:00Z&end=2026-12-10T00:00:00Z"
private let milaPath = "/api/calendars/calendar.mila?start=2026-12-08T00:00:00Z&end=2026-12-10T00:00:00Z"
private let twoCalendars = #"[{"entity_id": "calendar.family", "name": "Family"}, {"entity_id": "calendar.mila", "name": "Mila"}]"#

private func event(_ title: String, _ hour: Int) -> String {
    #"{"summary": "\#(title)", "start": {"dateTime": "2026-12-08T\#(hour):00:00+00:00"}, "end": {"dateTime": "2026-12-08T\#(hour):30:00+00:00"}}"#
}

private func tomorrow(_ title: String, _ hour: Int) -> String {
    #"{"summary": "\#(title)", "start": {"dateTime": "2026-12-09T\#(hour):00:00+00:00"}, "end": {"dateTime": "2026-12-09T\#(hour):30:00+00:00"}}"#
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Date
    init(_ date: Date) { stored = date }
    var now: Date {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Int] = []
    var values: [Int] { lock.withLock { stored } }
    func add(_ value: Int) { lock.withLock { stored.append(value) } }
}

private extension HomeAssistantCalendar {
    func events(in interval: DateInterval) async throws -> [CalendarEvent] { try await read(interval).events }
}

struct HomeAssistantCalendarTests {
    @Test func readsEveryCalendarsEventsWithItsNameAndColour() async throws {
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[\(event("Dinner", 19))]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        let source = HomeAssistantCalendar(ha: ha, panel: utc)

        let read = try await source.events(in: range)

        let colors = CalendarPalette.assign(["calendar.family", "calendar.mila"], chosen: [:])
        #expect(read.map(\.title).sorted() == ["Dinner", "Swimming"])
        let swimming = try #require(read.first { $0.title == "Swimming" })
        #expect(swimming.calendarID == "calendar.mila")
        #expect(swimming.calendarTitle == "Mila")
        #expect(swimming.color == CalendarPalette.colors[colors["calendar.mila"]!])
        #expect(await source.calendars == [
            HACalendar(entityID: "calendar.family", name: "Family"),
            HACalendar(entityID: "calendar.mila", name: "Mila"),
        ])
    }

    @Test func usesTheColoursChosenInSettings() async throws {
        let ha = FakeHA()
        ha.answer(list, #"[{"entity_id": "calendar.family", "name": "Family"}]"#)
        ha.answer(familyPath, "[\(event("Dinner", 19))]")
        let source = HomeAssistantCalendar(ha: ha, panel: utc, chosenColors: { ["calendar.family": 2] })

        let read = try await source.events(in: range)

        #expect(read.first?.color == CalendarPalette.colors[2])
    }

    @Test func failsWhenTheCalendarListCannotBeRead() async {
        for answer in [(500, "[]"), (200, "not json")] {
            let ha = FakeHA()
            ha.answer(list, answer.1, status: answer.0)
            let source = HomeAssistantCalendar(ha: ha, panel: utc)

            await #expect(throws: HAAuthError.self) { try await source.events(in: range) }
        }
        let offline = FakeHA()
        offline.fail(list)
        await #expect(throws: URLError.self) {
            try await HomeAssistantCalendar(ha: offline, panel: utc).events(in: range)
        }
    }

    @Test func showsTheOtherCalendarsWhenOneFailsForTheFirstTime() async throws {
        // A calendar whose account needs signing in again in HA mustn't blank
        // the whole panel; how many failed is reported, not which.
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[\(event("Dinner", 19))]")
        ha.answer(milaPath, "oops", status: 500)
        let unread = Counter()
        let source = HomeAssistantCalendar(ha: ha, panel: utc, onUnread: { unread.add($0) })

        let read = try await source.events(in: range)

        #expect(read.map(\.title) == ["Dinner"])
        #expect(unread.values == [1])
    }

    @Test func failsWhenEveryCalendarFails() async throws {
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[\(event("Dinner", 19))]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        ha.answer(list, twoCalendars)
        ha.fail(familyPath)
        ha.fail(milaPath)
        let source = HomeAssistantCalendar(ha: ha, panel: utc)
        _ = try await source.events(in: range)

        // The panel keeps what it shows and tries again soon.
        await #expect(throws: URLError.self) { try await source.events(in: range) }
    }

    @Test func keepsACalendarsLastEventsWhenOnlyItFailsLater() async throws {
        // One broken calendar (say, its account needs signing in again in HA)
        // mustn't freeze every other calendar on the panel.
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[\(event("Dinner", 19))]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[\(event("Dinner", 19)), \(event("Late call", 22))]")
        ha.fail(milaPath)
        let source = HomeAssistantCalendar(ha: ha, panel: utc)

        _ = try await source.events(in: range)
        let read = try await source.events(in: range)

        #expect(read.map(\.title).sorted() == ["Dinner", "Late call", "Swimming"])
    }

    @Test func keepsOnlyTheLastEventsThatFallInTheNewRange() async throws {
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[\(event("Swimming", 16)), \(tomorrow("Piano", 17))]")
        let next = DateInterval(start: at(0, day: 1), end: at(0, day: 3))
        ha.answer(list, twoCalendars)
        ha.answer(HACalendarAPI.eventsPath(entityID: "calendar.family", in: next), "[]")
        ha.fail(HACalendarAPI.eventsPath(entityID: "calendar.mila", in: next))
        let source = HomeAssistantCalendar(ha: ha, panel: utc)
        _ = try await source.events(in: range)

        let read = try await source.events(in: next)

        #expect(read.map(\.title) == ["Piano"])
    }

    @Test func keepsACalendarsEventsFromEarlierReadsAfterReadingAnotherWeek() async throws {
        // Paging reads a week far from Home's range; a calendar failing on
        // the next read of Home's range still shows its Home events (#101).
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        let week = DateInterval(start: at(0, day: 12), end: at(0, day: 19))
        ha.answer(list, twoCalendars)
        ha.answer(HACalendarAPI.eventsPath(entityID: "calendar.family", in: week), "[]")
        ha.answer(HACalendarAPI.eventsPath(entityID: "calendar.mila", in: week), "[]")
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.fail(milaPath)
        let source = HomeAssistantCalendar(ha: ha, panel: utc)
        _ = try await source.events(in: range)
        _ = try await source.events(in: week)

        let read = try await source.events(in: range)

        #expect(read.map(\.title) == ["Swimming"])
    }

    @Test func keepsHomesEventsHoweverManyWeeksArePagedThrough() async throws {
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        let weeks = (1...8).map { DateInterval(start: at(0, day: 7 * $0 + 5), end: at(0, day: 7 * $0 + 12)) }
        for week in weeks {
            ha.answer(list, twoCalendars)
            ha.answer(HACalendarAPI.eventsPath(entityID: "calendar.family", in: week), "[]")
            ha.answer(HACalendarAPI.eventsPath(entityID: "calendar.mila", in: week), "[]")
        }
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.fail(milaPath)
        let source = HomeAssistantCalendar(ha: ha, panel: utc)
        _ = try await source.events(in: range)
        for week in weeks { _ = try await source.events(in: week) }

        let read = try await source.events(in: range)

        #expect(read.map(\.title) == ["Swimming"])
    }

    @Test func forgetsARangeNotReadForHalfAnHour() async throws {
        let clock = Clock(at(12))
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        let week = DateInterval(start: at(0, day: 12), end: at(0, day: 19))
        ha.answer(list, twoCalendars)
        ha.answer(HACalendarAPI.eventsPath(entityID: "calendar.family", in: week), "[]")
        ha.answer(HACalendarAPI.eventsPath(entityID: "calendar.mila", in: week), "[]")
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.fail(milaPath)
        let source = HomeAssistantCalendar(ha: ha, panel: utc, now: { clock.now })
        _ = try await source.events(in: range)
        clock.now = at(12, 31)
        _ = try await source.events(in: week)

        let read = try await source.events(in: range)

        #expect(read.isEmpty)
    }

    @Test func dropsAnEventARereadNoLongerHas() async throws {
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[]")
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.fail(milaPath)
        let source = HomeAssistantCalendar(ha: ha, panel: utc)
        _ = try await source.events(in: range)
        _ = try await source.events(in: range)

        // Swimming was cancelled on the second read: the stand-in has none.
        let read = try await source.events(in: range)

        #expect(read.isEmpty)
    }

    @Test func readsNothingWithoutCalendars() async throws {
        let ha = FakeHA()
        ha.answer(list, "[]")

        let read = try await HomeAssistantCalendar(ha: ha, panel: utc).events(in: range)

        #expect(read.isEmpty)
        #expect(ha.asked == [list])
    }

    @Test func listsTheCalendarsForSettingsWithoutReadingEvents() async throws {
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        let source = HomeAssistantCalendar(ha: ha, panel: utc)

        let listed = try await source.listCalendars()

        #expect(listed.map(\.name) == ["Family", "Mila"])
        #expect(ha.asked == [list])
    }

    // MARK: How far a read goes (#111)

    @Test func saysHowReadingEachCalendarWent() async throws {
        let clock = Clock(at(12))
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[\(event("Swimming", 16))]")
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.fail(milaPath)
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, "[]")
        let source = HomeAssistantCalendar(ha: ha, panel: utc, now: { clock.now })

        let first = try await source.read(range)
        #expect(first.calendars == [.init(id: "calendar.family", name: "Family"), .init(id: "calendar.mila", name: "Mila")])
        clock.now = at(12, 5)
        let second = try await source.read(range)
        // The stand-in keeps the time it was read, not the time it stood in.
        #expect(second.calendars.last?.outcome == .failed(standIn: [.init(range: range, readAt: at(12), isStandIn: true)]))
        clock.now = at(12, 10)
        let third = try await source.read(range)
        #expect(third.calendars.map(\.outcome) == [.read, .read])
        #expect(third.events.isEmpty)
    }

    @Test func aCalendarThatNeverAnsweredHasNothingToStandIn() async throws {
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.fail(milaPath)

        let read = try await HomeAssistantCalendar(ha: ha, panel: utc).read(range)

        #expect(read.calendars.map(\.outcome) == [.read, .failed(standIn: [])])
    }

    @Test func anAnswerWithAMalformedEventIsNotWhole() async throws {
        // The good events show, and stand in later; the calendar isn't
        // vouched for, now or then.
        let ha = FakeHA()
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.answer(milaPath, #"[\#(event("Swimming", 16)), {"summary": "Piano", "start": "soon"}]"#)
        ha.answer(list, twoCalendars)
        ha.answer(familyPath, "[]")
        ha.fail(milaPath)
        let source = HomeAssistantCalendar(ha: ha, panel: utc)

        let read = try await source.read(range)
        #expect(read.events.map(\.title) == ["Swimming"])
        #expect(read.calendars.map(\.outcome) == [.read, .partly])
        let failed = try await source.read(range)
        #expect(failed.events.map(\.title) == ["Swimming"])
        #expect(failed.calendars.last?.outcome != .read)
    }

    @Test func aListWithAMalformedEntryIsNotWhole() async throws {
        let ha = FakeHA()
        ha.answer(list, #"[{"entity_id": "calendar.family", "name": "Family"}, {"name": "Mila"}]"#)
        ha.answer(familyPath, "[]")

        let read = try await HomeAssistantCalendar(ha: ha, panel: utc).read(range)

        #expect(read.calendars.map(\.id) == ["calendar.family"])
        #expect(!read.isListWhole)
    }

    @Test func anOlderReadThatFinishesLastDoesNotBecomeTheStandIn() async throws {
        let ha = HeldHA()
        let source = HomeAssistantCalendar(ha: ha, panel: utc)
        let older = Task { try await source.read(range) }
        await ha.waitForRequests(1)
        let newer = Task { try await source.read(range) }
        await ha.waitForRequests(2)
        // The newer read: Swimming was cancelled.
        ha.answer(1, twoCalendars)
        await ha.waitForRequests(4)
        ha.answer(path: familyPath, "[]")
        ha.answer(path: milaPath, "[]")
        _ = try await newer.value
        ha.answer(0, twoCalendars)
        await ha.waitForRequests(6)
        ha.answer(path: familyPath, "[]")
        ha.answer(path: milaPath, "[\(event("Swimming", 16))]")
        _ = try await older.value

        let next = Task { try await source.read(range) }
        await ha.waitForRequests(7)
        ha.answer(6, twoCalendars)
        await ha.waitForRequests(9)
        ha.answer(path: familyPath, "[]")
        ha.answer(path: milaPath, nil)

        #expect(try await next.value.events.isEmpty)
    }

    @Test func aReadThatIsCancelledSaysNothingAboutTheCalendars() async throws {
        // Paged away after the list came: the requests cut short didn't fail.
        let ha = HeldHA()
        let source = HomeAssistantCalendar(ha: ha, panel: utc)
        let reading = Task { try await source.read(range) }
        await ha.waitForRequests(1)
        ha.answer(0, twoCalendars)
        await ha.waitForRequests(3)
        reading.cancel()
        ha.answer(path: familyPath, "[]")
        ha.answer(path: milaPath, nil)

        await #expect(throws: CancellationError.self) { try await reading.value }
    }
}

/// Holds every request until the test answers it (nil fails it).
private final class HeldHA: HARequests, @unchecked Sendable {
    private let lock = NSLock()
    private var held: [(path: String, continuation: CheckedContinuation<String, Error>?)] = []

    func send(path: String, method: String, body: Data?) async throws -> (Data, HTTPURLResponse) {
        let json = try await withCheckedThrowingContinuation { continuation in
            lock.withLock { held.append((path, continuation)) }
        }
        let http = HTTPURLResponse(url: URL(string: "http://ha.local:8123" + path)!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(json.utf8), http)
    }

    func answer(_ index: Int, _ json: String?) {
        let continuation = lock.withLock { () -> CheckedContinuation<String, Error>? in
            defer { held[index].continuation = nil }
            return held[index].continuation
        }
        if let json { continuation?.resume(returning: json) } else { continuation?.resume(throwing: URLError(.timedOut)) }
    }

    /// Answers the one open request for `path`.
    func answer(path: String, _ json: String?) {
        guard let index = lock.withLock({ held.firstIndex { $0.path == path && $0.continuation != nil } }) else { return }
        answer(index, json)
    }

    func waitForRequests(_ count: Int) async {
        while lock.withLock({ held.count }) < count { await Task.yield() }
    }
}
