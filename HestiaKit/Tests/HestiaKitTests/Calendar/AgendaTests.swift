import Foundation
import Testing
@testable import HestiaKit

private let blue = EventColor(red: 0.2, green: 0.4, blue: 0.9)

private func event(
    _ title: String, _ start: Date, _ end: Date, allDay: Bool = false, calendar: String = "home"
) -> CalendarEvent {
    CalendarEvent(
        id: title, title: title, start: start, end: end, isAllDay: allDay,
        calendarID: calendar, color: blue
    )
}

struct AgendaDaysTests {
    @Test func groupsEventsIntoTodayAndTomorrowInStartOrder() {
        let events = [
            event("Swimming", at(16, 30), at(17, 30)),
            event("School run", at(8), at(8, 45)),
            event("Piano", at(9, day: 1), at(9, 45, day: 1)),
            event("Next week", at(9, day: 7), at(10, day: 7)),
        ]

        let days = Agenda.days(events, now: at(14, 35), count: 2, calendar: utc)

        #expect(days.map(\.day) == [at(0), at(0, day: 1)])
        #expect(days[0].timed.map(\.event.title) == ["School run", "Swimming"])
        #expect(days[1].timed.map(\.event.title) == ["Piano"])
    }

    @Test func keepsAllDayEventsApartSortedByTitle() {
        let events = [
            event("Recycling day", at(0), at(0, day: 1), allDay: true),
            event("Dad in Berlin", at(0), at(0, day: 2), allDay: true),
            event("Dentist", at(10), at(11)),
        ]

        let days = Agenda.days(events, now: at(9), count: 2, calendar: utc)

        #expect(days[0].allDay.map(\.title) == ["Dad in Berlin", "Recycling day"])
        #expect(days[0].timed.map(\.event.title) == ["Dentist"])
        // A multi-day all-day event shows on every day it covers; one that ends at
        // midnight doesn't spill into the next day.
        #expect(days[1].allDay.map(\.title) == ["Dad in Berlin"])
    }

    @Test func showsAnEventSpanningMidnightOnBothDays() {
        let party = event("New Year party", at(22), at(2, day: 1))

        let days = Agenda.days([party], now: at(12), count: 2, calendar: utc)

        #expect(days[0].timed.first?.endsAfterDay == true)
        #expect(days[0].timed.first?.startsBeforeDay == false)
        #expect(days[1].timed.first?.startsBeforeDay == true)
        #expect(days[1].timed.first?.endsAfterDay == false)
    }

    @Test func labelsEachDayOfAMultiDayTimedEvent() {
        let trip = event("Dad in Berlin", at(18), at(20, day: 2))

        let days = Agenda.days([trip], now: at(9), count: 3, calendar: utc)

        // Starts at 18:00, takes all of the middle day, ends at 20:00 on the last.
        #expect(days.map { $0.timed.first?.time } == [.starts(at(18)), .allDay, .ends(at(20, day: 2))])
    }

    @Test func showsOverlappingEventsInStartThenEndOrder() {
        let events = [
            event("Long", at(10), at(12)),
            event("Short", at(10), at(10, 30)),
            event("Later", at(11), at(11, 30)),
        ]

        let days = Agenda.days(events, now: at(9), count: 1, calendar: utc)

        #expect(days[0].timed.map(\.event.title) == ["Short", "Long", "Later"])
    }

    @Test func marksEventsThatAreOver() {
        let events = [
            event("Over", at(8), at(9)),
            event("Now", at(14), at(15)),
            event("Later", at(16), at(17)),
        ]

        let today = Agenda.days(events, now: at(14, 35), count: 1, calendar: utc)[0]

        #expect(today.timed.map(\.isOver) == [true, false, false])
    }

    @Test func startsTheNextDayAtMidnightOnADaylightSavingDay() {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        // 2026-03-29 is 23 hours long in Berlin (clocks go forward at 02:00).
        let date = { (day: Int, hour: Int) in
            berlin.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
        }
        let early = event("Early", date(30, 0), date(30, 1))

        let days = Agenda.days([early], now: date(29, 12), count: 2, calendar: berlin)

        #expect(days[1].day == date(30, 0))
        #expect(days[0].timed.isEmpty)
        #expect(days[1].timed.map(\.event.title) == ["Early"])
    }

    @Test func fetchesExactlyTheDaysItShows() {
        let range = Agenda.range(now: at(14, 35), count: 2, calendar: utc)
        #expect(range == DateInterval(start: at(0), end: at(0, day: 2)))
    }
}

struct AgendaNextTests {
    @Test func picksTheEventGoingOnNow() {
        let events = [
            event("Later", at(16), at(17)),
            event("Now", at(14), at(15)),
        ]
        #expect(Agenda.next(events, now: at(14, 35))?.title == "Now")
    }

    @Test func picksTheNextTimedEventAndSkipsAllDayAndFinishedOnes() {
        let events = [
            event("Over", at(8), at(9)),
            event("Recycling day", at(0), at(0, day: 1), allDay: true),
            event("Swimming", at(16, 30), at(17, 30)),
            event("Piano", at(9, day: 1), at(9, 45, day: 1)),
        ]
        #expect(Agenda.next(events, now: at(14, 35))?.title == "Swimming")
    }

    @Test func hasNothingNextWhenTheDayIsDone() {
        #expect(Agenda.next([event("Over", at(8), at(9))], now: at(14)) == nil)
    }
}

struct AgendaWhenTests {
    @Test func saysNowWithTheEndForAnEventGoingOn() {
        let now = event("Now", at(14), at(15))
        #expect(Agenda.when(now, now: at(14, 35), calendar: utc) == .now(until: at(15)))
    }

    @Test func saysTodayOrTomorrowWithTheStartTime() {
        let later = event("Swimming", at(16, 30), at(17, 30))
        let piano = event("Piano", at(9, day: 1), at(10, day: 1))
        #expect(Agenda.when(later, now: at(14, 35), calendar: utc) == .today(at: at(16, 30)))
        #expect(Agenda.when(piano, now: at(14, 35), calendar: utc) == .tomorrow(at: at(9, day: 1)))
    }

    @Test func givesTheDateForAnythingLater() {
        let trip = event("Trip", at(9, day: 3), at(10, day: 3))
        #expect(Agenda.when(trip, now: at(14, 35), calendar: utc) == .later(at: at(9, day: 3)))
    }
}
