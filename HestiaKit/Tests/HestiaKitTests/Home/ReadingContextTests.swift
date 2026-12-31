import Foundation
import Testing
@testable import HestiaKit

private func zoned(_ zone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private let gmt = zoned()

private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in calendar: Calendar = gmt) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private let anna = FamilyMember(name: "Anna", color: 0, picture: .default)
private let ben = FamilyMember(name: "Ben", color: 1, picture: .default)
private let home = Family(members: [anna, ben])

/// Anna goes to school; Ben doesn't.
private func atSchool(isOn: Bool = true) -> Family {
    var timetable = SchoolTimetable(referenceWeek: CountdownDay(year: 2026, month: 9, day: 7))
    timetable.isOn = isOn
    timetable[.first] = [SchoolPeriod(
        start: TimeOfDay(hour: 9, minute: 0), end: TimeOfDay(hour: 9, minute: 40), subjects: ["Chess", "", "", "", ""]
    )]
    var family = home
    family.setTimetable(timetable, for: anna.id)
    return family
}

struct ReadingContextTests {
    private let now = at(2026, 12, 22, 14, 35)

    @Test func startsWithEveryoneAndToday() {
        let reading = ReadingContext()

        #expect(reading.member == nil)
        #expect(reading.isToday(now: now, calendar: gmt))
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 22))
    }

    @Test func stepsOneDayEachWay() {
        var reading = ReadingContext()

        reading.step(1, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 23))
        #expect(!reading.isToday(now: now, calendar: gmt))

        reading.step(-1, now: now, calendar: gmt)
        reading.step(-1, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 21))
    }

    @Test func crossesMonthsAndYears() {
        var reading = ReadingContext()
        for _ in 0..<10 { reading.step(1, now: now, calendar: gmt) }
        #expect(reading.day(now: now, calendar: gmt) == at(2027, 1, 1))

        for _ in 0..<32 { reading.step(-1, now: now, calendar: gmt) }
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 11, 30))
    }

    @Test func stepsByTheCalendarViewShown() {
        var reading = ReadingContext()
        reading.step(1, by: .week, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 29))
        reading.step(-1, by: .threeDays, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 26))
        reading.step(1, by: .month, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2027, 1, 26))
    }

    /// A shorter month shows its last day, but the way back finds the 31st.
    @Test(arguments: [(at(2026, 1, 31), 1, at(2026, 2, 28)), (at(2026, 12, 31), -1, at(2026, 11, 30))])
    func monthsForwardAndBackReturnToToday(today: Date, step: Int, shorter: Date) {
        var reading = ReadingContext()

        reading.step(step, by: .month, now: today, calendar: gmt)
        #expect(reading.day(now: today, calendar: gmt) == shorter)
        reading.step(-step, by: .month, now: today, calendar: gmt)
        #expect(reading == ReadingContext())
    }

    @Test(.tags(.good)) func aPickedDayKeepsItsPlaceInTheMonth() {
        var reading = ReadingContext()
        reading.show(at(2027, 1, 31), now: now, calendar: gmt)

        reading.step(1, by: .month, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2027, 2, 28))
        reading.step(1, by: .month, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2027, 3, 31))
        reading.step(-2, by: .month, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2027, 1, 31))
    }

    /// Any other move picks a day of its own: the 31st is forgotten.
    @Test func anotherMoveForgetsTheMonthsDay() {
        var reading = ReadingContext()
        reading.show(at(2027, 1, 31), now: now, calendar: gmt)
        reading.step(1, by: .month, now: now, calendar: gmt)

        reading.step(-1, now: now, calendar: gmt)
        reading.step(1, by: .month, now: now, calendar: gmt)
        #expect(reading.day(now: now, calendar: gmt) == at(2027, 3, 27))
    }

    /// Landing on today follows the clock, so nothing is kept for later.
    @Test func landingOnTodayForgetsTheMonthsDay() {
        let today = at(2027, 2, 28)
        var reading = ReadingContext()
        reading.show(at(2027, 1, 31), now: today, calendar: gmt)
        reading.step(1, by: .month, now: today, calendar: gmt)
        #expect(reading == ReadingContext())
    }

    /// Clocks go forward on 29 March 2026 and back on 25 October in Belgrade.
    @Test(arguments: [(3, 28), (10, 24)])
    func aDayWithAClockChangeIsOneStep(month: Int, day: Int) {
        let belgrade = zoned("Europe/Belgrade")
        let now = at(2026, month, day, 23, 30, in: belgrade)
        var reading = ReadingContext()

        reading.step(1, now: now, calendar: belgrade)
        #expect(reading.day(now: now, calendar: belgrade) == at(2026, month, day + 1, in: belgrade))
        reading.step(1, now: now, calendar: belgrade)
        #expect(reading.day(now: now, calendar: belgrade) == at(2026, month, day + 2, in: belgrade))
        reading.step(-2, now: now, calendar: belgrade)
        #expect(reading.isToday(now: now, calendar: belgrade))
    }

    /// Stepping back onto today follows the clock again, past midnight too.
    @Test func todayFollowsTheClockPastMidnight() {
        var reading = ReadingContext()
        reading.step(1, now: now, calendar: gmt)
        reading.step(-1, now: now, calendar: gmt)

        let after = at(2026, 12, 23, 0, 1)
        #expect(reading.isToday(now: after, calendar: gmt))
        #expect(reading.day(now: after, calendar: gmt) == at(2026, 12, 23))
    }

    /// The day picked stays the one on screen; it becomes today on its own.
    @Test func thePickedDayStaysPutPastMidnight() {
        var reading = ReadingContext()
        reading.step(1, now: now, calendar: gmt)

        let after = at(2026, 12, 23, 0, 1)
        #expect(reading.day(now: after, calendar: gmt) == at(2026, 12, 23))
        #expect(reading.isToday(now: after, calendar: gmt))

        reading.step(1, now: after, calendar: gmt)
        #expect(reading.day(now: after, calendar: gmt) == at(2026, 12, 24))
    }

    @Test func returnsToTodayAndKeepsThePerson() {
        var reading = ReadingContext()
        reading.tap(anna.id, in: home)
        reading.step(3, now: now, calendar: gmt)

        reading.returnToToday()

        #expect(reading.isToday(now: now, calendar: gmt))
        #expect(reading.member == anna.id)
    }

    @Test func anotherPersonKeepsTheDay() {
        var reading = ReadingContext()
        reading.step(-1, now: now, calendar: gmt)
        reading.tap(anna.id, in: home)
        reading.tap(ben.id, in: home)

        #expect(reading.member == ben.id)
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 21))

        reading.tap(nil, in: home)
        #expect(reading.member == nil)
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 21))
    }

    @Test func aSecondTapOnAPersonShowsEveryone() {
        var reading = ReadingContext()
        reading.tap(anna.id, in: home)
        reading.tap(anna.id, in: home)
        #expect(reading.member == nil)
    }

    @Test(arguments: [DisplayState.glance, .ambient, .night])
    func leavingActiveReturnsToEveryoneAndToday(state: DisplayState) {
        var reading = ReadingContext()
        reading.tap(anna.id, in: home)
        reading.step(1, now: now, calendar: gmt)

        reading.displayChanged(to: .active)
        #expect(reading.member == anna.id)

        reading.displayChanged(to: state)
        #expect(reading == ReadingContext())
    }

    @Test func aMemberRemovedInSettingsIsNoLongerPicked() {
        var reading = ReadingContext()
        reading.tap(anna.id, in: home)
        reading.step(1, now: now, calendar: gmt)

        reading.familyChanged(to: Family(members: [ben, anna]))
        #expect(reading.member == anna.id)

        reading.familyChanged(to: Family(members: [ben]))
        #expect(reading.member == nil)
        #expect(reading.day(now: now, calendar: gmt) == at(2026, 12, 23))
    }
}

