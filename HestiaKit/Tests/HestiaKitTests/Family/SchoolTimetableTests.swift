import Foundation
import Testing
@testable import HestiaKit

// Everything here is made up: no real school, subjects or bell times.

private func day(_ year: Int, _ month: Int, _ day: Int) -> CountdownDay {
    CountdownDay(year: year, month: month, day: day)
}

private func time(_ hour: Int, _ minute: Int = 0) -> TimeOfDay {
    TimeOfDay(hour: hour, minute: minute)
}

/// Monday 7 September 2026.
private let anchor = day(2026, 9, 7)

/// First shift: Monday has a double lesson, Tuesday a gap, Wednesday one
/// lesson fewer, Thursday nothing.
private let firstShift = [
    SchoolPeriod(start: time(9), end: time(9, 40), subjects: ["Pottery", "Chess", "Botany", "", "Drama"]),
    SchoolPeriod(start: time(9, 50), end: time(10, 30), subjects: ["Pottery", "", "Chess", "", "Botany"]),
    SchoolPeriod(start: time(11), end: time(11, 40), subjects: ["Botany", "Drama", "", "", "Pottery"]),
]

/// Second shift: Friday's order differs from the first shift's.
private let secondShift = [
    SchoolPeriod(start: time(13), end: time(13, 40), subjects: ["Pottery", "Chess", "Botany", "", "Pottery"]),
    SchoolPeriod(start: time(13, 45), end: time(14, 25), subjects: ["Pottery", "", "Chess", "", "Drama"]),
    SchoolPeriod(start: time(14, 30), end: time(15, 10), subjects: ["Botany", "Drama", "", "", "Botany"]),
]

private func timetable() -> SchoolTimetable {
    SchoolTimetable(first: firstShift, second: secondShift, referenceWeek: anchor, referenceShift: .first)
}

private func subjects(_ day: SchoolDay) -> [String] { day.lessons.map(\.subject) }

struct SchoolDayTests {
    @Test func startsBlank() {
        let blank = SchoolTimetable(referenceWeek: anchor)
        #expect(blank.first.isEmpty && blank.second.isEmpty)
        #expect(blank.week(containing: anchor).days.map(subjects) == [[], [], [], [], []])
        #expect(blank.problems.isEmpty)
    }

    @Test func aWeekKeepsOrderDoubleLessonsGapsAndFreeDays() {
        let week = timetable().week(containing: anchor)

        #expect(week.shift == .first)
        #expect(week.days.map(\.day) == (7...11).map { day(2026, 9, $0) })
        #expect(week.days.map(subjects) == [
            ["Pottery", "Pottery", "Botany"], ["Chess", "Drama"], ["Botany", "Chess"], [], ["Drama", "Botany", "Pottery"],
        ])
        // The gap on Tuesday keeps the bell times of the lessons around it.
        #expect(week.days[1].lessons.map(\.start) == [time(9), time(11)])
        #expect(week.days[1].lessons.map(\.end) == [time(9, 40), time(11, 40)])
        #expect(week.days[1].start == time(9) && week.days[1].end == time(11, 40))
        #expect(week.days[3].start == nil && week.days[3].end == nil)
        // The two halves of a double lesson stay two lessons.
        #expect(Set(week.days[0].lessons.map(\.id)).count == 3)
    }

    @Test func theNextWeekHasTheOtherShiftsTimesAndOrder() {
        let week = timetable().week(containing: day(2026, 9, 14))

        #expect(week.shift == .second)
        #expect(subjects(week.days[4]) == ["Pottery", "Drama", "Botany"])
        #expect(week.days[4].start == time(13) && week.days[4].end == time(15, 10))
        #expect(subjects(week.days[1]) == ["Chess", "Drama"])
    }

    @Test func weekendsHaveNoLessonsAndBelongToTheWeekBefore() {
        for weekend in [day(2026, 9, 12), day(2026, 9, 13)] {
            #expect(timetable().schoolDay(weekend).lessons.isEmpty)
            #expect(timetable().shift(on: weekend) == .first)
            #expect(timetable().week(containing: weekend).monday == anchor)
        }
    }
}

