import EventKit
import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// The event card's date line (#53), in British English and UTC so it reads
/// the same on every Mac.
@MainActor
struct EventCardTests {
    private static let locale = Locale(identifier: "en_GB")

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = locale
        return calendar
    }

    private static func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private static func event(_ start: Date, _ end: Date, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(
            id: "e", title: "Football practice", start: start, end: end, isAllDay: allDay,
            calendarID: "calendar.robin", calendarTitle: "Robin", color: EventColor(red: 0.2, green: 0.3, blue: 0.9)
        )
    }

    private static func when(_ event: CalendarEvent) -> String {
        EventCardText.when(event, calendar: calendar, locale: locale)
    }

    @Test func namesTheDayAndTheTimes() {
        #expect(Self.when(Self.event(Self.date(9, 16, 30), Self.date(9, 18))) == "Wednesday 9 December · 16:30–18:00")
    }

    @Test func endsAtMidnightOnTheSameDay() {
        #expect(Self.when(Self.event(Self.date(9, 22), Self.date(10))) == "Wednesday 9 December · 22:00–00:00")
    }

    @Test func namesBothDaysOfAnEventAcrossMidnight() {
        #expect(Self.when(Self.event(Self.date(11, 22), Self.date(12, 6, 30)))
            == "Friday 11 December, 22:00 – Saturday 12 December, 06:30")
    }

    @Test func saysAllDayAndTheLastDayOfALongOne() {
        // "All day" follows the test language (`-testLanguage ru`).
        let allDay = String(localized: "All day")
        #expect(Self.when(Self.event(Self.date(9), Self.date(10), allDay: true)) == "Wednesday 9 December · \(allDay)")
        #expect(Self.when(Self.event(Self.date(9), Self.date(12), allDay: true))
            == "Wednesday 9 December – Friday 11 December · \(allDay)")
    }

    /// EventKit ends an all-day event at 23:59:59 of its last day; Hestia's
    /// events end at the next midnight, as Home Assistant's do.
    @Test func namesTheLastDayOfAnAllDayEventFromTheIPadsCalendars() {
        let calendar = Calendar.current
        func local(_ day: Int, _ hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        let kept = EKEvent(eventStore: EKEventStore())
        kept.isAllDay = true
        kept.startDate = local(9)
        kept.endDate = local(11, 13)

        let event = EventKitCalendar.event(kept)

        #expect(event.start == local(9))
        #expect(event.end == local(12))
    }

    /// A block beside the last line still has all its height on the page.
    @Test func keepsAShortBlockOnTheGridsPage() {
        #expect(WeekGrid.top(590, height: 16, page: 600) == 584)
        #expect(WeekGrid.top(100, height: 40, page: 600) == 100)
    }

    @Test func namesTheFamilyMemberWhoseCalendarItIsElseTheCalendar() {
        let event = Self.event(Self.date(9, 16, 30), Self.date(9, 18))
        var shown = CalendarShown(
            page: CalendarPage(mode: .week, anchor: Self.date(7)), now: Self.date(9), events: [event],
            access: .granted, calendar: Self.calendar
        )
        #expect(shown.owner(of: event) == "Robin")

        shown.family = Family(members: [
            FamilyMember(name: "Robin J.", color: 3, picture: .default, calendars: ["calendar.robin"]),
        ])
        #expect(shown.owner(of: event) == "Robin J.")
    }
}

/// A stack's card (#86): each row's hours, and what stays of it when events go.
struct StackCardTests {
    private static let locale = Locale(identifier: "en_GB")

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = locale
        return calendar
    }

    private static func date(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private static func event(_ id: String, _ start: Date, _ end: Date) -> CalendarEvent {
        CalendarEvent(
            id: id, title: id, start: start, end: end, isAllDay: false,
            calendarID: "home", color: EventColor(red: 0.2, green: 0.3, blue: 0.9)
        )
    }

    private static func hours(_ start: Date, _ end: Date) -> String {
        EventCardText.hours(event("e", start, end), on: date(9), calendar: calendar, locale: locale)
    }

    @Test func namesTheHoursAndMarksTheOtherDays() {
        #expect(Self.hours(Self.date(9, 18), Self.date(9, 19)) == "18:00–19:00")
        #expect(Self.hours(Self.date(8, 22), Self.date(9, 6)) == "…–06:00")
        #expect(Self.hours(Self.date(9, 22), Self.date(10, 6)) == "22:00–…")
        // Ending at midnight ends on the day.
        #expect(Self.hours(Self.date(9, 22), Self.date(10, 0)) == "22:00–00:00")
    }

    @Test func keepsOnlyTheEventsStillShownAndClosesWithoutAny() {
        let one = Self.event("one", Self.date(9, 18), Self.date(9, 19))
        let two = Self.event("two", Self.date(9, 18), Self.date(9, 20))
        let selection = CalendarSelection.group(day: Self.date(9), ids: ["one", "two"])

        #expect(CalendarCard(selection, events: [two, one]) == .group(day: Self.date(9), events: [one, two]))
        #expect(CalendarCard(selection, events: [two]) == .group(day: Self.date(9), events: [two]))
        #expect(CalendarCard(selection, events: []) == nil)
        #expect(CalendarCard(.event("one"), events: [two]) == nil)
    }
}
