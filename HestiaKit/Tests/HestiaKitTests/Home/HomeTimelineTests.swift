import Foundation
import Testing
@testable import HestiaKit

private func zoned(_ zone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private let gmt = zoned()
/// Clocks go forward on 29 March 2026 at 2:00 and back on 25 October at 3:00.
private let belgrade = zoned("Europe/Belgrade")

private func on(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in calendar: Calendar = gmt) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

private func event(_ id: String, _ start: Date, _ end: Date, allDay: Bool = false, calendar: String = "home") -> CalendarEvent {
    CalendarEvent(
        id: id, title: id, start: start, end: end, isAllDay: allDay, calendarID: calendar,
        color: EventColor(red: 0, green: 0, blue: 0)
    )
}

private func timeline(_ events: [CalendarEvent], around day: Date, calendar: Calendar = gmt) -> HomeTimeline {
    HomeTimeline(events, family: Family(), member: nil, theme: .frame, around: day, calendar: calendar) { _, _ in .confirmed }
}

private func day(_ events: [CalendarEvent], _ day: Date, now: Date = on(1, 1), calendar: Calendar = gmt) -> AgendaDay {
    Agenda.days(events, from: day, count: 1, now: now, calendar: calendar)[0]
}

struct TimeAxisTests {
    @Test func placesAnInstantAndFindsItAgain() {
        let axis = TimeAxis(origin: on(12, 22), hourWidth: 30)
        #expect(axis.x(of: on(12, 22, 14, 30)) == 435)
        #expect(axis.x(of: on(12, 21, 23)) == -30)
        #expect(axis.date(at: 435) == on(12, 22, 14, 30))
        #expect(axis.length(of: DateInterval(start: on(12, 22, 9), end: on(12, 22, 9, 40))) == 20)
    }

    /// The forecast, the lanes and the bars share it whatever the page's width.
    @Test func aPageShowsTheSameHoursAtEveryWidth() {
        for width in [924.0, 988, 1158] {
            #expect(abs(TimeAxis.hourWidth(page: width) * TimeAxis.hoursShown - width) < 0.001)
        }
    }
}

struct HomeTimelineTests {
    @Test func holdsTheDaysBesideTheOneRead() {
        let timeline = timeline([], around: on(12, 22, 14))
        #expect(timeline.days.map(\.start) == [on(12, 20), on(12, 21), on(12, 22), on(12, 23), on(12, 24)])
        #expect(timeline.span == DateInterval(start: on(12, 20), end: on(12, 25)))
    }

    @Test func marksEveryOtherHour() {
        #expect(timeline([], around: on(12, 22)).days[2].hours == stride(from: 1, to: 24, by: 2).map { on(12, 22, $0) })
    }

    /// A day the clocks change is an hour shorter or longer, and no hour is
    /// marked twice or where it doesn't exist.
    @Test func clockChangesKeepEveryHourInItsPlace() {
        let spring = timeline([], around: on(3, 29, in: belgrade), calendar: belgrade).days[2]
        #expect(spring.end.timeIntervalSince(spring.start) == 23 * 3600)
        #expect(spring.hours.map { belgrade.component(.hour, from: $0) } == Array(stride(from: 1, to: 24, by: 2)))
        #expect(spring.hours[1].timeIntervalSince(spring.start) == 2 * 3600)

        let autumn = timeline([], around: on(10, 25, in: belgrade), calendar: belgrade).days[2]
        #expect(autumn.end.timeIntervalSince(autumn.start) == 25 * 3600)
        #expect(autumn.hours.map { belgrade.component(.hour, from: $0) } == Array(stride(from: 1, to: 24, by: 2)))
    }

    /// In the hour that comes twice, an event stays in its own half of it.
    @Test func theRepeatedHourKeepsItsEventsApart() {
        let first = on(10, 25, in: belgrade).addingTimeInterval(2.5 * 3600)
        let second = first.addingTimeInterval(3600)
        let bars = timeline(
            [event("a", first, first + 1200), event("b", second, second + 1200)], around: first, calendar: belgrade
        ).bars
        #expect(bars.map(\.start) == [first, second])
        #expect(bars.allSatisfy { $0.rows == 1 })
        #expect(day([bars[1].event], first, calendar: belgrade).timed.count == 1)
    }

    @Test func overlappingEventsShareTheHeightAndOthersKeepIt() {
        let bars = timeline([
            event("long", on(12, 22, 9), on(12, 22, 12)), event("short", on(12, 22, 10), on(12, 22, 10, 30)),
            event("later", on(12, 22, 11), on(12, 22, 13)), event("alone", on(12, 22, 15), on(12, 22, 16)),
        ], around: on(12, 22)).bars
        #expect(bars.map(\.id) == ["long", "short", "later", "alone"])
        #expect(bars.map(\.row) == [0, 1, 1, 0])
        #expect(bars.map(\.rows) == [2, 2, 2, 1])
    }

    /// One bar through midnight, not one a day; all-day events are the agenda's.
    @Test func anOvernightEventIsOneBarAndAllDayOnesHaveNone() {
        let night = event("train", on(12, 22, 22), on(12, 23, 6, 30))
        let bars = timeline([night, event("holiday", on(12, 22), on(12, 24), allDay: true)], around: on(12, 22)).bars
        #expect(bars.map(\.id) == ["train"])
        #expect(bars[0].start == night.start && bars[0].end == night.end)
    }

    @Test func lessonsAreBarsOnEveryDayShown() throws {
        let student = FamilyMember(name: "Anna", color: 0, picture: .default)
        var timetable = SchoolTimetable(referenceWeek: CountdownDay(year: 2026, month: 9, day: 7))
        timetable.isOn = true
        timetable[.first] = [SchoolPeriod(
            start: TimeOfDay(hour: 9, minute: 0), end: TimeOfDay(hour: 9, minute: 40),
            subjects: ["Chess", "Music", "Drama", "Pottery", "Botany"]
        )]
        var family = Family(members: [student])
        family.setTimetable(timetable, for: student.id)
        let bars = HomeTimeline(
            [], family: family, member: student.id, theme: .frame, around: on(9, 10), calendar: gmt
        ) { _, _ in .confirmed }.bars.filter { !$0.isSchoolDay }
        #expect(bars.map(\.event.title) == ["Music", "Drama", "Pottery", "Botany"])
        #expect(Set(bars.map(\.id)).count == 4)
    }

    @Test func aDayNotKnownWholeSaysSo() {
        let timeline = HomeTimeline(
            [], family: Family(), member: nil, theme: .frame, around: on(12, 22), calendar: gmt
        ) { _, day in day.start != on(12, 23) ? .confirmed : .checking }
        #expect(timeline.lanes[0].coverage.map(\.isConfirmed) == [true, true, true, false, true])
    }

    /// Two weeks and more each way: the days beside a week's last are there,
    /// and every day of a week asks for the same.
    @Test func aWeekAsksForTheSameDays() {
        let monday = HomeTimeline.loaded(around: on(12, 21), calendar: gmt)
        #expect(monday == DateInterval(start: on(12, 13), end: on(12, 13).addingTimeInterval(21 * 86_400)))
        #expect(HomeTimeline.loaded(around: on(12, 26, 23), calendar: gmt) == monday)
        #expect(HomeTimeline.loaded(around: on(12, 27), calendar: gmt) != monday)
    }

    @Test func aTapFindsTheBarUnderItOrJustBesideIt() {
        let shown = timeline([
            event("lesson", on(12, 22, 9), on(12, 22, 9, 40)), event("next", on(12, 22, 9, 50), on(12, 22, 10, 30)),
            event("over", on(12, 22, 13), on(12, 22, 15)), event("under", on(12, 22, 13), on(12, 22, 14)),
        ], around: on(12, 22))
        func tap(_ hour: Int, _ minute: Int, height: Double = 0.5) -> String? {
            shown.event(at: on(12, 22, hour, minute), y: height * 28, rowHeight: 28, gap: 2, hourWidth: 33)?.id
        }
        #expect(tap(9, 20) == "lesson")
        #expect(tap(9, 51) == "next")
        // A narrow bar is as easy to hit as a button.
        #expect(tap(8, 50) == "lesson")
        #expect(tap(8, 0) == nil)
        #expect(tap(13, 30, height: 0.1) == "over")
        #expect(tap(13, 30, height: 0.9) == "under")
        #expect(tap(14, 40, height: 0.9) == "over")
    }

    // MARK: Where a day opens

    @Test func todayOpensAtNowAndAnotherDayAtItsFirstEvent() {
        let now = on(12, 22, 14, 35)
        let events = [event("early", on(12, 23, 8), on(12, 23, 9)), event("dentist", on(12, 22, 9), on(12, 22, 10))]
        #expect(HomeTimeline.center(of: day(events, now), moment: nil, now: now, calendar: gmt) == now)
        #expect(HomeTimeline.center(of: day(events, on(12, 23)), moment: nil, now: now, calendar: gmt) == on(12, 23, 8))
        #expect(HomeTimeline.center(of: day(events, on(12, 25)), moment: nil, now: now, calendar: gmt) == on(12, 25, 12))
        #expect(HomeTimeline.center(of: day(events, on(12, 23)), moment: on(12, 23, 17), now: now, calendar: gmt) == on(12, 23, 17))
    }

    /// What began the evening before is centred at the day's own start, so
    /// choosing it doesn't leave the day.
    @Test func anEventFromTheDayBeforeIsCentredAtMidnight() {
        let night = event("train", on(12, 22, 22), on(12, 23, 6, 30))
        #expect(HomeTimeline.start(of: night, on: on(12, 22), calendar: gmt) == on(12, 22, 22))
        #expect(HomeTimeline.start(of: night, on: on(12, 23), calendar: gmt) == on(12, 23))
        // From a day it isn't on, its own start.
        #expect(HomeTimeline.start(of: night, on: on(12, 25), calendar: gmt) == on(12, 22, 22))
    }

    // MARK: Steps without a drag

    @Test func stepsToTheHalfHoursAndThroughMidnight() {
        func step(_ from: Date, _ forward: Bool) -> Date { HomeTimeline.step(from: from, forward: forward, calendar: gmt) }
        #expect(step(on(12, 22, 14, 35), true) == on(12, 22, 15))
        #expect(step(on(12, 22, 14, 35), false) == on(12, 22, 14, 30))
        #expect(step(on(12, 22, 14, 30), false) == on(12, 22, 14))
        #expect(step(on(12, 22, 23, 30), true) == on(12, 23))
        #expect(step(on(12, 23), false) == on(12, 22, 23, 30))
    }

    @Test func stepsThroughAClockChangeWithoutSticking() {
        for (month, date, steps) in [(3, 29, 46), (10, 25, 50)] {
            let start = on(month, date, in: belgrade), end = on(month, date + 1, in: belgrade)
            var time = start
            for _ in 0..<steps { time = HomeTimeline.step(from: time, forward: true, calendar: belgrade) }
            #expect(time == end)
            for _ in 0..<steps { time = HomeTimeline.step(from: time, forward: false, calendar: belgrade) }
            #expect(time == start)
        }
    }
}

struct HomeFocusTests {
    private let plans = [
        event("dentist", on(12, 22, 9), on(12, 22, 10)), event("work", on(12, 22, 11), on(12, 22, 17)),
        event("call", on(12, 22, 13), on(12, 22, 14)), event("swim", on(12, 22, 18), on(12, 22, 19)),
    ]

    private func focus(_ hour: Int, _ minute: Int = 0, selected: String? = nil) -> HomeFocus {
        HomeFocus(at: on(12, 22, hour, minute), in: day(plans, on(12, 22)), selected: selected)
    }

    @Test func isTheEventOnOrTheNextOneInAGap() {
        #expect(focus(8) == HomeFocus(row: "dentist", place: .next))
        #expect(focus(9) == HomeFocus(row: "dentist", place: .on))
        #expect(focus(9, 59) == HomeFocus(row: "dentist", place: .on))
        #expect(focus(10) == HomeFocus(row: "work", place: .next))
        #expect(focus(19) == HomeFocus(row: nil, place: .after))
    }

    /// The latest to begin leads; the long one it falls in stays marked.
    @Test func concurrentEventsAreAllMarked() {
        #expect(focus(13, 30) == HomeFocus(row: "call", place: .on, alongside: ["work"]))
        #expect(focus(14) == HomeFocus(row: "work", place: .on))
    }

    @Test func aChosenEventLeadsWhileItIsOn() {
        #expect(focus(13, 30, selected: "work") == HomeFocus(row: "work", place: .on, alongside: ["call"]))
        #expect(focus(10, 30, selected: "dentist").row == "work")
        #expect(focus(9, selected: "gone").row == "dentist")
    }

    /// Following the clock, the event that names how long is left leads, and
    /// what else is on is alongside it.
    @Test func liveTheOthersOnNowAreAlongside() {
        func live(_ hour: Int, _ minute: Int = 0) -> Set<String> {
            let now = on(12, 22, hour, minute)
            return HomeFocus.alongsideNow(Agenda.days(plans, from: now, count: 2, now: now, calendar: gmt), now: now)
        }
        #expect(live(13, 30) == ["call"])
        #expect(live(11, 30).isEmpty)
        #expect(live(10, 30).isEmpty)
        #expect(live(20).isEmpty)
    }

    @Test func anEventWithNoLengthCanBeChosen() {
        let bell = event("bell", on(12, 22, 12), on(12, 22, 12))
        let focus = HomeFocus(at: bell.start, in: day([bell], on(12, 22)), selected: "bell")
        #expect(focus == HomeFocus(row: "bell", place: .on))
    }

    @Test func overnightAndEmptyDays() {
        let night = event("train", on(12, 22, 22), on(12, 23, 6, 30))
        let morning = day([night, event("swim", on(12, 23, 9), on(12, 23, 10))], on(12, 23))
        #expect(HomeFocus(at: on(12, 23, 3), in: morning, selected: nil) == HomeFocus(row: "train", place: .on))
        #expect(HomeFocus(at: on(12, 23, 7), in: morning, selected: nil) == HomeFocus(row: "swim", place: .next))

        let free = day([event("holiday", on(12, 24), on(12, 25), allDay: true)], on(12, 24))
        #expect(HomeFocus(at: on(12, 24, 12), in: free, selected: nil) == HomeFocus(row: nil, place: .empty))
    }
}

/// The scale moves the day that everything else on the page reads (#112).
struct ReadingMomentTests {
    private let now = on(12, 22, 14, 35)

    @Test func startsLive() {
        #expect(ReadingContext().isLive(now: now, calendar: gmt))
        #expect(ReadingContext().moment == nil)
    }

    @Test func movingTheScaleReadsThatInstantsDay() {
        var reading = ReadingContext()
        reading.scrub(to: on(12, 22, 9), calendar: gmt)
        #expect(!reading.isLive(now: now, calendar: gmt))
        #expect(reading.isToday(now: now, calendar: gmt))
        #expect(reading.moment == on(12, 22, 9))

        reading.scrub(to: on(12, 21, 23, 59), calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == on(12, 21))
        reading.scrub(to: on(12, 23), calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == on(12, 23))
    }

    /// Held still past midnight, the scale stays where it was.
    @Test func theClockDoesNotMoveABrowsedInstant() {
        var reading = ReadingContext()
        reading.scrub(to: on(12, 22, 23), calendar: gmt)
        let later = on(12, 23, 0, 5)
        #expect(reading.moment == on(12, 22, 23))
        #expect(reading.day(now: later, calendar: gmt) == on(12, 22))
        #expect(!reading.isToday(now: later, calendar: gmt))
    }

    @Test func aChosenEventIsLetGoOnceTheScaleMoves() {
        var reading = ReadingContext()
        reading.select("swim", at: on(12, 23, 18), calendar: gmt)
        #expect(reading.selected == "swim" && reading.moment == on(12, 23, 18))
        reading.scrub(to: on(12, 23, 18, 5), calendar: gmt)
        #expect(reading.selected == nil)
    }

    /// Now, an arrow, a page of the Calendar and a school card each pick a day
    /// of their own; a person keeps the instant.
    @Test func onlyAnotherDayPickedLetsGoOfTheInstant() {
        var scrubbed = ReadingContext()
        scrubbed.select("swim", at: on(12, 23, 18), calendar: gmt)

        var reading = scrubbed
        reading.tap(UUID(), in: Family())
        #expect(reading.moment == scrubbed.moment && reading.selected == "swim")

        for change in [
            { (reading: inout ReadingContext) in reading.returnToToday() },
            { $0.step(1, now: self.now, calendar: gmt) },
            { $0.show(on(12, 23), now: self.now, calendar: gmt) },
            { $0.open(CountdownDay(year: 2026, month: 12, day: 28), now: self.now, calendar: gmt) },
        ] {
            reading = scrubbed
            change(&reading)
            #expect(reading.moment == nil && reading.selected == nil)
        }
    }

    @Test func anArrowStepsFromTheScalesDay() {
        var reading = ReadingContext()
        reading.scrub(to: on(12, 24, 9), calendar: gmt)
        reading.step(-1, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == on(12, 23))
        reading.step(-1, now: now, calendar: gmt)
        #expect(reading == ReadingContext())
    }

    @Test func theEndOfActiveIsLiveAgain() {
        var reading = ReadingContext()
        reading.scrub(to: on(12, 22, 9), calendar: gmt)
        reading.displayChanged(to: .glance)
        #expect(reading == ReadingContext())
    }

    @Test func everyInstantOfAClockChangeIsOnItsOwnDay() {
        for (month, date) in [(3, 29), (10, 25)] {
            let start = on(month, date, in: belgrade), end = on(month, date + 1, in: belgrade)
            var time = start
            while time < end {
                var reading = ReadingContext()
                reading.scrub(to: time, calendar: belgrade)
                #expect(reading.day(now: now, calendar: belgrade) == start)
                time += 900
            }
        }
    }
}

/// The strip draws each day from its own span, so a bar over a midnight has
/// one height whichever span it is drawn from (#118).
@Test func aLongEventKeepsItsRowInEverySpan() {
    let events = [
        event("trip", on(12, 14, 10), on(12, 18, 18)),
        event("dentist", on(12, 14, 12), on(12, 14, 13)),
    ]
    func rows(around day: Date) -> [Int] {
        HomeTimeline(
            events, family: Family(), member: nil, theme: .frame, around: day, calendar: gmt, margin: 0
        ) { _, _ in .confirmed }.bars.filter { $0.id == "trip" }.map(\.rows)
    }
    #expect(rows(around: on(12, 15)) == [2])
    #expect(rows(around: on(12, 17)) == [2])
}

/// Calendar data is from outside: one absurdly long event mustn't have months
/// of school days laid out for every day drawn.
@Test func theSchoolDaysReachOnlySoFarPastTheDaysDrawn() {
    let span = DateInterval(start: on(12, 14), end: on(12, 15))
    let endless = event("endless", on(1, 1), on(12, 31))
    let reach = HomeTimeline.reach(of: span, over: [endless])
    #expect(HomeTimeline.schoolReach(reach, near: span, calendar: gmt) == DateInterval(start: on(11, 30), end: on(12, 29)))
}

/// Bounding the school days must not bound what shares the rows.
@Test func aVeryLongEventHasTheSameRowsOnEveryDay() {
    let events = [event("long", on(11, 1), on(12, 20)), event("short", on(11, 30, 10), on(11, 30, 11))]
    func rows(around day: Date) -> [Int] {
        HomeTimeline(
            events, family: Family(), member: nil, theme: .frame, around: day, calendar: gmt, margin: 0
        ) { _, _ in .confirmed }.bars.filter { $0.id == "long" }.map(\.rows)
    }
    #expect(rows(around: on(11, 10)) == [2])
    #expect(rows(around: on(11, 25)) == [2])
}