struct SchoolRotationTests {
    @Test func alternatesBeforeAndAfterTheReferenceWeek() {
        let shifts = (-3...3).map { timetable().shift(on: anchor.adding(days: $0 * 7)) }
        #expect(shifts == [.second, .first, .second, .first, .second, .first, .second])
    }

    @Test func theShiftChangesOnMonday() {
        #expect(timetable().shift(on: day(2026, 9, 13)) == .first)
        #expect(timetable().shift(on: day(2026, 9, 14)) == .second)
        #expect(timetable().shift(on: day(2026, 9, 6)) == .second)
    }

    /// 2026 has a week 53 (28 December – 3 January), so week numbers would
    /// give two odd weeks in a row.
    @Test func keepsAlternatingAcrossNewYearAndWeek53() {
        var table = timetable()
        table.referenceWeek = day(2026, 12, 21)
        #expect(table.shift(on: day(2026, 12, 28)) == .second)
        #expect(table.shift(on: day(2027, 1, 1)) == .second)
        #expect(table.shift(on: day(2027, 1, 4)) == .first)

        // And back across it, from January.
        table.referenceWeek = day(2027, 1, 4)
        #expect(table.shift(on: day(2027, 1, 1)) == .second)
        #expect(table.shift(on: day(2026, 12, 28)) == .second)
        #expect(table.shift(on: day(2026, 12, 21)) == .first)
        #expect(table.week(containing: day(2027, 1, 1)).days.map(\.day) == [
            day(2026, 12, 28), day(2026, 12, 29), day(2026, 12, 30), day(2026, 12, 31), day(2027, 1, 1),
        ])
    }

    /// Weeks of 167 and 169 hours, and a zone whose midnight is skipped.
    @Test(arguments: ["Europe/Belgrade", "America/New_York", "America/Santiago", "Pacific/Auckland", "UTC"])
    func alternatesAcrossClockChanges(zone: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 7)))

        for week in -60...60 {
            // Late on that week's Sunday, even when that day has only 23 hours.
            let sunday = try #require(calendar.date(byAdding: DateComponents(day: week * 7 + 6, hour: 22), to: start))
            let shown = timetable().shift(on: CountdownDay(sunday, calendar: calendar))
            #expect(shown == (week.isMultiple(of: 2) ? .first : .second), "\(zone), week \(week)")
        }
    }

    @Test func anyDayOfAWeekSetsItsMondayAsTheReference() {
        var table = timetable()
        table.setReference(week: day(2026, 9, 19), shift: .first)
        #expect(table.referenceWeek == day(2026, 9, 14))
        #expect(table.shift(on: day(2026, 9, 14)) == .first)
        #expect(table.shift(on: anchor) == .second)
    }

    /// Looking for a week whose shift is known must not turn the rotation over.
    @Test func movingTheReferenceWeekKeepsTheRotationUntilTheShiftIsCorrected() {
        var table = timetable()
        table.moveReference(to: day(2026, 9, 16))
        #expect(table.referenceWeek == day(2026, 9, 14))
        #expect(table.referenceShift == .second)
        #expect(table.shift(on: anchor) == .first)

        table.referenceShift = .first
        #expect(table.shift(on: day(2026, 9, 21)) == .second)
        #expect(table.shift(on: anchor) == .second)
    }
}

struct SchoolHolidayTests {
    private func table(_ holidays: SchoolHoliday...) -> SchoolTimetable {
        var table = timetable()
        table.holidays = holidays
        return table
    }

