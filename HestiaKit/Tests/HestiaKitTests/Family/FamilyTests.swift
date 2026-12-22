import Foundation
import Testing
@testable import HestiaKit

private let dasha = FamilyMember(
    id: UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!,
    name: "Даша", color: 2, picture: .emoji("🦊"),
    calendars: ["calendar.dasha"], toDoList: "todo.dasha", layout: .bigAndSimple
)
private let mum = FamilyMember(
    id: UUID(uuidString: "00000000-0000-0000-0000-00000000000E")!,
    name: "Mum", color: 1, picture: .symbol("heart.fill"),
    calendars: ["calendar.work", "calendar.italki"]
)
private let family = Family(members: [dasha, mum], sharedCalendars: ["calendar.semia", "calendar.dom"])

private func event(_ id: String, on calendarID: String, hour: Int = 10, day: Int = 0) -> CalendarEvent {
    let start = Calendar.gmt.date(byAdding: .hour, value: day * 24 + hour, to: today)!
    return CalendarEvent(
        id: id, title: id, start: start, end: start.addingTimeInterval(3600), isAllDay: false,
        calendarID: calendarID, calendarTitle: calendarID, color: EventColor(red: 0, green: 0, blue: 0)
    )
}

private let today = Date(timeIntervalSince1970: 1_797_206_400)  // 2026-12-14 00:00 UTC

private extension Calendar {
    static var gmt: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
}

private let events = [
    event("lesson", on: "calendar.dasha"),
    event("dinner", on: "calendar.semia"),
    event("plumber", on: "calendar.dom"),
    event("standup", on: "calendar.work"),
    event("other", on: "calendar.unknown"),
]

struct FamilyFilterTests {
    @Test func showsEveryoneWhenNoMemberIsChosen() {
        #expect(family.events(events, for: nil) == events)
    }

    @Test func showsAMembersOwnCalendarsAndTheSharedOnesDimmed() {
        let shown = family.events(events, for: dasha.id)

        #expect(shown.map(\.id) == ["lesson", "dinner", "plumber"])
        #expect(shown.map(\.isDimmed) == [false, true, true])
    }

    @Test func leavesOutOtherMembersAndCalendarsNobodyShares() {
        let shown = family.events(events, for: mum.id)

        #expect(shown.map(\.id) == ["dinner", "plumber", "standup"])
        #expect(!shown.contains { $0.calendarID == "calendar.dasha" || $0.calendarID == "calendar.unknown" })
    }

    @Test func aSharedCalendarAMemberAlsoOwnsIsTheirsInFull() {
        var both = family
        both.members[0].calendars.append("calendar.semia")

        let shown = both.events(events, for: dasha.id)

        #expect(shown.first { $0.id == "dinner" }?.isDimmed == false)
    }

    @Test func showsEveryoneForAMemberWhoIsNoLongerThere() {
        #expect(family.events(events, for: UUID()) == events)
    }

    @Test func aMemberWithoutCalendarsSeesOnlyTheSharedOnes() {
        var empty = family
        empty.members[0].calendars = []

        #expect(empty.events(events, for: dasha.id).map(\.id) == ["dinner", "plumber"])
    }
}

/// Frame's personal view (#107): a member's own calendars and nothing else.
struct OwnedOnlyTests {
    @Test func leavesOutTheSharedCalendars() {
        let shown = family.events(events, for: dasha.id, shared: .hidden)

        #expect(shown.map(\.id) == ["lesson"])
        #expect(family.calendars(for: dasha.id, shared: .hidden) == ["calendar.dasha"])
    }

    @Test func aSharedCalendarTheyOwnIsTheirsOnceAndNotDimmed() {
        var both = family
        both.members[0].calendars.append("calendar.semia")

        let shown = both.events(events, for: dasha.id, shared: .hidden)

        #expect(shown.map(\.id) == ["lesson", "dinner"])
        #expect(!shown.contains { $0.isDimmed })
        #expect(both.events(events, for: nil, shared: .hidden).filter { $0.id == "dinner" }.count == 1)
    }

    @Test func aMemberWithoutCalendarsHasNothing() {
        var empty = family
        empty.members[0].calendars = []

        #expect(empty.events(events, for: dasha.id, shared: .hidden).isEmpty)
        #expect(empty.calendars(for: dasha.id, shared: .hidden) == [])
    }

    @Test func everyoneStillSeesSharedAndUnassignedEventsOnce() {
        #expect(family.events(events, for: nil, shared: .hidden) == events)
        #expect(family.calendars(for: nil, shared: .hidden) == nil)
    }

