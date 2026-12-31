import Foundation
import Testing
@testable import HestiaKit

private func event(
    _ id: String, _ start: Date, _ end: Date, calendar: String = "mila", allDay: Bool = false
) -> CalendarEvent {
    CalendarEvent(
        id: id, title: id, start: start, end: end, isAllDay: allDay, calendarID: calendar,
        color: EventColor(red: 0, green: 0, blue: 0)
    )
}

private func today(_ events: [CalendarEvent], now: Date = at(12)) -> AgendaDay {
    Agenda.days(events, now: now, count: 1, calendar: utc)[0]
}

struct DialLayoutTests {
    @Test func dayFractionGoesRoundOnceADay() {
        #expect(DialLayout.dayFraction(at(0), calendar: utc) == 0)
        #expect(DialLayout.dayFraction(at(6), calendar: utc) == 0.25)
        #expect(DialLayout.dayFraction(at(18), calendar: utc) == 0.75)
    }

    @Test func dayFractionFollowsAShortDay() {
        // 29 March 2026: clocks go forward in Berlin, so the day has 23 hours.
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let noon = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 12))!
        #expect(abs(DialLayout.dayFraction(noon, calendar: berlin) - 11.0 / 23) < 1e-9)
    }

    @Test func ringPlacesTimedEventsAndLeavesAllDayOnesOut() {
        let day = today([
            event("swim", at(6), at(12)),
            event("holiday", at(0), at(0, day: 1), allDay: true),
        ])
        let ring = DialLayout.ring(day, calendar: utc)
        #expect(ring.count == 1)
        #expect(ring[0].start == 0.25)
        #expect(ring[0].end == 0.5)
    }

    @Test func ringCutsEventsAtMidnight() {
        let day = today([event("party", at(21), at(2, day: 1)), event("night", at(22, day: -1), at(3))])
        let ring = DialLayout.ring(day, calendar: utc)
        #expect(ring.map(\.start) == [0, 0.875])
        #expect(ring.map(\.end) == [0.125, 1])
    }

    private var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 29 March 2026 in Berlin: clocks go forward at 02:00 (a 23-hour day).
    private func march29(_ hour: Int, _ minute: Int = 0) -> Date {
        berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: hour, minute: minute))!
    }

    @Test func ringTicksFollowAClockChangeDay() {
        let ticks = DialLayout.hourTicks(on: march29(0), calendar: berlin)
        #expect(ticks.count == 24)
        #expect(abs(ticks[12] - 11.0 / 23) < 1e-9)
        #expect(ticks[0] == 0)
    }

    @Test func aZeroLengthEventStaysAsAPoint() {
        let day = today([event("reminder", at(15), at(15))])
        #expect(DialLayout.ring(day, calendar: utc).map(\.start) == [0.625])
        #expect(DialLayout.ring(day, calendar: utc).map(\.end) == [0.625])
    }
}