    @Test func aHolidayHasNoLessonsFromItsFirstDayToItsLast() {
        let autumn = SchoolHoliday(name: "Autumn", first: day(2026, 9, 8), last: day(2026, 9, 9))
        let week = table(autumn).week(containing: anchor)
        #expect(week.days.map { $0.lessons.isEmpty } == [false, true, true, true, false])
        // Thursday is only a free day.
        #expect(week.days.map(\.holiday) == [nil, autumn, autumn, nil, nil])
        #expect(week.shift == .first)
    }

    @Test func theNextSchoolDayIsAfterTheHolidaysHoweverLong() {
        let summer = SchoolHoliday(first: day(2026, 9, 8), last: day(2026, 12, 6))
        let more = SchoolHoliday(first: day(2026, 12, 7), last: day(2026, 12, 8))
        let next = table(summer, more).nextSchoolDay(after: anchor)
        #expect(next?.day == day(2026, 12, 9))
        #expect(next?.shift == timetable().shift(on: day(2026, 12, 9)))

        var blank = SchoolTimetable(referenceWeek: anchor)
        blank.holidays = [summer]
        #expect(blank.nextSchoolDay(after: anchor) == nil)
    }

    @Test func theDaysStayInOrderWhileEdited() {
        var table = timetable()
        table.addHoliday(on: anchor)
        #expect(table.holidays.map(\.first) == [anchor] && table.holidays.map(\.last) == [anchor])
        table.holidays[0].first = day(2026, 12, 31)
        #expect(table.holidays[0].last == day(2026, 12, 31))
        table.holidays[0].last = day(2026, 12, 1)
        #expect(table.holidays[0].first == day(2026, 12, 1))
        for _ in 0..<30 { table.addHoliday(on: anchor) }
        #expect(table.holidays.count == SchoolTimetable.maxHolidays)
    }

    @Test func holidaysAreKeptTidyAndInOrder() throws {
        let late = SchoolHoliday(name: " Winter ", first: day(2026, 12, 31), last: day(2027, 1, 10))
        let early = SchoolHoliday(first: day(2026, 11, 11), last: day(2026, 11, 11))
        let valid = try #require(table(late, early).validated())
        #expect(valid.holidays.map(\.name) == ["", "Winter"])
        #expect(try JSONDecoder().decode(SchoolTimetable.self, from: JSONEncoder().encode(valid)) == valid)

        #expect(table(SchoolHoliday(first: day(2026, 2, 31), last: day(2026, 3, 1))).problems == [.damaged])
        #expect(table(SchoolHoliday(first: day(2026, 3, 2), last: day(2026, 3, 1))).problems == [.damaged])
    }

    /// Saved by an older Hestia, or damaged: the lessons stay.
    @Test(arguments: [
        nil, "5", #"[{"name": "Winter"}]"#,
        #"[{"id": "\#(UUID())", "name": "", "first": {"year": 2026, "month": 2, "day": 31}, "last": {"year": 2026, "month": 3, "day": 1}}]"#,
    ])
    func withoutSoundHolidaysTheLessonsStay(saved: String?) throws {
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(timetable())) as? [String: Any]
        )
        json["holidays"] = try saved.map {
            try JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed)
        }
        let loaded = try JSONDecoder().decode(SchoolTimetable.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded == timetable())
    }
}

struct SchoolProblemTests {
    private func problems(_ change: (inout SchoolTimetable) -> Void) -> [SchoolTimetable.Problem] {
        var table = timetable()
        change(&table)
        // What has a problem can't be kept.
        #expect((table.validated() == nil) == !table.problems.isEmpty)
        return table.problems
    }

    @Test func theFixtureIsValid() {
        #expect(problems { _ in } == [])
        #expect(timetable().validated() == timetable())
    }

    @Test func aLessonNeedsASubjectOnSomeDay() {
        #expect(problems { $0.first[1].subjects = ["", " ", "\n", "", ""] } == [.noSubject(.first, lesson: 2)])
        #expect(problems { $0.first[1].subjects = ["", "", "", "", "Chess"] } == [])
    }