struct RelativeDayTests {
    @Test(arguments: [
        (at(2026, 12, 31), RelativeDay.yesterday), (at(2027, 1, 1), .today), (at(2027, 1, 2), .tomorrow),
        (at(2026, 12, 30), .other), (at(2027, 1, 3), .other),
    ])
    func namesTheDaysNextToTodayAcrossAYear(day: Date, relative: RelativeDay) {
        #expect(RelativeDay(day, now: at(2027, 1, 1, 0, 5), calendar: gmt) == relative)
    }
}

/// The school week over Home's day (#109).
struct SchoolWeekReadingTests {
    private let friday = at(2026, 9, 11, 14, 35)

    @Test func theArrowsMoveAWeekAndKeepTheWeekday() {
        var reading = ReadingContext()
        reading.openSchoolWeek(in: atSchool())

        reading.stepHome(1, now: friday, calendar: gmt)
        #expect(reading.showsSchoolWeek)
        #expect(reading.day(now: friday, calendar: gmt) == at(2026, 9, 18))
        reading.stepHome(-2, now: friday, calendar: gmt)
        #expect(reading.day(now: friday, calendar: gmt) == at(2026, 9, 4))

        reading.closeSchoolWeek()
        reading.stepHome(1, now: friday, calendar: gmt)
        #expect(reading.day(now: friday, calendar: gmt) == at(2026, 9, 5))
    }

