import Foundation
import Testing
@testable import HestiaKit

private let blue = EventColor(red: 0.2, green: 0.4, blue: 0.9)

private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> CalendarEvent {
    CalendarEvent(id: title, title: title, start: start, end: end, isAllDay: allDay, calendarID: "home", color: blue)
}

/// Monday-first and Sunday-first calendars in UTC.
private func weekCalendar(firstWeekday: Int, zone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

private let monday = weekCalendar(firstWeekday: 2)
private let sunday = weekCalendar(firstWeekday: 1)

/// `at()` is Tuesday 8 December 2026, UTC.
private func day(_ d: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    at(hour, minute, day: d - 8)
}

struct CalendarPageTests {
    @Test func startsTheWeekOnTheLocalesFirstDay() {
        let now = day(8, 14, 35)

        #expect(CalendarPage.current(.week, now: now, calendar: monday).range(calendar: monday)
            == DateInterval(start: day(7), end: day(14)))
        #expect(CalendarPage.current(.week, now: now, calendar: sunday).range(calendar: sunday)
            == DateInterval(start: day(6), end: day(13)))
    }

    @Test func coversTheWholeWeeksAroundTheMonth() {
        // December 2026 starts on a Tuesday and ends on a Thursday.
        let page = CalendarPage.current(.month, now: day(8, 14), calendar: monday)

        #expect(page.anchor == day(1))
        #expect(page.range(calendar: monday) == DateInterval(start: day(0), end: day(35)))
    }

    @Test func showsTheAgendaFromTodayForAWeek() {
        let page = CalendarPage.current(.agenda, now: day(8, 14, 35), calendar: monday)

        #expect(page.range(calendar: monday) == DateInterval(start: day(8), end: day(15)))
    }

    @Test func pagesByAWeekOrAMonthAndBack() {
        let week = CalendarPage.current(.week, now: day(8, 14), calendar: monday)
        #expect(week.next(calendar: monday).anchor == day(14))
        #expect(week.previous(calendar: monday).anchor == day(0))

        let month = CalendarPage.current(.month, now: day(8, 14), calendar: monday)
        #expect(month.next(calendar: monday).anchor == day(32))  // 1 January 2027
        #expect(month.previous(calendar: monday).anchor == day(-29))  // 1 November

        let agenda = CalendarPage.current(.agenda, now: day(8, 14), calendar: monday)
        #expect(agenda.next(calendar: monday).anchor == day(15))
    }

    @Test func knowsWhetherItShowsToday() {
        let week = CalendarPage.current(.week, now: day(8, 14), calendar: monday)

        #expect(week.contains(day(8, 14), calendar: monday))
        #expect(!week.next(calendar: monday).contains(day(8, 14), calendar: monday))
    }

    @Test func switchingModeKeepsThePlaceInTime() {
        let nextMonth = CalendarPage.current(.month, now: day(8, 14), calendar: monday).next(calendar: monday)

        let week = nextMonth.switched(to: .week, now: day(8, 14), calendar: monday)

        #expect(week.range(calendar: monday).contains(day(32)))
        // Back on the current month, the week is today's.
        let current = CalendarPage.current(.month, now: day(8, 14), calendar: monday)
        #expect(current.switched(to: .week, now: day(8, 14), calendar: monday).anchor == day(7))
    }
}

/// Day and 3 days (#53): today first, paged by their own length.
struct DayPageTests {
    @Test func showsOneDayFromTodayAndPagesByADay() {
        let page = CalendarPage.current(.day, now: day(8, 14, 35), calendar: monday)

        #expect(page.range(calendar: monday) == DateInterval(start: day(8), end: day(9)))
        #expect(page.next(calendar: monday).anchor == day(9))
        #expect(page.previous(calendar: monday).anchor == day(7))
    }

    @Test func showsThreeDaysFromTodayAndPagesByThree() {
        let page = CalendarPage.current(.threeDays, now: day(8, 14, 35), calendar: monday)

        #expect(page.range(calendar: monday) == DateInterval(start: day(8), end: day(11)))
        #expect(page.next(calendar: monday).anchor == day(11))
        #expect(page.previous(calendar: monday).anchor == day(5))
    }

