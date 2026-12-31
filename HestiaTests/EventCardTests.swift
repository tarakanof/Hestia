import EventKit
import Foundation
import HestiaKit
import SwiftUI
import Testing
import UIKit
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

    /// Also an event with hours that covers the day: it stands with them.
    @Test func saysAllDayForAnEventOfTheWholeDay() {
        let allDay = CalendarEvent(
            id: "e", title: "Holiday", start: Self.date(9), end: Self.date(10), isAllDay: true,
            calendarID: "home", color: EventColor(red: 0.2, green: 0.3, blue: 0.9)
        )
        let words = String(localized: "All day", bundle: .app, locale: Self.locale)
        #expect(EventCardText.hours(allDay, on: Self.date(9), calendar: Self.calendar, locale: Self.locale) == words)
        #expect(Self.hours(Self.date(9), Self.date(10)) == words)
        #expect(Self.hours(Self.date(8, 22), Self.date(11, 6)) == words)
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

/// The all-day events that don't fit on a time grid, and a stack's card.
@MainActor
struct AllDayCardTests {
    nonisolated private static let titles = ["Autumn fair", "Book week", "Class trip", "Day off"]

    private static func shown(_ mode: CalendarMode, open: @escaping (CalendarSelection?) -> Void) -> CalendarShown {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 14))!
        let day = calendar.startOfDay(for: now)
        let events = titles.map { title in
            CalendarEvent(
                id: title, title: title, start: day, end: calendar.date(byAdding: .day, value: 1, to: day)!, isAllDay: true,
                calendarID: "home", color: EventColor(red: 0.2, green: 0.3, blue: 0.9)
            )
        }
        var shown = CalendarShown(
            page: CalendarPage(mode: mode, anchor: mode == .week ? calendar.dateInterval(of: .weekOfYear, for: now)!.start : day),
            now: now, events: events, access: .granted, calendar: calendar
        )
        shown.open = open
        return shown
    }

    /// Taps the button `label` names, in a window of its own.
    private static func tap(_ shown: CalendarShown, _ label: (String) -> Bool) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let host = UIHostingController(rootView: ThemedCalendar(theme: .frame, shown: shown))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        func button() -> NSObject? {
            AccessibilityTree.elements(in: host.view).first {
                $0.accessibilityTraits.contains(.button) && $0.accessibilityLabel.map(label) == true
            }
        }
        #expect(try await comesTrue { button() != nil })
        _ = try #require(button()).accessibilityActivate()
    }

    @Test(arguments: [CalendarMode.day, .threeDays, .week])
    func theRestOfTheAllDayEventsOpenTheDaysList(mode: CalendarMode) async throws {
        var opened: [CalendarSelection?] = []
        let shown = Self.shown(mode) { opened.append($0) }
        let more = String(localized: "+ \(2) more", bundle: .app, locale: .app)
        try await Self.tap(shown) { $0 == more }
        #expect(opened == [.group(day: shown.calendar.startOfDay(for: shown.now), ids: Self.titles)])
    }

    @Test func aRowOfTheListSaysAllDayAndOpensItsEvent() async throws {
        var opened: [CalendarSelection?] = []
        var shown = Self.shown(.week) { opened.append($0) }
        shown.opened = .group(day: shown.calendar.startOfDay(for: shown.now), events: shown.events)
        let allDay = String(localized: "All day", bundle: .app, locale: .app)
        try await Self.tap(shown) { $0.contains("Day off") && $0.contains(allDay) }
        #expect(opened == [.event("Day off")])
    }

    /// Paper's corners are square, as its event card's are.
    @Test(arguments: Theme.allCases)
    func theListHasTheThemesCorners(theme: Theme) throws {
        var shown = Self.shown(.week) { _ in }
        shown.opened = .group(day: shown.now, events: shown.events)
        let renderer = ImageRenderer(content: Color.white.frame(width: 704, height: 700).calendarCard(shown, theme: theme)
            .environment(\.pageLook, PageLook(theme)).environment(\.calendarScrolls, false))
        // Four points into the card's corner (32 and 96 from the page's),
        // which a radius of 22 rounds off and Paper's 2 doesn't.
        let shades = try HeaderSceneryTests.luminances(#require(renderer.cgImage), in: CGRect(x: 36, y: 100, width: 1, height: 1))
        let isCard = abs(shades[0] - HeaderSceneryTests.luminance(FamilyLook.of(theme).background)) < 0.02
        #expect(isCard == (theme == .paper))
    }
}
