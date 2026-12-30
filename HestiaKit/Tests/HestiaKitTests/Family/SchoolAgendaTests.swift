import Foundation
import Testing
@testable import HestiaKit

// Everything here is made up: no real school, subjects or bell times.

private func zoned(_ zone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private let zulu = zoned()

/// A time in September 2026; the 7th is a Monday.
private func moment(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, in calendar: Calendar = zulu) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
}

private func september(_ day: Int) -> CountdownDay { CountdownDay(year: 2026, month: 9, day: day) }

private func period(_ start: (Int, Int), _ end: (Int, Int), _ subjects: [String]) -> SchoolPeriod {
    SchoolPeriod(
        start: TimeOfDay(hour: start.0, minute: start.1), end: TimeOfDay(hour: end.0, minute: end.1), subjects: subjects
    )
}

/// First shift: a double lesson on Monday, no first lesson on Tuesday, a free
/// Thursday, and a Friday.
private let first = [
    period((9, 0), (9, 40), ["Pottery", "", "Botany", "", "Drama"]),
    period((9, 50), (10, 30), ["Pottery", "Chess", "Chess", "", "Botany"]),
    period((11, 0), (11, 40), ["Botany", "Drama", "", "", "Pottery"]),
]

/// Second shift: Monday's order differs.
private let second = [
    period((13, 0), (13, 40), ["Botany", "Chess", "Botany", "", "Pottery"]),
    period((13, 45), (14, 25), ["Pottery", "Drama", "Chess", "", "Drama"]),
]

private let timetable = SchoolTimetable(first: first, second: second, referenceWeek: september(7))

/// Mila is a student, with a calendar; Leo is one without; Dad isn't.
private let mila = FamilyMember(name: "Mila", color: 2, picture: .default, calendars: ["mila"])
private let leo = FamilyMember(name: "Leo", color: 3, picture: .default)
private let dad = FamilyMember(name: "Dad", color: 0, picture: .default, calendars: ["dad"])

private func family(_ timetables: [(FamilyMember, SchoolTimetable)] = [(mila, timetable)]) -> Family {
    var family = Family(members: [dad, mila, leo], sharedCalendars: ["home"])
    for (member, timetable) in timetables { family.setTimetable(timetable, for: member.id) }
    return family
}

private func event(_ title: String, _ start: Date, _ end: Date, _ owner: String = "mila", allDay: Bool = false) -> CalendarEvent {
    CalendarEvent(
        id: title, title: title, start: start, end: end, isAllDay: allDay, calendarID: owner,
        color: EventColor(red: 0, green: 0, blue: 0)
    )
}

/// What Home lists, as text: "09:00 Pottery".
private func rows(_ day: AgendaDay, in calendar: Calendar = zulu) -> [String] {
    day.timed.map { entry in
        let time = calendar.dateComponents([.hour, .minute], from: entry.event.start)
        return String(format: "%02d:%02d %@", time.hour!, time.minute!, entry.event.title)
    }
}

private func home(
    _ events: [CalendarEvent] = [], of family: Family = family(), for member: UUID? = nil,
    browsed: Date? = nil, now: Date, calendar: Calendar = zulu
) -> [AgendaDay] {
    HomeLayout.days(
        events, family: family, member: member, browsed: browsed, now: now, calendar: calendar
    )
}

struct SchoolAgendaTests {
    @Test func lessonsAndAppointmentsAreOneDayInTimeOrder() {
        let events = [
            event("Dentist", moment(7, 9, 20), moment(7, 10)),
            event("Bake sale", moment(7), moment(8), allDay: true),
            event("Swimming", moment(7, 16), moment(7, 17)),
            event("Work", moment(7, 8), moment(7, 17), "dad"),
        ]
        let day = home(events, for: mila.id, now: moment(7, 7))[0]

        #expect(day.allDay.map(\.title) == ["Bake sale"])
        // The dentist overlaps the first lesson; both stay.
        #expect(rows(day) == ["09:00 Pottery", "09:20 Dentist", "09:50 Pottery", "11:00 Botany", "16:00 Swimming"])
        // The appointment is as the calendar gave it.
        #expect(day.timed[1].event == events[0])
        #expect(day.timed[0].event.end == moment(7, 9, 40))
    }