    @Test func knowsOnlyTodaysPageAsTheCurrentOne() {
        let now = day(8, 14)
        let threeDays = CalendarPage.current(.threeDays, now: now, calendar: monday)

        #expect(threeDays.contains(now, calendar: monday))
        #expect(!threeDays.next(calendar: monday).contains(now, calendar: monday))
        #expect(!CalendarPage.current(.day, now: now, calendar: monday).next(calendar: monday).contains(now, calendar: monday))
    }

    @Test func switchingToADayKeepsThePlaceInTime() {
        let now = day(8, 14)
        let nextMonth = CalendarPage.current(.month, now: now, calendar: monday).next(calendar: monday)

        // Another month: its first day. Today's week: today.
        #expect(nextMonth.switched(to: .day, now: now, calendar: monday).anchor == day(32))
        let week = CalendarPage.current(.week, now: now, calendar: monday)
        #expect(week.switched(to: .threeDays, now: now, calendar: monday).anchor == day(8))
        // And from 3 days back to the week that holds its first day.
        let later = CalendarPage(mode: .threeDays, anchor: day(15))
        #expect(later.switched(to: .week, now: now, calendar: monday).anchor == day(14))
    }
}

/// Each theme offers its own views; a view it lacks shows as its Week (#53).
struct CalendarModesByThemeTests {
    @Test func frameOffersDayThreeDaysWeekAndMonth() {
        #expect(Theme.frame.calendarModes == [.day, .threeDays, .week, .month])
        #expect(Theme.paper.calendarModes == [.agenda, .week, .month])
        #expect(Theme.dial.calendarModes == [.agenda, .week, .month])
    }

    @Test func aPageInAViewTheThemeLacksMovesToItsWeek() {
        let now = day(8, 14)
        // Frame's Day page, three days on, under Paper: Paper's week holding it.
        let onePage = CalendarPage(mode: .day, anchor: day(11))
        #expect(onePage.shown(in: .paper, now: now, calendar: monday) == CalendarPage(mode: .week, anchor: day(7)))
        // Paper's Agenda on today, under Frame: today's week.
        let agenda = CalendarPage.current(.agenda, now: now, calendar: monday)
        #expect(agenda.shown(in: .frame, now: now, calendar: monday) == CalendarPage.current(.week, now: now, calendar: monday))
        // A view the theme offers stays as it is.
        let threeDays = CalendarPage(mode: .threeDays, anchor: day(15))
        #expect(threeDays.shown(in: .frame, now: now, calendar: monday) == threeDays)
    }

    @Test func aViewTheThemeLacksShowsAsItsWeek() {
        #expect(Theme.frame.calendarMode(.agenda) == .week)
        #expect(Theme.frame.calendarMode(.day) == .day)
        #expect(Theme.paper.calendarMode(.day) == .week)
        #expect(Theme.dial.calendarMode(.threeDays) == .week)
        #expect(Theme.dial.calendarMode(.agenda) == .agenda)
    }
}

struct CalendarPageChangeTests {
    private let week = CalendarPage.current(.week, now: day(8, 14), calendar: monday)

    @Test func goesTheWayTheDatesRun() {
        #expect(week.change(to: week.next(calendar: monday)) == .forward)
        #expect(week.change(to: week.previous(calendar: monday)) == .backward)
    }

    @Test func crossFadesAnotherView() {
        // Month starts earlier than the week, but it isn't a page back.
        #expect(week.change(to: week.switched(to: .month, now: day(8, 14), calendar: monday)) == .crossfade)
    }

    @Test func crossFadesThePageAlreadyShown() {
        #expect(week.change(to: week) == .crossfade)
    }
}

struct WeekLayoutTests {
    private let start = day(7)

    @Test func putsEachEventInItsDaysColumn() {
        let layout = WeekLayout.make([
            event("Dentist", day(8, 10), day(8, 11)),
            event("Market", day(12, 10), day(12, 12)),
        ], start: start, now: day(8, 9), calendar: monday)

        #expect(layout.days.map(\.day) == (7...13).map { day($0) })
        #expect(layout.days[1].isToday)
        #expect(layout.days[1].blocks.map(\.event.title) == ["Dentist"])
        #expect(layout.days[5].blocks.map(\.event.title) == ["Market"])
    }

    @Test func laysOutOneDay() {
        let layout = WeekLayout.make([
            event("Dentist", day(8, 10), day(8, 11)),
            event("Market", day(9, 10), day(9, 12)),
            event("Recycling", day(8), day(9), allDay: true),
        ], start: day(8), days: 1, now: day(8, 9), calendar: monday)

        #expect(layout.days.map(\.day) == [day(8)])
        #expect(layout.days[0].isToday)
        #expect(layout.days[0].blocks.map(\.event.title) == ["Dentist"])
        #expect(layout.days[0].allDay.map(\.title) == ["Recycling"])
    }