    @Test func onlyFrameHidesThem() {
        #expect(Theme.frame.sharedInPersonalView == .hidden)
        #expect(Theme.paper.sharedInPersonalView == .dimmed)
        #expect(Theme.dial.sharedInPersonalView == .dimmed)
    }

    @Test func thePersonPageFollows() {
        var standard = dasha
        standard.layout = .standard

        let days = PersonAgenda.days(events, member: standard, family: family, shared: .hidden, now: today, calendar: .gmt)

        #expect(days[0].timed.map(\.id) == ["lesson"])
        #expect(PersonAgenda.calendars(of: standard, family: family, shared: .hidden) == ["calendar.dasha"])
    }
}

struct FamilyColourTests {
    @Test func aMembersCalendarsTakeTheirColour() {
        let colors = family.calendarColors(over: ["calendar.dasha": 5, "calendar.semia": 4])

        #expect(colors["calendar.dasha"] == dasha.color)
        #expect(colors["calendar.work"] == mum.color)
        #expect(colors["calendar.italki"] == mum.color)
        // Calendars nobody owns keep the colour picked for them.
        #expect(colors["calendar.semia"] == 4)
    }

    @Test func theFirstMemberWinsACalendarTwoClaim() {
        var shared = family
        shared.members[1].calendars.append("calendar.dasha")

        #expect(shared.calendarColors(over: [:])["calendar.dasha"] == dasha.color)
        #expect(shared.owner(of: "calendar.dasha")?.id == dasha.id)
    }
}

struct FamilyValidationTests {
    @Test func keepsAValidFamilyAsItIs() {
        #expect(family.validated() == family)
    }

    @Test func trimsNamesAndDropsMembersWithoutOne() {
        var messy = family
        messy.members[0].name = "  Даша \n"
        messy.members[1].name = "   "

        let valid = messy.validated()

        #expect(valid.members.map(\.name) == ["Даша"])
    }

    @Test func capsAName() {
        var long = family
        long.members[0].name = String(repeating: "a", count: 100)

        #expect(long.validated().members[0].name.count == FamilyMember.maxNameLength)
    }

    @Test func givesAColourOutsideThePaletteTheFirstOne() {
        var odd = family
        odd.members[0].color = 99
        odd.members[1].color = -1

        #expect(odd.validated().members.map(\.color) == [0, 0])
    }

    @Test func keepsOnePictureCharacterAndOnlyKnownSymbols() {
        var odd = family
        odd.members[0].picture = .emoji("🦊🐻 text")
        odd.members[1].picture = .symbol("not.a.symbol")

        let valid = odd.validated()

        #expect(valid.members[0].picture == .emoji("🦊"))
        #expect(valid.members[1].picture == FamilyMember.Picture.default)
    }

    @Test func anEmptyEmojiFallsBackToTheDefaultPicture() {
        var odd = family
        odd.members[0].picture = .emoji("  ")

        #expect(odd.validated().members[0].picture == FamilyMember.Picture.default)
    }

    @Test func dropsRepeatedMembersAndCalendars() {
        var repeated = family
        repeated.members.append(dasha)
        repeated.members[1].calendars.append("calendar.work")
        repeated.sharedCalendars.append("calendar.dom")

        let valid = repeated.validated()

        #expect(valid.members.map(\.id) == [dasha.id, mum.id])
        #expect(valid.members[1].calendars == ["calendar.work", "calendar.italki"])
        #expect(valid.sharedCalendars == ["calendar.semia", "calendar.dom"])
    }

    @Test func keepsAtMostTheMembersTheChipsHaveRoomFor() {
        var crowd = Family()
        crowd.members = (0..<12).map { index in
            FamilyMember(name: "Member \(index)", color: 0, picture: .default)
        }

        #expect(crowd.validated().members.count == Family.maxMembers)
    }

    @Test func dropsAToDoListThatIsNotATodoEntity() {
        var odd = family
        odd.members[0].toDoList = "calendar.dasha"
        odd.members[1].toDoList = ""

        let valid = odd.validated()

        #expect(valid.members.map(\.toDoList) == [nil, nil])
    }

    @Test func roundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(family)

        #expect(try JSONDecoder().decode(Family.self, from: data) == family)
    }

    @Test func aMemberMissingNewerFieldsGetsTheirDefaults() throws {
        let json = #"{"members":[{"id":"00000000-0000-0000-0000-00000000000D","name":"Даша"}]}"#

        let decoded = try JSONDecoder().decode(Family.self, from: Data(json.utf8))

        #expect(decoded.members[0].layout == .standard)
        #expect(decoded.members[0].picture == FamilyMember.Picture.default)
        #expect(decoded.members[0].calendars.isEmpty)
        #expect(decoded.sharedCalendars.isEmpty)
    }

    @Test func aPictureOrLayoutFromALaterVersionGetsTheDefault() throws {
        let json = #"{"members":[{"id":"00000000-0000-0000-0000-00000000000D","name":"Даша","picture":{"photo":"x"},"layout":"tiny"}]}"#

        let decoded = try JSONDecoder().decode(Family.self, from: Data(json.utf8))

        #expect(decoded.members[0].layout == .standard)
        #expect(decoded.members[0].picture == FamilyMember.Picture.default)
    }
}