    @Test func repeatedSubjectsKeepTheirOwnLastingIdentity() {
        let days = [moment(7, 7), moment(7, 10)].map { home(now: $0)[0].timed.map(\.id) }
        #expect(Set(days[0]).count == 3)
        #expect(days[0] == days[1])
        // The same lesson two weeks on is another one.
        let later = home(browsed: moment(21), now: moment(7, 7))[0]
        #expect(rows(later) == ["09:00 Pottery", "09:50 Pottery", "11:00 Botany"])
        #expect(Set(later.timed.map(\.id)).isDisjoint(with: days[0]))
        // And another student's are theirs.
        let both = home(of: family([(mila, timetable), (leo, timetable)]), now: moment(7, 7))[0]
        #expect(Set(both.timed.map(\.id)).count == 6)
    }

    @Test func aLessonSaysWhoseAndWhichItIs() throws {
        let family = family()
        // Tuesday starts with the second lesson.
        let lesson = try #require(home(of: family, now: moment(8, 7))[0].timed.first?.event)
        #expect(lesson.school == SchoolMark(student: mila.id, part: .lesson(number: 2)))
        #expect(family.whose(lesson) == .named("Mila"))
        #expect(lesson.color == CalendarPalette.colors[mila.color])
    }

    @Test func aPersonSeesTheirOwnLessonsOnly() {
        let both = family([(mila, timetable), (leo, timetable)])
        #expect(rows(home(of: both, for: leo.id, now: moment(7, 7))[0]) == ["09:00 Pottery", "09:50 Pottery", "11:00 Botany"])
        #expect(home(of: both, for: dad.id, now: moment(7, 7)).allSatisfy { $0.timed.isEmpty })
    }

    @Test func todayDropsWhatIsOverAndADayGoneByKeepsIt() {
        let today = home(for: mila.id, now: moment(8, 11, 10))
        #expect(rows(HomeLayout.listed(today, now: moment(8, 11, 10), calendar: zulu)[0]) == ["11:00 Drama"])
        #expect(HomeLayout.today(today)?.title == "Drama")

        // Mila's page is a child's, which drops what is over; Home's day isn't.
        let yesterday = home(for: mila.id, browsed: moment(7), now: moment(8, 11, 10))
        #expect(yesterday.count == 1)
        #expect(rows(HomeLayout.listed(yesterday, now: moment(8, 11, 10), calendar: zulu)[0])
            == ["09:00 Pottery", "09:50 Pottery", "11:00 Botany"])
    }

    /// Frame lists the day in the date row and no other (#118).
    @Test func framesListIsTodayAloneWhateverComesAfter() {
        let tomorrow = event("Dentist", moment(8, 10, 15), moment(8, 11))
        let days = home([tomorrow], now: moment(7, 7))
        #expect(days.map(\.day) == [moment(7)])
        #expect(!days[0].timed.contains { $0.event.title == "Dentist" })
    }

    @Test func aTurnedOffTimetableHasNoLessons() {
        var off = timetable
        off.isOn = false
        #expect(home(of: family([(mila, off)]), now: moment(7, 7)).allSatisfy { $0.timed.isEmpty })
    }

    @Test func lessonsKeepTheirWallTimesAcrossAClockChange() {
        // Belgrade's summer time ends on Sunday 25 October 2026.
        let belgrade = zoned("Europe/Belgrade")
        for day in [CountdownDay(year: 2026, month: 10, day: 23), CountdownDay(year: 2026, month: 10, day: 26)] {
            let date = day.date(in: belgrade)!
            let lessons = home(browsed: date, now: moment(7, 7), calendar: belgrade)[0]
            let shift = timetable.shift(on: day)
            #expect(rows(lessons, in: belgrade).first?.hasPrefix(shift == .first ? "09:00" : "13:00") == true)
        }
    }

    @Test func aPersonPageHasTheirLessons() {
        var child = mila
        child.layout = .bigAndSimple
        let family = family()
        func page(_ member: FamilyMember) -> [AgendaDay] {
            PersonAgenda.days([], member: member, family: family, school: true, now: moment(8, 11, 10), calendar: zulu)
        }
        // A child's drops what is over, a standard one doesn't.
        #expect(page(child).map { rows($0) } == [["11:00 Drama"], ["09:00 Botany", "09:50 Chess"]])
        #expect(page(mila)[0].timed.count == 2)
        #expect(page(dad).allSatisfy { $0.timed.isEmpty })
    }
}

struct SchoolCoverageTests {
    private func coverage(_ calendars: ScheduleCoverage, _ member: UUID?) -> ScheduleCoverage {
        let family = family([(mila, timetable), (leo, timetable)])
        return calendars.joined(with: family.schoolCoverage(for: member))
    }