    @Test func aWeekdayTodayAndTheEndOfActiveCloseIt() {
        var week = ReadingContext()
        week.openSchoolWeek(in: atSchool())

        var reading = week
        reading.open(CountdownDay(year: 2026, month: 9, day: 14), now: friday, calendar: gmt)
        #expect(!reading.showsSchoolWeek)
        #expect(reading.day(now: friday, calendar: gmt) == at(2026, 9, 14))

        reading = week
        reading.returnToToday()
        #expect(reading == ReadingContext())

        reading = week
        reading.displayChanged(to: .active)
        #expect(reading.showsSchoolWeek)
        reading.displayChanged(to: .glance)
        #expect(reading == ReadingContext())
    }

    private func openWeek(of member: UUID? = nil) -> ReadingContext {
        var reading = ReadingContext()
        if member != nil { reading.tap(member, in: atSchool()) }
        reading.openSchoolWeek(in: atSchool())
        return reading
    }

    /// Whoever is picked, on Home or on the Calendar.
    @Test func someoneWithoutATimetableClosesItForGood() {
        var reading = openWeek()
        reading.tap(anna.id, in: atSchool())
        #expect(reading.showsSchoolWeek)

        reading.tap(ben.id, in: atSchool())
        #expect(!reading.showsSchoolWeek)
        reading.stepHome(1, now: friday, calendar: gmt)
        #expect(reading.day(now: friday, calendar: gmt) == at(2026, 9, 12))

        reading.tap(nil, in: atSchool())
        #expect(!reading.showsSchoolWeek)
    }

    @Test func aTimetableTurnedOffOrRemovedClosesItForGood() {
        for changed in [atSchool(isOn: false), home, Family(members: [ben])] {
            var reading = openWeek(of: anna.id)
            reading.familyChanged(to: atSchool())
            #expect(reading.showsSchoolWeek)

            reading.familyChanged(to: changed)
            #expect(!reading.showsSchoolWeek)
            reading.familyChanged(to: atSchool())
            #expect(!reading.showsSchoolWeek)
        }
    }

    @Test func itNeverOpensWithoutATimetable() {
        var reading = ReadingContext()
        reading.openSchoolWeek(in: home)
        #expect(reading == ReadingContext())

        reading.tap(ben.id, in: atSchool())
        reading.openSchoolWeek(in: atSchool())
        #expect(!reading.showsSchoolWeek)
    }
}

/// The chores card says it is this week's when the day read is in another (#110).
struct SameWeekTests {
    private func day(_ month: Int, _ day: Int, year: Int = 2026) -> CountdownDay {
        CountdownDay(year: year, month: month, day: day)
    }

    @Test func aWeekRunsFromMondayToSunday() {
        let friday = day(9, 11)
        #expect(friday.isSameWeek(as: day(9, 7)))
        #expect(friday.isSameWeek(as: day(9, 13)))
        #expect(!friday.isSameWeek(as: day(9, 14)))
        #expect(!friday.isSameWeek(as: day(9, 6)))
    }

    @Test func aWeekCrossesTheYear() {
        #expect(day(12, 31).isSameWeek(as: day(1, 1, year: 2027)))
        #expect(!day(1, 4, year: 2027).isSameWeek(as: day(1, 1, year: 2027)))
    }
}