    @Test func laysOutThreeDaysFromAnyWeekday() {
        let layout = WeekLayout.make([
            event("Choir", day(9, 18), day(9, 19)),
            event("Football", day(9, 18, 30), day(9, 19, 30)),
            event("Market", day(12, 10), day(12, 12)),
        ], start: day(9), days: 3, now: day(8, 9), calendar: monday)

        #expect(layout.days.map(\.day) == [day(9), day(10), day(11)])
        #expect(layout.days.map(\.isToday) == [false, false, false])
        #expect(layout.days[0].blocks.map(\.column) == [0, 1])
        #expect(layout.days[0].blocks.map(\.columns) == [2, 2])
        // Saturday's market is off the page.
        #expect(layout.days.allSatisfy { !$0.blocks.contains { $0.event.title == "Market" } })
    }

    @Test func widensTheHoursOnlyForTheDaysShown() {
        let events = [event("Gym", day(10, 5, 30), day(10, 6, 30))]

        #expect(WeekLayout.make(events, start: day(8), days: 1, now: day(8, 9), calendar: monday).hours == 7...23)
        #expect(WeekLayout.make(events, start: day(8), days: 3, now: day(8, 9), calendar: monday).hours == 5...23)
    }

    @Test func setsOverlappingEventsSideBySide() {
        let layout = WeekLayout.make([
            event("Football", day(9, 18), day(9, 19)),
            event("Parent meeting", day(9, 18, 30), day(9, 19, 30)),
            event("Choir", day(9, 18, 45), day(9, 20, 15)),
            event("Late call", day(9, 21), day(9, 22)),
        ], start: start, now: day(8, 9), calendar: monday)

        let blocks = layout.days[2].blocks
        let columns = Dictionary(uniqueKeysWithValues: blocks.map { ($0.event.title, ($0.column, $0.columns)) })
        #expect(columns["Football"]! == (0, 3))
        #expect(columns["Parent meeting"]! == (1, 3))
        #expect(columns["Choir"]! == (2, 3))
        // Not overlapping anything: the full width.
        #expect(columns["Late call"]! == (0, 1))
    }

    @Test func reusesAColumnOnceItsEventHasEnded() {
        let layout = WeekLayout.make([
            event("Team call", day(10, 9), day(10, 10)),
            event("Physio", day(10, 9, 30), day(10, 10, 15)),
            event("Coffee", day(10, 10), day(10, 10, 30)),
        ], start: start, now: day(8, 9), calendar: monday)

        let columns = Dictionary(uniqueKeysWithValues: layout.days[3].blocks.map { ($0.event.title, ($0.column, $0.columns)) })
        #expect(columns["Team call"]! == (0, 2))
        #expect(columns["Physio"]! == (1, 2))
        #expect(columns["Coffee"]! == (0, 2))
    }

    @Test func keepsAllDayEventsInTheirOwnRowOnEveryDayTheyCover() {
        let layout = WeekLayout.make([
            event("Dad in Berlin", day(9), day(12), allDay: true),
        ], start: start, now: day(8, 9), calendar: monday)

        #expect(layout.days.map { $0.allDay.map(\.title) } == [[], [], ["Dad in Berlin"], ["Dad in Berlin"], ["Dad in Berlin"], [], []])
        #expect(layout.days.allSatisfy { $0.blocks.isEmpty })
    }

    @Test func splitsAnEventAcrossMidnight() {
        let layout = WeekLayout.make([
            event("Night train", day(11, 22), day(12, 6, 30)),
        ], start: start, now: day(8, 9), calendar: monday)

        let friday = layout.days[4].blocks[0]
        let saturday = layout.days[5].blocks[0]
        #expect(friday.start == day(11, 22) && friday.end == day(12))
        #expect(friday.endsAfterDay && !friday.startsBeforeDay)
        #expect(saturday.start == day(12) && saturday.end == day(12, 6, 30))
        #expect(saturday.startsBeforeDay)
        // The grid opens at midnight to show the morning part.
        #expect(layout.hours.lowerBound == 0)
    }

