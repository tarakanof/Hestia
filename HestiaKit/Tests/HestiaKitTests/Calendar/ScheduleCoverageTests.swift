import Foundation
import Testing
@testable import HestiaKit

private let week = DateInterval(start: at(0), end: at(0, day: 7))
private let family = Family(
    members: [
        FamilyMember(name: "Mila", color: 0, picture: .default, calendars: ["calendar.mila"], layout: .bigAndSimple),
        FamilyMember(name: "Dad", color: 1, picture: .default, calendars: ["calendar.work"]),
    ],
    sharedCalendars: ["calendar.home"]
)

private func entry(_ id: String, _ readAt: Date? = at(14), standIn: Bool = false, _ range: DateInterval = week) -> CalendarLedger.Entry {
    .init(id: id, name: "Name of \(id)", spans: [.init(range: range, readAt: readAt, isStandIn: standIn)])
}

private func unread(_ id: String) -> CalendarLedger.Entry { .init(id: id, name: "Name of \(id)", spans: []) }

private func coverage(
    _ entries: [CalendarLedger.Entry], whole: Bool = true, of range: DateInterval = week, only ids: Set<String>? = nil,
    family: Family = Family(), progress: CalendarLedger.Progress = .current, now: Date = at(14, 5)
) -> ScheduleCoverage {
    CalendarLedger(entries: entries, isListWhole: whole).coverage(
        of: range, only: ids, family: family, progress: progress, now: now, freshFor: 900
    )
}

struct ScheduleCoverageTests {
    @Test func isConfirmedOnlyWhenEveryCalendarWasJustReadForTheWholeRange() {
        #expect(coverage([entry("a"), entry("b")]).isConfirmed)
        #expect(coverage([entry("a"), entry("b")]).notices.isEmpty)

        #expect(!coverage([entry("a"), unread("b")]).isConfirmed)
        #expect(!coverage([entry("a"), entry("b", standIn: true)]).isConfirmed)
        #expect(!coverage([entry("a", nil)]).isConfirmed)
        // A day short of the week.
        #expect(!coverage([entry("a", at(14), DateInterval(start: at(0), end: at(0, day: 6)))]).isConfirmed)
    }

    @Test func joinsSeveralReadsOfOneCalendarAndGoesByTheOldest() {
        var calendar = entry("a", at(13, 55), DateInterval(start: at(0), end: at(0, day: 3)))
        calendar.spans.append(.init(range: DateInterval(start: at(0, day: 3), end: at(0, day: 7)), readAt: at(14)))

        #expect(coverage([calendar]).isConfirmed)
        #expect(coverage([calendar], progress: .failed).notices == [.old([], asOf: at(13, 55))])
    }

    @Test func aReadStopsVouchingForTheDaysOnceItIsTooOld() {
        #expect(coverage([entry("a")], now: at(14, 14)).isConfirmed)
        #expect(coverage([entry("a")], now: at(14, 15)).notices == [.old([], asOf: at(14))])
        // The clock went back.
        #expect(coverage([entry("a")], now: at(13)).notices == [.old([], asOf: at(14))])
    }

    @Test func tellsAPageBeingReadFromOneThatCouldNotBe() {
        let far = DateInterval(start: at(0, day: 40), end: at(0, day: 47))

        #expect(coverage([entry("a")], of: far, progress: .pending).notices == [.checking])
        #expect(coverage([entry("a")], of: far, progress: .failed).notices == [.unavailable])
        #expect(coverage([], progress: .pending).notices == [.checking])
        #expect(coverage([], progress: .failed).notices == [.unavailable])
    }

    @Test func namesWhoseCalendarsAreMissingOrOld() {
        let read = coverage(
            [entry("calendar.home"), unread("calendar.mila"), entry("calendar.work", at(9), standIn: true)], family: family
        )

        #expect(read.notices == [.missing(["Mila"]), .old(["Dad"], asOf: at(9))])
        // A calendar of nobody's goes by its own name.
        #expect(coverage([entry("a"), unread("b")]).notices == [.missing(["Name of b"])])
    }

