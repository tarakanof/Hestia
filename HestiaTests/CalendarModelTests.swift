import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Records what it was asked for and answers with fixed events, or fails.
private final class FakeSource: CalendarSource, @unchecked Sendable {
    var events: [CalendarEvent] = []
    var fails = false
    private(set) var asked: [DateInterval] = []

    func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        asked.append(interval)
        if fails { throw CocoaError(.fileReadUnknown) }
        return events
    }
}

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// 2026-12-08 at `hour` UTC, `day` days later.
private func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: 8 + day, hour: hour, minute: minute))!
}

private func swimming() -> CalendarEvent {
    CalendarEvent(
        id: "1", title: "Swimming", start: at(16, 30), end: at(17, 30), isAllDay: false,
        calendarID: "home", color: EventColor(red: 0, green: 0.6, blue: 0.4)
    )
}

@MainActor
struct CalendarModelTests {
    private let changed = Notification.Name("test.calendarChanged")

    @Test func loadsTodayAndTomorrowOnceAccessIsGranted() async {
        let source = FakeSource()
        source.events = [swimming()]
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )

        await model.start()

        #expect(model.access == .granted)
        #expect(model.events == [swimming()])
        #expect(source.asked == [DateInterval(start: at(0), end: at(0, day: 2))])
    }

    @Test func readsNothingWhenAccessIsDenied() async {
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { false }, calendar: utc, now: { at(14, 35) }
        )

        await model.start()

        #expect(model.access == .denied)
        #expect(source.asked.isEmpty)
    }

    @Test func reloadsWhenTheCalendarChanges() async {
        let source = FakeSource()
        let center = NotificationCenter()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) },
            changes: (center, changed)
        )
        await model.start()

        source.events = [swimming()]
        center.post(name: changed, object: nil)
        await model.waitForReload()

        #expect(model.events == [swimming()])
        #expect(source.asked.count == 2)
    }

    @Test func reloadsForTheNewDayAfterMidnight() async {
        let source = FakeSource()
        var time = at(23, 59)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time }
        )
        await model.start()

        await model.tick()  // same day: nothing to do
        time = at(0, 1, day: 1)
        await model.tick()

        #expect(source.asked == [
            DateInterval(start: at(0), end: at(0, day: 2)),
            DateInterval(start: at(0, day: 1), end: at(0, day: 3)),
        ])
    }

    @Test func keepsTheLastEventsWhenReadingFails() async {
        let source = FakeSource()
        source.events = [swimming()]
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        source.fails = true
        await model.reload()

        #expect(model.events == [swimming()])
    }
}