    @Test func aLessonMustEndAfterItStarts() {
        #expect(problems { $0.second[2].end = $0.second[2].start } == [.endsTooEarly(.second, lesson: 3)])
        #expect(problems { $0.second[2].end = time(1) } == [.endsTooEarly(.second, lesson: 3)])
    }

    @Test func lessonsMayTouchButNotOverlapOrGoBack() {
        #expect(problems { $0.first[1].start = $0.first[0].end } == [])
        #expect(problems { $0.first[1].start = time(9, 39) } == [.startsTooEarly(.first, lesson: 2)])
        #expect(problems { $0.first.swapAt(0, 1) } == [.startsTooEarly(.first, lesson: 2)])
        // Each shift has its own bells: the second may start before the first ends.
        #expect(problems { $0.second[0].start = time(9) } == [])
    }

    @Test(arguments: [TimeOfDay(hour: 24), TimeOfDay(hour: -1), TimeOfDay(hour: 9, minute: 60)])
    func timesMustExist(bad: TimeOfDay) {
        #expect(problems { $0.first[0].start = bad } == [.damaged])
        #expect(problems { $0.first[2].end = bad } == [.damaged])
    }

    @Test func aDamagedGridOrReferenceIsRefused() {
        #expect(problems { $0.first[0].subjects = ["Chess"] } == [.damaged])
        #expect(problems { $0.first[1].id = $0.first[0].id } == [.damaged])
        #expect(problems { $0.referenceWeek = day(2026, 2, 31) } == [.damaged])
        #expect(problems { table in
            table.first = (0...SchoolTimetable.maxLessons).map {
                SchoolPeriod(start: time(8, $0), end: time(8, $0 + 1), subjects: ["Chess", "", "", "", ""])
            }
        } == [.damaged])
    }

    @Test func tidiesNamesAndTheReferenceWeek() throws {
        var table = timetable()
        table.first[0].subjects[0] = "  Pottery \n"
        table.first[0].subjects[1] = String(repeating: "x", count: 100)
        table.referenceWeek = day(2026, 9, 9)

        let valid = try #require(table.validated())
        #expect(valid.first[0].subjects[0] == "Pottery")
        #expect(valid.first[0].subjects[1].count == SchoolTimetable.maxSubjectLength)
        #expect(valid.referenceWeek == anchor)
    }
}

struct SchoolEditingTests {
    @Test func addedLessonsFollowTheLastAndStayWithinTheDay() {
        var table = SchoolTimetable(referenceWeek: anchor)
        table.addLesson(to: .second)
        table.second[0].start = time(14, 5)
        table.second[0].end = time(14, 35)
        table.addLesson(to: .second)

        // As long as the lesson before it.
        #expect(table.second[1].start == time(14, 45) && table.second[1].end == time(15, 15))
        #expect(table.first.isEmpty)
        #expect(table.second[1].subjects == ["", "", "", "", ""])

        table.second[1].end = time(23, 50)
        table.addLesson(to: .second)
        #expect(table.second[2].start == time(23, 50) && table.second[2].end == time(23, 59))
    }

    @Test func stopsAddingAtTheMost() {
        var table = SchoolTimetable(referenceWeek: anchor)
        for _ in 0...SchoolTimetable.maxLessons { table.addLesson(to: .first) }
        #expect(table.first.count == SchoolTimetable.maxLessons)
    }
}

struct FamilyTimetableTests {
    private let ada = FamilyMember(name: "Ada", color: 0, picture: .default)
    private let ben = FamilyMember(name: "Ben", color: 1, picture: .default)

    private func family() -> Family {
        var family = Family(members: [ada, ben])
        family.setTimetable(timetable(), for: ada.id)
        return family
    }

    private func reloaded(_ family: Family) throws -> Family {
        try JSONDecoder().decode(Family.self, from: JSONEncoder().encode(family.validated())).validated()
    }

