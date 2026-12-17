import Foundation
import Testing
@testable import HestiaKit

private func member(
    _ name: String, _ number: Int, person: String? = nil, list: String? = nil,
    layout: FamilyMember.Layout = .standard
) -> FamilyMember {
    FamilyMember(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(number)")!,
        name: name, color: number, picture: .default, toDoList: list, layout: layout, person: person
    )
}

private let mum = member("Mum", 1, person: "person.mum", list: "todo.semia")
private let dad = member("Dad", 2, person: "person.dad")
private let dasha = member("Dasha", 3, list: "todo.dasha", layout: .bigAndSimple)

private func item(_ uid: String, done: Bool) -> HAToDoItem {
    HAToDoItem(uid: uid, summary: "Chore \(uid)", status: done ? .completed : .needsAction)
}

/// Home's family strip (#78): every member, linked to an HA person or not.
struct MemberTileTests {
    private let family = Family(members: [mum, dad, dasha])

    @Test func everyMemberHasATileInFamilyOrder() {
        let tiles = family.tiles(people: [], chores: { _ in nil })
        #expect(tiles.map(\.member.name) == ["Mum", "Dad", "Dasha"])
        #expect(tiles.allSatisfy { $0.place == nil && $0.chores == nil })
    }

    @Test func aLinkedMemberShowsWhereTheyAre() {
        let tiles = family.tiles(
            people: [PersonRow(member: mum, place: .home), PersonRow(member: dad, place: .zone("Work"))],
            chores: { _ in nil }
        )
        #expect(tiles.map(\.place) == [.home, .zone("Work"), nil])
    }

    /// The owner's HA knows nobody's place: a dash on a child's button is noise.
    @Test func anUnknownPlaceShowsNothing() {
        let tiles = family.tiles(people: [PersonRow(member: mum, place: .unknown)], chores: { _ in nil })
        #expect(tiles[0].place == nil)
    }

    @Test func aBigAndSimpleMemberWithAListShowsTheirChores() {
        let tiles = family.tiles(people: [], chores: { list in
            list == "todo.dasha" ? [item("1", done: true), item("2", done: false), item("3", done: false)] : nil
        })
        #expect(tiles[2].chores == ChoreProgress(done: 1, total: 3))
        #expect(tiles[2].chores?.left == 2)
    }

    /// Chores are the child page's: a standard member's list stays off Home.
    @Test func aStandardMembersListShowsNoChores() {
        let tiles = family.tiles(people: [], chores: { _ in [item("1", done: false)] })
        #expect(tiles[0].chores == nil)
        #expect(tiles[2].chores == ChoreProgress(done: 0, total: 1))
    }

    /// Not followed live yet (nil), or nothing on the list: no count to show.
    @Test func noItemsShowNoChores() {
        #expect(family.tiles(people: [], chores: { _ in nil })[2].chores == nil)
        #expect(family.tiles(people: [], chores: { _ in [] })[2].chores == nil)
    }

    @Test func allDoneLeavesNone() {
        let tiles = family.tiles(people: [], chores: { _ in [item("1", done: true)] })
        #expect(tiles[2].chores?.left == 0)
        #expect(tiles[2].chores?.isComplete == true)
    }

    @Test func theListsToFollowAreEveryMembersOnce() {
        var sister = member("Sister", 4, list: "todo.semia")
        sister.layout = .bigAndSimple
        let family = Family(members: [mum, dad, dasha, sister])
        #expect(family.toDoLists == ["todo.semia", "todo.dasha"])
    }

    /// Stars follow only the children's chore lists (#65): big & simple with
    /// a list, each once, in family order.
    @Test func theStarListsAreTheChildrensChoreLists() {
        var sister = member("Sister", 4, list: "todo.semia")
        sister.layout = .bigAndSimple
        let twin = member("Twin", 5, list: "todo.dasha", layout: .bigAndSimple)
        #expect(Family(members: [mum, dad, dasha, sister, twin]).choreLists == ["todo.dasha", "todo.semia"])
        #expect(Family(members: [mum, dad]).choreLists.isEmpty)
    }

    /// Settings › Family › member says chores with the bar need Big & simple.
    @Test func aListOnTheStandardPageNeedsTheHint() {
        #expect(mum.choresNeedBigLayout)
        #expect(!dad.choresNeedBigLayout)
        #expect(!dasha.choresNeedBigLayout)
    }
}

/// When the next event is, in words a child reads (#78).
struct ChildWhenTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 2026-12-15 14:35 in Berlin.
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 14, minute: 35))!

    private static func event(at hour: Int, _ minute: Int = 0, day: Int = 15, minutes: Int = 60, allDay: Bool = false) -> CalendarEvent {
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        return CalendarEvent(
            id: "e\(day)-\(hour)-\(minute)", title: "Swimming", start: start,
            end: start.addingTimeInterval(TimeInterval(minutes * 60)), isAllDay: allDay,
            calendarID: "calendar.dasha", calendarTitle: "Dasha", color: EventColor(red: 0, green: 0, blue: 0)
        )
    }

    private func when(_ event: CalendarEvent) -> ChildWhen {
        ChildWhen.of(event, now: Self.now, calendar: Self.calendar)
    }

    @Test func onNowIsNow() {
        #expect(when(Self.event(at: 14, 0)) == .now)
    }

    @Test func withinTheHourIsInMinutesRoundedUp() {
        #expect(when(Self.event(at: 15, 0)) == .inMinutes(25))
        #expect(when(Self.event(at: 14, 35)) == .now)
        #expect(when(Self.event(at: 15, 34)) == .inMinutes(59))
    }

    @Test func aFewHoursAwayIsInHoursRounded() {
        #expect(when(Self.event(at: 15, 35)) == .inHours(1))
        #expect(when(Self.event(at: 16, 30)) == .inHours(2))
        #expect(when(Self.event(at: 17, 4)) == .inHours(2))
        #expect(when(Self.event(at: 17, 5)) == .inHours(3))
        #expect(when(Self.event(at: 18, 4)) == .inHours(3))
    }

    @Test func laterTodayIsTodayAtItsTime() {
        let late = Self.event(at: 19, 0)
        #expect(when(late) == .today(at: late.start))
    }

    @Test func tomorrowIsTomorrowAtItsTime() {
        let tomorrow = Self.event(at: 9, 0, day: 16)
        #expect(when(tomorrow) == .tomorrow(at: tomorrow.start))
        // Within three hours, but after midnight: still tomorrow.
        let lateNow = Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 23, minute: 30))!
        let early = Self.event(at: 0, 30, day: 16)
        #expect(ChildWhen.of(early, now: lateNow, calendar: Self.calendar) == .tomorrow(at: early.start))
    }

    @Test func furtherIsLaterAtItsTime() {
        let friday = Self.event(at: 9, 0, day: 18)
        #expect(when(friday) == .later(at: friday.start))
    }

    /// The big & simple page's next: the timed event on now, or else the
    /// next to start, from the days it shows.
    @Test func theNextEventComesFromThePagesDays() {
        let swimming = Self.event(at: 16, 30)
        let piano = Self.event(at: 9, 0, day: 16)
        let birthday = Self.event(at: 0, 0, day: 15, minutes: 24 * 60, allDay: true)
        let days = Agenda.days([piano, swimming, birthday], now: Self.now, count: 2, calendar: Self.calendar)
        #expect(PersonAgenda.next(in: days, now: Self.now) == swimming)
        #expect(PersonAgenda.next(in: [], now: Self.now) == nil)
    }
}
