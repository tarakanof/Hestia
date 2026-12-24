import Foundation
import Testing
@testable import HestiaKit

/// Settings › Calendar: whose a calendar is, one choice per calendar.
struct CalendarAssignmentTests {
    private let mum = FamilyMember(name: "Mum", color: 1, picture: .default, calendars: ["calendar.mum"])
    private let mila = FamilyMember(name: "Mila", color: 2, picture: .default)

    private var family: Family {
        Family(members: [mum, mila], sharedCalendars: ["calendar.home"])
    }

    @Test func saysWhoseACalendarIs() {
        #expect(family.assignment(of: "calendar.mum") == .member(mum.id))
        #expect(family.assignment(of: "calendar.home") == .everyone)
        #expect(family.assignment(of: "calendar.work") == .nobody)
    }

    /// As `whose(_:)`: a member's calendar is theirs even when also shared.
    @Test func aMembersCalendarIsTheirsEvenWhenShared() {
        var family = family
        family.sharedCalendars.append("calendar.mum")
        #expect(family.assignment(of: "calendar.mum") == .member(mum.id))
    }

    @Test func givingACalendarTakesItFromWhoeverHadIt() {
        var family = family
        family.assign("calendar.mum", to: .member(mila.id))
        #expect(family.member(mum.id)?.calendars == [])
        #expect(family.member(mila.id)?.calendars == ["calendar.mum"])

        family.assign("calendar.mum", to: .everyone)
        #expect(family.member(mila.id)?.calendars == [])
        #expect(family.sharedCalendars == ["calendar.home", "calendar.mum"])

        family.assign("calendar.home", to: .nobody)
        #expect(family.sharedCalendars == ["calendar.mum"])
        #expect(family.assignment(of: "calendar.home") == .nobody)
    }

    /// Earlier versions let several members have one: it says so until someone
    /// is chosen, who then has it alone.
    @Test func aCalendarOfSeveralMembersSaysSoUntilOneIsChosen() {
        var family = family
        family.members[1].calendars = ["calendar.mum"]
        #expect(family.assignment(of: "calendar.mum") == .several)

        family.assign("calendar.mum", to: .several)
        #expect(family.members.map(\.calendars) == [["calendar.mum"], ["calendar.mum"]])

        family.assign("calendar.mum", to: .member(mum.id))
        #expect(family.members.map(\.calendars) == [["calendar.mum"], []])
        #expect(family.assignment(of: "calendar.mum") == .member(mum.id))
    }

    @Test func choosingTheSameAgainChangesNothing() {
        var changed = family
        changed.assign("calendar.home", to: .everyone)
        changed.assign("calendar.mum", to: .member(mum.id))
        #expect(changed == family)
    }

    /// Someone removed meanwhile: the calendar isn't lost to nobody unasked.
    @Test func aMemberNotInTheFamilyGetsNothing() {
        var changed = family
        changed.assign("calendar.mum", to: .member(UUID()))
        #expect(changed == family)
    }
}