    @Test func showsADayCoveredByATimedEventAsAllDay() {
        let layout = WeekLayout.make([
            event("Conference", day(8, 9), day(10, 17)),
        ], start: start, now: day(8, 9), calendar: monday)

        #expect(layout.days[2].allDay.map(\.title) == ["Conference"])
        #expect(layout.days[2].blocks.isEmpty)
        #expect(layout.days[1].blocks.map(\.event.title) == ["Conference"])
        #expect(layout.days[3].blocks.map(\.event.title) == ["Conference"])
    }

    @Test func opensTheHoursFromSevenToElevenAndWidensForEarlyOrLateEvents() {
        let plain = WeekLayout.make([event("Lunch", day(8, 12), day(8, 13))], start: start, now: day(8, 9), calendar: monday)
        #expect(plain.hours == 7...23)

        let wide = WeekLayout.make([
            event("Gym", day(9, 5, 30), day(9, 6, 30)),
        ], start: start, now: day(8, 9), calendar: monday)
        #expect(wide.hours == 5...23)

        let toMidnight = WeekLayout.make([
            event("Party", day(12, 23), day(13, 0)),
        ], start: start, now: day(8, 9), calendar: monday)
        #expect(toMidnight.hours == 7...24)
    }

    @Test func fadesWhatIsOver() {
        let layout = WeekLayout.make([
            event("School run", day(8, 8), day(8, 8, 45)),
            event("Swimming", day(8, 16, 30), day(8, 17, 30)),
        ], start: start, now: day(8, 14, 35), calendar: monday)

        #expect(layout.days[1].blocks.map(\.isOver) == [true, false])
    }

    @Test func placesTimesByTheClockOnTheDayClocksGoForward() {
        // 29 March 2026 in Berlin skips 02:00–03:00: 03:00 is only two hours
        // after midnight, but sits on the 03 line.
        let berlin = weekCalendar(firstWeekday: 2, zone: "Europe/Berlin")
        let sunday = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29))!
        let three = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 3))!
        let halfFour = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 4, minute: 30))!
        let monday = berlin.date(from: DateComponents(year: 2026, month: 3, day: 30))!

        #expect(WeekLayout.hour(of: three, in: sunday, calendar: berlin) == 3)
        #expect(WeekLayout.hour(of: halfFour, in: sunday, calendar: berlin) == 4.5)
        #expect(WeekLayout.hour(of: monday, in: sunday, calendar: berlin) == 24)
        #expect(WeekLayout.hour(of: sunday.addingTimeInterval(-60), in: sunday, calendar: berlin) == 0)
    }

    @Test func keepsSevenDaysOnTheDayClocksGoForward() {
        let berlin = weekCalendar(firstWeekday: 2, zone: "Europe/Berlin")
        let weekStart = berlin.date(from: DateComponents(year: 2026, month: 3, day: 23))!
        let sundayLunch = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 12))!

        let layout = WeekLayout.make([
            event("Lunch", sundayLunch, sundayLunch.addingTimeInterval(3600)),
        ], start: weekStart, now: weekStart, calendar: berlin)

        #expect(layout.days.count == 7)
        #expect(layout.days.allSatisfy { berlin.component(.hour, from: $0.day) == 0 })
        #expect(layout.days[6].blocks.map(\.event.title) == ["Lunch"])
    }
}

struct MonthLayoutTests {
    @Test func laysOutWholeWeeksFromTheLocalesFirstDay() {
        let layout = MonthLayout.make([], month: day(1), now: day(8, 9), calendar: monday)

        #expect(layout.weeks.count == 5)
        #expect(layout.weeks.allSatisfy { $0.count == 7 })
        #expect(layout.weeks[0][0].day == day(0))  // Monday 30 November
        #expect(!layout.weeks[0][0].inMonth)
        #expect(layout.weeks[0][1].inMonth)
        #expect(layout.weeks[1][1].isToday)
    }

    @Test func listsAllDayEventsFirstThenTimedInOrder() {
        let layout = MonthLayout.make([
            event("Swimming", day(8, 16, 30), day(8, 17, 30)),
            event("School run", day(8, 8), day(8, 8, 45)),
            event("Recycling day", day(8), day(9), allDay: true),
            event("Dad in Berlin", day(9), day(12), allDay: true),
        ], month: day(1), now: day(8, 9), calendar: monday)

        let tuesday = layout.weeks[1][1]
        #expect(tuesday.events.map(\.title) == ["Recycling day", "School run", "Swimming"])
        #expect(layout.weeks[1][2].events.map(\.title) == ["Dad in Berlin"])
        #expect(layout.weeks[1][4].events.map(\.title) == ["Dad in Berlin"])
        #expect(layout.weeks[1][5].events.isEmpty)
    }

