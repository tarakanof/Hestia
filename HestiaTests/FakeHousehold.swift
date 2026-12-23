import Foundation
import HestiaKit
@testable import Hestia

/// A made-up household on fixed dates (#118), for the whole of Frame's Home:
/// the sample family with one student on two shifts, their own and a shared
/// calendar, two plans at once, chores that come back, a calendar read that
/// can stop working and a forecast of a few hours.
///
/// Friday 11 September 2026, before school: the week of Monday 7 has the first
/// shift, so Monday 14 starts the second.
enum FakeHousehold {
    /// In the simulator's zone, which the page's times are written in.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }()

    static func on(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
    }

    static let friday = on(11, 8, 20)
    static let mila = FamilySample.mila
    /// Mum, Dad and Mila, who is at school; the Family calendar is everyone's.
    static let family = FamilySample.school()

    static let events: [CalendarEvent] = {
        func event(
            _ title: String, _ start: Date, _ who: SampleEvents.Person, minutes: Double = 45, allDay: Bool = false
        ) -> CalendarEvent {
            CalendarEvent(
                id: title, title: title, start: start, end: start.addingTimeInterval(allDay ? 86_400 : minutes * 60),
                isAllDay: allDay, calendarID: who.entityID, calendarTitle: who.name, color: who.color,
                location: allDay ? nil : "Town hall"
            )
        }
        return [
            event("Recycling day", on(11), SampleEvents.family, allDay: true),
            // Over Mila's second lesson, and at the same time as Dad's call.
            event("Dentist", on(11, 10), SampleEvents.mila),
            event("Team call", on(11, 10), SampleEvents.dad),
            event("Yoga", on(11, 18), SampleEvents.mum),
            event("Dinner", on(11, 19), SampleEvents.family, minutes: 90),
            event("Market", on(12, 10), SampleEvents.family, minutes: 120),
            event("Football", on(14, 17), SampleEvents.mila, minutes: 60),
        ]
    }()

    static let calendars = SampleEvents.people.map { CalendarRead.Source(id: $0.entityID, name: $0.name) }

    /// Serves `events` until told to stop.
    final class Calendars: CalendarSource, @unchecked Sendable {
        struct Unreachable: Error {}
        private let lock = NSLock()
        private var reachable: Bool

        init(reachable: Bool = true) { self.reachable = reachable }

        func set(reachable: Bool) { lock.withLock { self.reachable = reachable } }

        func read(_ interval: DateInterval) async throws -> CalendarRead {
            guard lock.withLock({ reachable }) else { throw Unreachable() }
            return CalendarRead(events: events.filter { $0.falls(in: interval) }, calendars: calendars)
        }
    }

    /// Seven hours of forecast and no more, rain from noon.
    struct Weather: WeatherSource {
        func report() async throws -> WeatherReport { Self.report }

        static var report: WeatherReport {
            var report = SampleWeather.report(now: friday, calendar: calendar)
            report.hours = report.hours.prefix(7).map { hour in
                var hour = hour
                let rains = hour.date >= on(11, 12)
                hour.condition = rains ? .rain : .partlyCloudy
                hour.precipitationChance = rains ? 0.8 : 0.1
                hour.precipitationAmount = rains ? 1 : 0
                return hour
            }
            return report
        }
    }

    /// Mila's chores as Home Assistant has them. Its automation opens the
    /// done ones again (`recur`); a tick can be made to fail.
    actor Chores: HAToDoLink {
        private var items = Array(FamilySample.items.prefix(3))
        private var feeds: [String: AsyncStream<HAToDoFeed>.Continuation] = [:]
        private var ticksFail = false

        func toDoLists() async throws -> [HAToDoList] { [] }
        func toDoItems(in list: String) async throws -> [HAToDoItem] { items }

        func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> {
            let (stream, continuation) = AsyncStream<HAToDoFeed>.makeStream()
            feeds[list] = continuation
            continuation.yield(.live(items))
            return stream
        }

        func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {
            if ticksFail { throw HALinkError.unreachable }
            guard let index = items.firstIndex(where: { $0.uid == uid }) else { return }
            items[index].status = status
            feeds[list]?.yield(.live(items))
        }

        func failTicks() { ticksFail = true }

        /// The new week: the same chores, all to do.
        func recur() {
            for index in items.indices { items[index].status = .needsAction }
            for feed in feeds.values { feed.yield(.live(items)) }
        }
    }
}