    @Test func aFamilyCalendarTheSourceDoesNotHaveIsMissing() {
        // Home Assistant leaves out a calendar whose integration didn't load.
        let read = coverage([entry("calendar.home"), entry("calendar.work")], family: family)

        #expect(read.notices == [.missing(["Mila"])])
        #expect(!read.isConfirmed)
    }

    @Test func aMembersDaysNeedOnlyTheCalendarsTheyShow() {
        let entries = [entry("calendar.home"), unread("calendar.mila"), entry("calendar.work")]
        let (mila, dad) = (family.members[0], family.members[1])

        #expect(coverage(entries, only: family.calendars(for: dad.id), family: family).isConfirmed)
        #expect(!coverage(entries, only: family.calendars(for: mila.id), family: family).isConfirmed)
        #expect(!coverage(entries, only: family.calendars(for: nil), family: family).isConfirmed)
        // Big & simple leaves the shared calendars out.
        #expect(PersonAgenda.calendars(of: mila, family: family) == ["calendar.mila"])
        #expect(PersonAgenda.calendars(of: dad, family: family) == ["calendar.work", "calendar.home"])
    }

    @Test func nobodysDayIsFreeWithoutACalendar() {
        #expect(coverage([]).notices == [.noCalendars])
        #expect(!coverage([]).isConfirmed)
        #expect(coverage([entry("a")], only: []).notices == [.noCalendars])
        #expect(coverage([entry("a")], only: []).hasNoCalendars)
        #expect(!coverage([], progress: .failed).hasNoCalendars)
    }

    @Test func saysFromWhenTheDaysItHasAre() {
        let short = DateInterval(start: at(0), end: at(0, day: 6))
        // Offline since 14:00, with a day more to show than was read.
        #expect(coverage([entry("a", at(14), short), entry("b", at(14), short)], progress: .failed).notices
            == [.missing([]), .old([], asOf: at(14))])
        #expect(coverage([entry("a", at(14), short)], progress: .pending).notices == [.checking])

        // A dropped event: just read, but not all of it.
        var dropped = entry("b")
        dropped.spans[0].isPartial = true
        #expect(coverage([entry("a"), dropped]).notices == [.missing(["Name of b"])])
        // On its own it isn't unreadable: its good events are there.
        #expect(coverage([dropped]).notices == [.missing([])])
        #expect(coverage([entry("a"), dropped], progress: .failed).notices
            == [.missing(["Name of b"]), .old([], asOf: at(14))])
    }

    @Test func anUnreadableEntryInTheListMayBeAnotherCalendar() {
        #expect(coverage([entry("a")], whole: false).notices == [.missing([])])
    }

    @Test func theSchoolTimetableJoinsTheCalendarsWithoutVouchingForThem() {
        let school = ScheduleCoverage(parts: [.init(kind: .other, name: "School", standing: .confirmed)])

        // Known on its own, as for a child with no calendar.
        #expect(school.isConfirmed)
        #expect(coverage([entry("a")]).joined(with: school).isConfirmed)
        let offline = coverage([entry("a")], progress: .failed).joined(with: school)
        #expect(!offline.isConfirmed)
        #expect(offline.notices == [.old([], asOf: at(14))])
        #expect(coverage([], progress: .failed).joined(with: school).notices == [.unavailable])
        #expect(ScheduleCoverage.off.joined(with: school).notices == [.off])
        #expect(!ScheduleCoverage.off.joined(with: school).isConfirmed)
        // And the other way round.
        let unreadable = ScheduleCoverage(parts: [.init(kind: .other, name: "School", standing: .missing)])
        #expect(coverage([entry("a")]).joined(with: unreadable).notices == [.missing(["School"])])
    }

    @Test func whatWasKeptIsNeverAConfirmation() {
        let restored = CalendarLedger(entries: [entry("a"), entry("b", at(16))]).restored(savedAt: at(15))

        #expect(restored.entries[0].spans == [.init(range: week, readAt: at(14), isStandIn: true)])
        // Confirmed after it was written: that time can't be right.
        #expect(restored.entries[1].spans == [.init(range: week, readAt: nil, isStandIn: true)])
    }
}
