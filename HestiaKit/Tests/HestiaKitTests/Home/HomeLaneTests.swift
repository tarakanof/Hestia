import Foundation
import Testing
@testable import HestiaKit

private let gmt: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// Tuesday 22 December 2026, unless another day of the month is named.
private func on(_ hour: Int, _ minute: Int = 0, day: Int = 22) -> Date {
    gmt.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private func event(_ id: String, _ calendar: String, _ start: Date, _ end: Date, allDay: Bool = false) -> CalendarEvent {
    CalendarEvent(
        id: id, title: id, start: start, end: end, isAllDay: allDay, calendarID: calendar,
        color: EventColor(red: 0, green: 0, blue: 0)
    )
}

private let mum = FamilyMember(name: "Mum", color: 0, picture: .default, calendars: ["mum", "club"])
private let dad = FamilyMember(name: "Dad", color: 1, picture: .default, calendars: ["dad", "club"])
private let kid = FamilyMember(name: "Kid", color: 2, picture: .default)

private func household() -> Family {
    var timetable = SchoolTimetable(referenceWeek: CountdownDay(year: 2026, month: 12, day: 21))
    timetable.isOn = true
    let subjects = ["Chess", "Music", "Drama", "Pottery", "Botany"]
    timetable[.first] = [
        SchoolPeriod(start: TimeOfDay(hour: 9, minute: 0), end: TimeOfDay(hour: 9, minute: 40), subjects: subjects),
        SchoolPeriod(start: TimeOfDay(hour: 10, minute: 0), end: TimeOfDay(hour: 10, minute: 40), subjects: subjects),
    ]
    var family = Family(members: [mum, dad, kid], sharedCalendars: ["home"])
    family.setTimetable(timetable, for: kid.id)
    return family
}

private func timeline(
    _ events: [CalendarEvent], family: Family = household(), member: UUID? = nil,
    coverage: (HomeTimeline.LaneOwner, DateInterval) -> ScheduleCoverage = { _, _ in .confirmed }
) -> HomeTimeline {
    HomeTimeline(events, family: family, member: member, theme: .frame, around: on(12), calendar: gmt, coverage: coverage)
}

private func ids(_ lane: HomeTimeline.Lane) -> [String] {
    lane.bars.filter { $0.event.school == nil }.map(\.id)
}

private let noCalendars = ScheduleCoverage(parts: [])

struct HomeLaneTests {
    /// Two adults whose plans overlap, a student, a shared event and one in a
    /// calendar nobody was given.
    private let events = [
        event("work", "mum", on(9), on(17)), event("gym", "dad", on(16), on(18)),
        event("dinner", "home", on(19), on(20)), event("plumber", "nobody", on(8), on(9)),
    ]

    @Test func everyoneHasALaneForEachMemberAndOneForTheHousehold() {
        let lanes = timeline(events).lanes
        #expect(lanes.map(\.owner) == [.member(mum.id), .member(dad.id), .member(kid.id), .household])
        #expect(lanes.map { ids($0) } == [["work"], ["gym"], [], ["plumber", "dinner"]])
        // Side by side only within a lane: the adults' overlap costs neither height.
        #expect(lanes[0].bars.map(\.rows) == [1])
        #expect(lanes[1].bars.map(\.rows) == [1])
    }

    /// Both were given the calendar, so both are committed; it isn't the
    /// household's as well.
    @Test func aCalendarTwoMembersClaimIsInBothTheirLanes() {
        let lanes = timeline([event("match", "club", on(10), on(12))]).lanes
        #expect(lanes.map { ids($0) } == [["match"], ["match"], [], []])
    }

    @Test func allDayEventsStayInTheAgenda() {
        let lanes = timeline([event("holiday", "mum", on(0), on(0, day: 23), allDay: true)]).lanes
        #expect(lanes.flatMap(\.bars).filter { $0.event.school == nil }.isEmpty)
    }

    @Test func aPickedPersonHasOneLane() {
        let shown = timeline(events, member: dad.id)
        #expect(shown.lanes.map(\.owner) == [.all])
        #expect(ids(shown.lanes[0]) == ["gym"])
    }

    @Test func aHouseholdWithoutMembersHasOneLane() {
        let shown = timeline(events, family: Family())
        #expect(shown.lanes.map(\.owner) == [.all])
        #expect(shown.bars.count == 4)
    }

    @Test(arguments: 1...8) func oneToEightMembersEachHaveALane(count: Int) {
        let members = (0..<count).map { FamilyMember(name: "M\($0)", color: $0, picture: .default, calendars: ["c\($0)"]) }
        let events = (0..<count).map { event("e\($0)", "c\($0)", on(9), on(10)) }
        let lanes = timeline(events, family: Family(members: members)) { owner, _ in
            owner == .household ? noCalendars : .confirmed
        }.lanes
        #expect(lanes.map(\.owner) == members.map { .member($0.id) })
        #expect(lanes.map { ids($0) } == (0..<count).map { ["e\($0)"] })
    }

    @Test func theHouseholdLaneIsThereOnlyWithSomethingToHoldIt() {
        let none = timeline([]) { owner, _ in owner == .household ? noCalendars : .confirmed }
        #expect(!none.lanes.contains { $0.owner == .household })
        // With calendars to read, it stays on a day without a plan.
        #expect(timeline([]).lanes.last?.owner == .household)
    }

    @Test func noCalendarsAtAllStillDrawsEveryMember() {
        let lanes = timeline([], family: Family(members: [mum, dad])) { _, _ in noCalendars }.lanes
        #expect(lanes.map(\.owner) == [.member(mum.id), .member(dad.id)])
        #expect(lanes.allSatisfy { $0.coverage.allSatisfy { !$0.isConfirmed } })
    }

    @Test func eachLaneSaysForEachDayWhetherItIsKnownWhole() {
        let failed = ScheduleCoverage(parts: [.init(name: "Dad", standing: .missing)])
        let shown = timeline(events) { owner, day in
            owner == .member(dad.id) && day.start == on(0, day: 23) ? failed : .confirmed
        }
        #expect(shown.lanes[0].coverage.map(\.isConfirmed) == [true, true, true, true, true])
        #expect(shown.lanes[1].coverage.map(\.isConfirmed) == [true, true, true, false, true])
    }

    // MARK: School

    /// First bell to last, breaks and all, with each lesson on it.
    @Test func aStudentsLaneHoldsTheSchoolDayAndItsLessons() {
        let lane = timeline([]).lanes[2]
        let today = lane.bars.filter { gmt.isDate($0.start, inSameDayAs: on(12)) }
        #expect(today.map(\.isSchoolDay) == [true, false, false])
        #expect(today[0].start == on(9) && today[0].end == on(10, 40))
        #expect(today.dropFirst().map(\.event.title) == ["Music", "Music"])
    }

    /// An appointment during school is beside the school day, breaks included,
    /// and the lessons keep to the school day's row.
    @Test func anAppointmentInABreakIsNotLaidOverSchool() {
        let family = household()
        var withClinic = family
        withClinic.members[2].calendars = ["kid"]
        let lane = timeline([event("clinic", "kid", on(9, 45), on(9, 55))], family: withClinic).lanes[2]
        let today = lane.bars.filter { gmt.isDate($0.start, inSameDayAs: on(12)) }
        let school = today.first { $0.isSchoolDay }!, clinic = today.first { $0.id == "clinic" }!
        #expect(school.rows == 2 && clinic.rows == 2 && school.row != clinic.row)
        #expect(today.filter { $0.event.school != nil }.allSatisfy { $0.row == school.row && $0.rows == 2 })
    }

    // MARK: Taps

    /// Lanes 14 points tall, 2 apart, as eight members give.
    private func tap(_ shown: HomeTimeline, _ time: Date, lane: Int, at share: Double = 0.5) -> String? {
        shown.event(at: time, y: Double(lane) * 16 + share * 14, rowHeight: 14, gap: 2, hourWidth: 33)?.title
    }

    @Test func aTapChoosesTheBarInItsOwnLane() {
        let shown = timeline(events + [event("call", "dad", on(10), on(11))])
        #expect(tap(shown, on(10, 30), lane: 0) == "work")
        #expect(tap(shown, on(10, 30), lane: 1) == "call")
        #expect(tap(shown, on(16, 30), lane: 0) == "work")
        #expect(tap(shown, on(16, 30), lane: 1) == "gym")
        #expect(tap(shown, on(19, 30), lane: 3) == "dinner")
    }

    /// A thin lane is still a finger's width: a tap just off it, where its own
    /// lane has nothing, takes the neighbour's bar.
    @Test func aTapInAnEmptyLaneTakesTheNeighbourWithinReach() {
        let shown = timeline([event("work", "mum", on(9), on(17))])
        #expect(tap(shown, on(12), lane: 1, at: 0.2) == "work")
        #expect(tap(shown, on(12), lane: 3) == nil)
    }

    @Test func aTapOnSchoolChoosesALessonNeverTheDay() {
        let shown = timeline([])
        #expect(tap(shown, on(9, 20), lane: 2) == "Music")
        #expect(shown.event(at: on(9, 50), y: 39, rowHeight: 14, gap: 2, hourWidth: 33)?.school?.part != .day(.first))
    }
}