struct FamilyFilterSessionTests {
    @Test func aChipTapFiltersAndASecondTapShowsEveryone() {
        var filter = FamilyFilter()

        filter.tap(dasha.id)
        #expect(filter.member == dasha.id)

        filter.tap(dasha.id)
        #expect(filter.member == nil)
    }

    @Test func tappingAnotherChipSwitchesToThem() {
        var filter = FamilyFilter()
        filter.tap(dasha.id)

        filter.tap(mum.id)

        #expect(filter.member == mum.id)
    }

    @Test func endsWhenActiveEnds() {
        var filter = FamilyFilter()
        filter.tap(dasha.id)

        filter.displayChanged(to: .active)
        #expect(filter.member == dasha.id)

        filter.displayChanged(to: .glance)
        #expect(filter.member == nil)
    }
}

struct PersonAgendaTests {
    private let now = Calendar.gmt.date(byAdding: .hour, value: 12, to: today)!

    private var personEvents: [CalendarEvent] { [
        event("morning", on: "calendar.dasha", hour: 8),
        event("lesson", on: "calendar.dasha", hour: 15),
        event("dinner", on: "calendar.semia", hour: 19),
        event("tomorrow", on: "calendar.dasha", hour: 9, day: 1),
        event("later", on: "calendar.dasha", hour: 9, day: 3),
        event("standup", on: "calendar.work", hour: 9),
    ] }

    @Test func standardShowsTodayAndTheNextDaysWithSharedOnesDimmed() {
        var standard = dasha
        standard.layout = .standard

        let days = PersonAgenda.days(personEvents, member: standard, family: family, now: now, calendar: .gmt)

        #expect(days.count == PersonAgenda.dayCount(for: .standard))
        #expect(days[0].day == today)
        #expect(days[0].timed.map(\.event.id) == ["morning", "lesson", "dinner"])
        #expect(days[0].timed.map(\.event.isDimmed) == [false, false, true])
        #expect(days[1].timed.map(\.event.id) == ["tomorrow"])
        #expect(days[3].timed.map(\.event.id) == ["later"])
    }

    @Test func bigAndSimpleShowsFewerDaysOnlyTheirOwnAndNothingAlreadyOver() {
        let days = PersonAgenda.days(personEvents, member: dasha, family: family, now: now, calendar: .gmt)

        #expect(days.count == PersonAgenda.dayCount(for: .bigAndSimple))
        #expect(days[0].timed.map(\.event.id) == ["lesson"])
        #expect(days[1].timed.map(\.event.id) == ["tomorrow"])
    }

    @Test func theRangeCoversTheDaysShown() {
        let range = PersonAgenda.range(for: .standard, now: now, calendar: .gmt)

        #expect(range.start == today)
        #expect(range.duration == Double(PersonAgenda.dayCount(for: .standard)) * 86400)
    }
}

struct EventOwnerTests {
    @Test func aMembersCalendarIsTheirs() {
        #expect(family.whose(event("Piano", on: "calendar.dasha")) == .named("Даша"))
        #expect(family.whose(event("Call", on: "calendar.italki")) == .named("Mum"))
    }

    @Test func aSharedCalendarIsEveryones() {
        #expect(family.whose(event("Dinner", on: "calendar.semia")) == .everyone)
    }

    @Test func aSharedCalendarAMemberAlsoOwnsIsTheirs() {
        // As in the filter: a member's own calendar is theirs in full.
        var both = family
        both.members[0].calendars.append("calendar.dom")
        #expect(both.whose(event("Plumber", on: "calendar.dom")) == .named("Даша"))
    }

    @Test func anyOtherCalendarGoesByItsOwnName() {
        // `event` names the calendar after its ID.
        #expect(family.whose(event("Match", on: "calendar.football")) == .named("calendar.football"))
        #expect(Family().whose(event("Piano", on: "calendar.dasha")) == .named("calendar.dasha"))
    }

    @Test func theInitialIsTheNamesFirstLetterUpperCased() {
        #expect(EventOwner.named("даша").initial == "Д")
        #expect(EventOwner.named("Mum").initial == "M")
        #expect(EventOwner.named("").initial == nil)
        #expect(EventOwner.everyone.initial == nil)
    }
}