    @Test func needsSixWeeksForSomeMonths() {
        // August 2026 starts on a Saturday: six Monday-first rows.
        let august = monday.date(from: DateComponents(year: 2026, month: 8, day: 1))!

        #expect(MonthLayout.make([], month: august, now: day(8), calendar: monday).weeks.count == 6)
    }
}

struct AgendaPageTests {
    @Test func startsALaterPageOnItsOwnDayAndFadesOnlyWhatIsOver() {
        let days = Agenda.days([
            event("Market", day(19, 10), day(19, 12)),
        ], from: day(15), count: 7, now: day(8, 14), calendar: monday)

        #expect(days.map(\.day) == (15...21).map { day($0) })
        #expect(days[4].timed.map(\.isOver) == [false])
    }
}

struct AgendaColumnsTests {
    private func agendaDay(_ d: Int, events count: Int) -> AgendaDay {
        let timed = (0..<count).map { i in
            AgendaEntry(event: event("e\(d)-\(i)", day(d, 9 + i), day(d, 10 + i)), startsBeforeDay: false, endsAfterDay: false, isOver: false)
        }
        return AgendaDay(day: day(d), allDay: [], timed: timed)
    }

    @Test func splitsTheDaysInOrderSoBothColumnsAreAboutAsLong() {
        let days = [agendaDay(8, events: 6), agendaDay(9, events: 2), agendaDay(10, events: 1), agendaDay(11, events: 3), agendaDay(12, events: 2)]

        let (left, right) = Agenda.columns(days)

        #expect(left.map(\.day) == [day(8), day(9)])
        #expect(right.map(\.day) == [day(10), day(11), day(12)])
    }

    @Test func dropsEmptyDaysButKeepsToday() {
        let days = [agendaDay(8, events: 0), agendaDay(9, events: 0), agendaDay(10, events: 2)]

        let (left, right) = Agenda.columns(days, keeping: day(8))

        #expect((left + right).map(\.day) == [day(8), day(10)])
    }
}

struct AgendaShownTests {
    private func agendaDay(_ d: Int, events count: Int) -> AgendaDay {
        let timed = (0..<count).map { i in
            AgendaEntry(event: event("e\(d)-\(i)", day(d, 9 + i), day(d, 10 + i)), startsBeforeDay: false, endsAfterDay: false, isOver: false)
        }
        return AgendaDay(day: day(d), allDay: [], timed: timed)
    }

    @Test func keepsDaysWithEventsAndTheKeptDayInOrder() {
        let holiday = AgendaDay(day: day(11), allDay: [event("Holiday", day(11), day(12), allDay: true)], timed: [])
        let days = [agendaDay(8, events: 0), agendaDay(9, events: 0), agendaDay(10, events: 2), holiday]

        #expect(Agenda.shown(days, keeping: day(8)).map(\.day) == [day(8), day(10), day(11)])
        #expect(Agenda.shown(days).map(\.day) == [day(10), day(11)])
    }
}

struct CalendarLegendTests {
    private func owned(_ title: String, by calendar: String, _ start: Date, _ end: Date, color: EventColor = blue) -> CalendarEvent {
        CalendarEvent(id: title, title: title, start: start, end: end, isAllDay: false, calendarID: calendar, calendarTitle: calendar, color: color)
    }

    private let week = DateInterval(start: day(7), end: day(14))

    @Test func namesEachCalendarOnThePageOnceInAlphabeticalOrder() {
        let red = EventColor(red: 0.9, green: 0.2, blue: 0.2)
        let entries = CalendarLegend.entries([
            owned("Swimming", by: "Mila", day(8, 16), day(8, 17), color: red),
            owned("Dentist", by: "Dad", day(9, 10), day(9, 11)),
            owned("Football", by: "Mila", day(10, 18), day(10, 19), color: red),
        ], in: week)

        #expect(entries == [
            CalendarLegend.Entry(title: "Dad", color: blue),
            CalendarLegend.Entry(title: "Mila", color: red),
        ])
    }

    @Test func leavesOutEventsOffThePageAndCalendarsWithoutAName() {
        let entries = CalendarLegend.entries([
            owned("Last week", by: "Mum", day(1, 9), day(1, 10)),
            owned("Next week", by: "Mum", day(14, 9), day(14, 10)),
            owned("Untitled", by: "", day(9, 9), day(9, 10)),
        ], in: week)

        #expect(entries.isEmpty)
    }
}