    @Test func eachStudentHasTheirOwn() throws {
        var family = family()
        var bens = SchoolTimetable(referenceWeek: anchor, referenceShift: .second)
        bens.first = [SchoolPeriod(start: time(10), end: time(11), subjects: ["", "", "Rowing", "", ""])]
        family.setTimetable(bens, for: ben.id)
        family.setTimetable(nil, for: ada.id)

        #expect(try reloaded(family).timetables == [ben.id: bens])
    }

    @Test func survivesARestartARenameAColourAndANewOrder() throws {
        var family = family()
        family.members[0].name = "Adele"
        family.members[0].color = 5
        family.members.reverse()

        #expect(try reloaded(family).timetables == [ada.id: timetable()])
    }

    @Test func turnedOffItIsKeptButNotUsed() throws {
        var family = family()
        #expect(family.activeTimetable(of: ada.id) == timetable())
        var off = timetable()
        off.isOn = false
        family.setTimetable(off, for: ada.id)

        let loaded = try reloaded(family)
        #expect(loaded.timetables[ada.id] == off)
        #expect(loaded.activeTimetable(of: ada.id) == nil)
        #expect(loaded.activeTimetable(of: ben.id) == nil)
    }

    @Test func goesWithItsMember() {
        var family = family()
        family.members.removeAll { $0.id == ada.id }
        #expect(family.validated().timetables.isEmpty)
    }

    @Test func anInvalidEditLeavesTheSavedOneAlone() {
        var family = family()
        var broken = timetable()
        broken.first[1].start = time(8)
        let keptBroken = family.setTimetable(broken, for: ada.id)
        #expect(!keptBroken)
        #expect(family.timetables == [ada.id: timetable()])
        // Nobody to give it to.
        let keptStranger = family.setTimetable(timetable(), for: UUID())
        #expect(!keptStranger)
        #expect(family.timetables.count == 1)
    }

    @Test func familiesSavedBeforeHaveNone() throws {
        let older = #"{"members": [{"id": "\#(ada.id)", "name": "Ada"}], "sharedCalendars": ["calendar.home"]}"#
        let family = try JSONDecoder().decode(Family.self, from: Data(older.utf8)).validated()
        #expect(family.members.map(\.name) == ["Ada"])
        #expect(family.timetables.isEmpty)
    }

    /// One damaged timetable loses only itself.
    @Test(arguments: [
        #"5"#, #"{}"#, #"{"isOn": "yes"}"#,
        #"{"isOn": true, "first": [{"start": 9}], "second": [], "referenceWeek": {"year": 2026, "month": 9, "day": 7}, "referenceShift": "first"}"#,
        #"{"isOn": true, "first": [], "second": [], "referenceWeek": {"year": 2026, "month": 13, "day": 7}, "referenceShift": "first"}"#,
        #"{"isOn": true, "first": [], "second": [], "referenceWeek": {"year": 2026, "month": 9, "day": 7}, "referenceShift": "third"}"#,
    ])
    func aDamagedTimetableLosesOnlyItself(damaged: String) throws {
        let good = try #require(String(data: JSONEncoder().encode(timetable()), encoding: .utf8))
        let json = """
        {"members": [{"id": "\(ada.id)", "name": "Ada"}, {"id": "\(ben.id)", "name": "Ben"}],
         "timetables": {"\(ada.id)": \(damaged), "\(ben.id)": \(good), "nobody": \(good), "\(UUID())": \(good)}}
        """
        let family = try JSONDecoder().decode(Family.self, from: Data(json.utf8)).validated()
        #expect(family.members.count == 2)
        #expect(family.timetables == [ben.id: timetable()])
    }

    @Test func damagedTimetablesLoseOnlyTheTimetables() throws {
        let json = #"{"members": [{"id": "\#(ada.id)", "name": "Ada"}], "timetables": [1]}"#
        let family = try JSONDecoder().decode(Family.self, from: Data(json.utf8)).validated()
        #expect(family.members.count == 1 && family.timetables.isEmpty)
    }
}