    @Test func aStudentWithoutACalendarIsKnownByTheTimetable() {
        let none = ScheduleCoverage(parts: [])
        #expect(coverage(none, leo.id).isConfirmed)
        #expect(coverage(none, dad.id).hasNoCalendars)
    }

    @Test func theTimetableNeverVouchesForTheCalendars() {
        #expect(coverage(.off, mila.id).notices == [.off])
        let unread = ScheduleCoverage(parts: [.init(name: "Mila", standing: .missing)])
        #expect(coverage(unread, mila.id).notices == [.unavailable])
        #expect(coverage(.checking, nil).isChecking)
    }
}

struct HomeSchoolTests {
    private func school(
        _ day: Int, of family: Family = family(), for member: UUID? = nil, week: Bool = false
    ) -> HomeSchool {
        HomeSchool(family: family, member: member, day: september(day), showsWeek: week)
    }

    private func subjects(_ student: StudentDay?) -> [String]? { student?.day.lessons.map(\.subject) }

    @Test func aHolidayIsNamedForEveryoneAndHasNoLessons() {
        var off = timetable
        off.holidays = [SchoolHoliday(name: "Autumn", first: september(8), last: september(9))]
        let household = family([(mila, off), (leo, timetable)])
        let shown = school(8, of: household)
        #expect(shown.today.map(\.day.holiday?.name) == ["Autumn", nil])
        #expect(shown.next.map(\.day.day) == [september(11), september(9)])
        #expect(rows(home(of: household, for: mila.id, browsed: moment(8), now: moment(7, 7))[0]) == [])
    }

    @Test func fridayShowsMondaysOtherShift() throws {
        let next = try #require(school(11).next.first)
        #expect(next.member == mila)
        #expect(next.day.day == september(14))
        #expect(next.day.shift == .second)
        #expect(subjects(next) == ["Botany", "Pottery"])
        #expect(next.day.start == TimeOfDay(hour: 13) && next.day.end == TimeOfDay(hour: 14, minute: 25))
        // The weekend says the same.
        #expect(school(12).next == school(11).next && school(13).next == school(11).next)
    }

    @Test func theNextDaySkipsBlankDaysAndIsNeverTheOneShown() {
        #expect(school(9).next.first?.day.day == september(11))
        #expect(school(10).next.first?.day.day == september(11))
        #expect(school(11).next.first?.day.day == september(14))
    }

    @Test func aCorrectedWeekChangesTheNextDay() {
        var corrected = timetable
        corrected.setReference(week: september(14), shift: .first)
        let next = school(11, of: family([(mila, corrected)])).next.first
        #expect(next?.day.shift == .first)
        #expect(subjects(next) == ["Pottery", "Pottery", "Botany"])
    }

    @Test func oneLessonAFortnightIsFoundAndNoneEndsTheSearch() {
        let monday = SchoolTimetable(
            first: [period((9, 0), (9, 40), ["Chess", "", "", "", ""])], referenceWeek: september(7)
        )
        let rare = family([(mila, monday)])
        #expect(school(7, of: rare).next.first?.day.day == september(21))
        #expect(school(8, of: rare).next.first?.day.day == september(21))

        // On, but blank: as if there were none.
        let blank = family([(mila, SchoolTimetable(referenceWeek: september(7)))])
        #expect(school(7, of: blank, week: true) == .empty)
        #expect(!HomeSchool.isAvailable(in: blank, for: nil))
        #expect(HomeSchool.isAvailable(in: rare, for: nil) && !HomeSchool.isAvailable(in: rare, for: dad.id))
    }

    @Test func theDayShownSaysItsShiftAndTimes() {
        #expect(school(8).today.first?.day.start == TimeOfDay(hour: 9, minute: 50))
        #expect(school(8).today.first?.day.end == TimeOfDay(hour: 11, minute: 40))
        // A free day is only worth a line on the student's own view.
        #expect(school(10).today.isEmpty)
        #expect(school(10, for: mila.id).today.first?.day.lessons.isEmpty == true)
        #expect(school(10, for: dad.id) == .empty)
    }