/// Overlapping events that would be too narrow to read stack instead (#86).
struct WeekStackTests {
    private let monday8 = day(8)

    private func weekDay(_ events: [CalendarEvent]) -> WeekDay {
        WeekLayout.make(events, start: day(8), days: 1, now: day(8, 7), calendar: monday).days[0]
    }

    private var evening: [CalendarEvent] {
        [
            event("Football", day(8, 18), day(8, 19)),
            event("Parent meeting", day(8, 18, 30), day(8, 19, 30)),
            event("Choir", day(8, 18, 45), day(8, 20, 15)),
        ]
    }

    /// Titles per item: a block is one name, a stack several.
    private func titles(_ items: [WeekItem]) -> [[String]] {
        items.map { item in
            switch item {
            case .block(let block): [block.event.title]
            case .stack(let stack): stack.blocks.map(\.event.title)
            }
        }
    }

    @Test func keepsOverlapsSideBySideWhileEachIsWideEnough() {
        let items = weekDay(evening).items(width: 300, minimumBlockWidth: 72)

        #expect(titles(items) == [["Football"], ["Parent meeting"], ["Choir"]])
        #expect(items.allSatisfy { if case .block = $0 { true } else { false } })
    }

    @Test func stacksAGroupWhoseColumnsWouldBeTooNarrow() {
        let items = weekDay(evening + [event("Dentist", day(8, 9), day(8, 10))]).items(width: 120, minimumBlockWidth: 72)

        #expect(titles(items) == [["Dentist"], ["Football", "Parent meeting", "Choir"]])
        guard case .stack(let stack) = items[1] else { return }
        #expect(stack.start == day(8, 18))
        #expect(stack.end == day(8, 20, 15))
    }

    @Test func decidesEachGroupOnItsOwn() {
        let items = weekDay(evening + [
            event("Team call", day(8, 9), day(8, 10)),
            event("Physio", day(8, 9, 30), day(8, 10, 15)),
        ]).items(width: 160, minimumBlockWidth: 72)

        // Two columns of 80 fit; three of 53 don't.
        #expect(titles(items) == [["Team call"], ["Physio"], ["Football", "Parent meeting", "Choir"]])
    }

    @Test func neverStacksAnEventOnItsOwn() {
        let items = weekDay([event("Dentist", day(8, 9), day(8, 10))]).items(width: 40, minimumBlockWidth: 72)

        #expect(titles(items) == [["Dentist"]])
        #expect(items.allSatisfy { if case .block = $0 { true } else { false } })
    }

    @Test func aStackIsOverOnlyWhenAllItsEventsAre() {
        let layout = WeekLayout.make(evening, start: day(8), days: 1, now: day(8, 19, 45), calendar: monday)
        guard case .stack(let stack) = layout.days[0].items(width: 100).first else {
            Issue.record("no stack")
            return
        }
        #expect(!stack.isOver)
        #expect(stack.blocks.map(\.isOver) == [true, true, false])
    }

    private var five: WeekStack {
        let events = (0..<5).map { event("Event \($0)", day(8, 17, $0), day(8, 19)) }
        guard case .stack(let stack) = weekDay(events).items(width: 100).first else {
            fatalError("no stack")
        }
        return stack
    }

    @Test func listsEveryEventWhenTheyAllFit() {
        let rows = five.rows(fitting: 5)

        #expect(rows.blocks.count == 5)
        #expect(rows.more == 0)
    }

    @Test func givesUpTheLastRowToCountTheRest() {
        let rows = five.rows(fitting: 3)

        #expect(rows.blocks.map(\.event.title) == ["Event 0", "Event 1"])
        #expect(rows.more == 3)
    }

    @Test func keepsTheFirstTitleInASingleRow() {
        // Not even one row's height: the title still shows, with the count.
        for fitting in [0, 1] {
            let rows = five.rows(fitting: fitting)

            #expect(rows.blocks.map(\.event.title) == ["Event 0"])
            #expect(rows.more == 4)
        }
    }
}