    @Test func theWeekFollowsTheDayAndSwitchesShift() {
        #expect(school(9).weeks.isEmpty)
        let week = school(9, week: true).weeks.first?.week
        #expect(week?.monday == september(7) && week?.shift == .first)
        #expect(week?.periods.map(\.number) == [1, 2, 3])
        #expect(week?.periods.map(\.start.hour) == [9, 9, 11])
        let next = school(16, week: true).weeks.first?.week
        #expect(next?.monday == september(14) && next?.shift == .second)
        #expect(next?.periods.count == 2)
        #expect(school(9, of: family([(mila, timetable), (leo, timetable)]), week: true).weeks.map(\.member) == [mila, leo])
    }
}

@Test func FamilyTimeWalkUsesFirstActualLesson() throws {
    let walk = try #require(family().schoolWalks(on: moment(8), calendar: zulu)[mila.id])
    #expect(walk.start == moment(8, 9, 40))
    #expect(walk.end == moment(8, 11, 40))
    #expect(family().schoolWalks(on: moment(10), calendar: zulu).isEmpty)
}

@Test func FamilyTimeGapsRespectSchoolSharedPlansAndCoverage() throws {
    let plans = [
        event("Work", moment(8, 8), moment(8, 21), "dad"),
        event("Lunch", moment(8, 12), moment(8, 13), "home"),
        event("Trip", moment(8, 12, 30), moment(8, 20, 45))
    ]
    let day = try #require(Agenda.days(plans, now: moment(8), count: 1, calendar: zulu).first)
    func gaps(_ coverage: ScheduleCoverage) -> [DateInterval]? {
        day.gaps(in: family(), selected: [mila.id], minimumMinutes: 30, coverage: coverage,
                 now: moment(8, 8, 30), calendar: zulu)
    }
    #expect(gaps(.confirmed) == [DateInterval(start: moment(8, 8, 30), end: moment(8, 9, 40))])
    #expect(gaps(.checking) == nil)
    #expect(gaps(.init(parts: [.init(name: "Mila", standing: .old(asOf: nil))])) == nil)
}

@Test func FamilyTimeConflictsStayWithOnePerson() throws {
    let plans = [
        event("School visit", moment(8, 10, 40), moment(8, 10, 55)),
        event("Work", moment(8, 10), moment(8, 11), "dad"),
        event("Meeting", moment(8, 10, 30), moment(8, 11), "dad"),
        event("Next", moment(8, 11), moment(8, 12), "dad"),
        event("House", moment(8, 10), moment(8, 12), "home")
    ]
    let day = try #require(Agenda.days(plans, now: moment(8), count: 1, calendar: zulu).first)
    #expect(day.conflicts(in: family(), calendar: zulu) == ["School visit", "Work", "Meeting"])
}

@Test func FamilyTimeIncludesSecondCalendarOwnerBeforeEight() throws {
    var household = family()
    household.members[1].calendars.append("dad")
    let plans = [event("Joint", moment(8, 7), moment(8, 11), "dad")]
    let day = try #require(Agenda.days(plans, now: moment(8), count: 1, calendar: zulu).first)
    let gaps = day.gaps(in: household, selected: [mila.id], minimumMinutes: 30,
                        coverage: .confirmed, now: moment(8, 6, 30), calendar: zulu)
    #expect(gaps == [DateInterval(start: moment(8, 6, 30), end: moment(8, 7)),
                     DateInterval(start: moment(8, 11, 40), end: moment(8, 21))])
    #expect(day.conflicts(in: household, calendar: zulu) == ["Joint"])
}

@Test(arguments: [("mila", false), ("home", true), ("unassigned", true), ("dad", true)])
func FamilyTimeAllDayPlansBlockOnlyTheirOwn(calendarID: String, leavesTime: Bool) throws {
    let trip = event("Trip", moment(8), moment(9), calendarID, allDay: true)
    let day = try #require(Agenda.days([trip], now: moment(8), count: 1, calendar: zulu).first)
    let gaps = try #require(day.gaps(in: family(), selected: [mila.id], minimumMinutes: 30,
                                     coverage: .confirmed, now: moment(8, 8), calendar: zulu))
    #expect(gaps.isEmpty != leavesTime)
}

/// Only an all-day entry is a note for the household; a trip with times is a plan.
@Test func FamilyTimeSharedTripOverMidnightsStillBlocks() throws {
    let trip = event("Trip", moment(7, 10), moment(9, 18), "home")
    let day = try #require(Agenda.days([trip], now: moment(8), count: 1, calendar: zulu).first)
    #expect(day.gaps(in: family(), selected: [mila.id], minimumMinutes: 30,
                     coverage: .confirmed, now: moment(8, 8), calendar: zulu) == [])
}
