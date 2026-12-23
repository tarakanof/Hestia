import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Records what it was asked for and answers with fixed events, or fails.
private final class FakeSource: CalendarSource, @unchecked Sendable {
    var events: [CalendarEvent] = []
    var fails = false
    var error: Error = CocoaError(.fileReadUnknown)
    /// The calendars it has, and how reading each goes.
    var calendars: [CalendarRead.Source] = [.init(id: "home", name: "Home")]
    /// Never answers, until the read is cancelled.
    var hangs = false
    private(set) var asked: [DateInterval] = []

    func read(_ interval: DateInterval) async throws -> CalendarRead {
        asked.append(interval)
        if hangs {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            throw URLError(.cancelled)
        }
        if fails { throw error }
        return CalendarRead(events: events, calendars: calendars)
    }
}

/// Holds every fetch until the test answers it, so fetches can finish out of order.
private final class HeldSource: CalendarSource, @unchecked Sendable {
    private let lock = NSLock()
    private var held: [CheckedContinuation<[CalendarEvent], Never>?] = []
    private var ranges: [DateInterval] = []

    var count: Int { lock.withLock { held.count } }
    /// The ranges asked for, in call order.
    var asked: [DateInterval] { lock.withLock { ranges } }

    func read(_ interval: DateInterval) async throws -> CalendarRead {
        let events = await withCheckedContinuation { continuation in
            lock.withLock {
                ranges.append(interval)
                held.append(continuation)
            }
        }
        return CalendarRead(events: events, calendars: [.init(id: "home", name: "Home")])
    }

    /// Answers fetch number `index` (from 0, in call order).
    func answer(_ index: Int, with events: [CalendarEvent]) {
        let continuation = lock.withLock { () -> CheckedContinuation<[CalendarEvent], Never>? in
            defer { held[index] = nil }
            return held[index]
        }
        continuation?.resume(returning: events)
    }

    func waitForFetches(_ n: Int) async {
        while count < n { await Task.yield() }
    }
}

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// 2026-12-08 at `hour` UTC, `day` days later.
private func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: 8 + day, hour: hour, minute: minute))!
}

private func swimming() -> CalendarEvent {
    CalendarEvent(
        id: "1", title: "Swimming", start: at(16, 30), end: at(17, 30), isAllDay: false,
        calendarID: "home", color: EventColor(red: 0, green: 0.6, blue: 0.4)
    )
}

/// An event on a page a month back, outside the agenda days.
private func lastMonth() -> CalendarEvent {
    CalendarEvent(
        id: "2", title: "Dentist", start: at(9, day: -28), end: at(10, day: -28), isAllDay: false,
        calendarID: "home", color: EventColor(red: 0, green: 0.6, blue: 0.4)
    )
}

/// An event on the page seven weeks on, far outside Home's range.
private func nextPage() -> CalendarEvent {
    CalendarEvent(
        id: "3", title: "Concert", start: at(18, day: 49), end: at(20, day: 49), isAllDay: false,
        calendarID: "home", color: EventColor(red: 0, green: 0.6, blue: 0.4)
    )
}

/// Home's range on 2026-12-08 (a Tuesday) and the day after: the agenda
/// days, this week and December's grid, whose weeks start on Sunday in
/// `utc`: from Sunday 29 November to Sunday 3 January.
private func home() -> DateInterval {
    DateInterval(start: at(0, day: -9), end: at(0, day: 26))
}

private extension CalendarModel {
    /// What Home's days show, for everyone or one member.
    func homeCoverage(at now: Date = at(14, 35), only ids: Set<String>? = nil, family: Family = Family()) -> ScheduleCoverage {
        coverage(of: Agenda.range(now: now, count: Self.dayCount, calendar: utc), only: ids, family: family, now: now)
    }
}

@MainActor
struct CalendarModelTests {
    private let changed = Notification.Name("test.calendarChanged")

    @Test func loadsTheAgendaDaysOnceAccessIsGranted() async {
        let source = FakeSource()
        source.events = [swimming()]
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )

        await model.start()

        #expect(model.access == .granted)
        #expect(model.events == [swimming()])
        #expect(source.asked == [home()])
    }

    /// The household lane's: what no member was given, listed or not.
    @Test func theHouseholdsCoverageIsOfTheCalendarsNoMemberHas() async {
        let source = FakeSource()
        source.calendars = [.init(id: "mum", name: "Mum"), .init(id: "both", name: "Both")]
        let model = CalendarModel(source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) })
        await model.start()
        let range = Agenda.range(now: at(14, 35), count: 1, calendar: utc)
        let mum = FamilyMember(name: "Mum", color: 0, picture: .default, calendars: ["mum", "both"])
        func coverage(shared: [String]) -> ScheduleCoverage {
            model.householdCoverage(of: range, family: Family(members: [mum], sharedCalendars: shared), now: at(14, 35))
        }

        // Members' calendars alone, one of them shared too: there is none.
        #expect(coverage(shared: ["both"]).hasNoCalendars)
        // A shared calendar the source doesn't list leaves a gap unknown.
        let unlisted = coverage(shared: ["home"])
        #expect(!unlisted.hasNoCalendars && !unlisted.isConfirmed)

        // One nobody was given is the household's, read or not.
        source.calendars.append(.init(id: "spare", name: "Spare"))
        await model.reload()
        #expect(coverage(shared: []).parts.map(\.name) == ["Spare"])
        #expect(coverage(shared: []).isConfirmed)
        source.calendars[2].outcome = .failed(standIn: [])
        await model.reload()
        #expect(!coverage(shared: []).isConfirmed)
    }

    @Test func readsNothingWhenAccessIsDenied() async {
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { false }, calendar: utc, now: { at(14, 35) }
        )

        await model.start()

        #expect(model.access == .denied)
        #expect(source.asked.isEmpty)
    }

    @Test func keepsTheNewestEventsWhenReloadsFinishOutOfOrder() async {
        let source = HeldSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let first = Task { await model.start() }
        await source.waitForFetches(1)
        let second = Task { await model.reload() }
        await source.waitForFetches(2)

        source.answer(1, with: [swimming()])
        await second.value
        source.answer(0, with: [])
        await first.value

        #expect(model.events == [swimming()])
    }

    @Test func picksUpAccessGrantedLaterInSettings() async {
        let source = FakeSource()
        source.events = [swimming()]
        var allowed = false
        let model = CalendarModel(
            source: source, requestAccess: { allowed }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()
        #expect(model.events.isEmpty)

        allowed = true
        await model.start()

        #expect(model.access == .granted)
        #expect(model.events == [swimming()])
    }

    @Test func forgetsEventsWhenAccessIsTakenAway() async {
        let source = FakeSource()
        source.events = [swimming()]
        var allowed = true
        let model = CalendarModel(
            source: source, requestAccess: { allowed }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        allowed = false
        await model.start()

        #expect(model.access == .denied)
        #expect(model.events.isEmpty)
    }

    @Test func reloadsWhenTheCalendarChanges() async {
        let source = FakeSource()
        let center = NotificationCenter()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) },
            changes: (center, changed)
        )
        await model.start()

        source.events = [swimming()]
        center.post(name: changed, object: nil)
        await model.waitForReload()

        #expect(model.events == [swimming()])
        #expect(source.asked.count == 2)
    }

    @Test func reloadsForTheNewDayAfterMidnight() async {
        let source = FakeSource()
        var time = at(23, 59)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time }
        )
        await model.start()

        await model.tick()  // same day: nothing to do
        time = at(0, 1, day: 1)
        await model.tick()

        #expect(source.asked == [
            home(),
            home(),
        ])
    }

    @Test func keepsTheLastEventsWhenReadingFails() async {
        let source = FakeSource()
        source.events = [swimming()]
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        source.fails = true
        await model.reload()

        #expect(model.events == [swimming()])
    }

    @Test func refreshesOnScheduleWhenTheSourceAsksForIt() async {
        let source = FakeSource()
        var time = at(14, 35)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time },
            refreshEvery: 300
        )
        await model.start()

        time = at(14, 39)
        await model.tick()  // not five minutes yet
        source.events = [swimming()]
        time = at(14, 40)
        await model.tick()

        #expect(source.asked.count == 2)
        #expect(model.events == [swimming()])
    }

    @Test func retriesAfterAMinuteWhenReadingFailed() async {
        let source = FakeSource()
        source.fails = true
        var time = at(14, 35)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time },
            refreshEvery: 300
        )
        await model.start()

        source.fails = false
        source.events = [swimming()]
        time = at(14, 35).addingTimeInterval(30)
        await model.tick()
        #expect(source.asked.count == 1)
        time = at(14, 36)
        await model.tick()

        #expect(source.asked.count == 2)
        #expect(model.events == [swimming()])
    }

    @Test func waitsAMinuteBetweenRetriesAfterMidnightToo() async {
        // HA down at midnight mustn't be asked every second until it's back.
        let source = FakeSource()
        var time = at(23, 59)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time },
            refreshEvery: 300
        )
        await model.start()

        source.fails = true
        time = at(0, 0, day: 1).addingTimeInterval(1)
        await model.tick()
        time = at(0, 0, day: 1).addingTimeInterval(2)
        await model.tick()
        #expect(source.asked.count == 2)
        source.fails = false
        time = at(0, 1, day: 1).addingTimeInterval(1)
        await model.tick()

        #expect(source.asked.count == 3)
        #expect(source.asked.last == home())
    }

    @Test func saysSoWhenHomeAssistantNoLongerAcceptsThePanel() async {
        let source = FakeSource()
        source.fails = true
        source.error = HAAuthError.signedOut
        var signedOut = 0
        let model = CalendarModel(source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) })
        model.onSignedOut = { signedOut += 1 }

        await model.start()
        source.error = URLError(.notConnectedToInternet)
        await model.reload()

        #expect(signedOut == 1)
    }

    @Test func leavesTheIPadsCalendarsToTheirChangeNotifications() async {
        let source = FakeSource()
        var time = at(14, 35)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time }
        )
        await model.start()

        time = at(15, 35)
        await model.tick()

        #expect(source.asked.count == 1)
    }

    @Test func switchesToAnotherSourceAndForgetsTheOldEvents() async {
        let ipad = FakeSource()
        ipad.events = [swimming()]
        let homeAssistant = FakeSource()
        var dinner = swimming()
        dinner.id = "2"
        dinner.title = "Dinner"
        homeAssistant.events = [dinner]
        let model = CalendarModel(
            source: ipad, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        model.use(source: homeAssistant, requestAccess: { true }, refreshEvery: 300)
        #expect(model.events.isEmpty)
        await model.start()

        #expect(model.events == [dinner])
        #expect(homeAssistant.asked.count == 1)
    }

    @Test func dropsAReloadFromTheOldSourceThatFinishesAfterTheSwitch() async {
        let held = HeldSource()
        let model = CalendarModel(
            source: held, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let loading = Task { await model.start() }
        await held.waitForFetches(1)

        let other = FakeSource()
        model.use(source: other, requestAccess: { true }, refreshEvery: nil)
        await model.start()
        held.answer(0, with: [swimming()])
        await loading.value

        #expect(model.events.isEmpty)
    }

    @Test func loadsThePageTheCalendarScreenShowsAsWell() async {
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        await model.browse(DateInterval(start: at(0, day: 40), end: at(0, day: 47)))

        #expect(source.asked.last == DateInterval(start: at(0, day: 40), end: at(0, day: 47)))
    }

    @Test func opensThisWeeksPageWithNothingToFetch() async {
        // Home's range holds this week and its neighbours (Sunday 29 Nov to
        // Sunday 20 Dec): opening Calendar on it waits for nothing.
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        await model.browse(
            DateInterval(start: at(0, day: -2), end: at(0, day: 5)),
            around: DateInterval(start: at(0, day: -9), end: at(0, day: 12))
        )

        #expect(source.asked == [home()])
    }

    @Test func loadsAPagesNeighboursWithIt() async {
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        await model.browse(
            DateInterval(start: at(0, day: 40), end: at(0, day: 47)),
            around: DateInterval(start: at(0, day: 33), end: at(0, day: 54))
        )
        #expect(source.asked.last == DateInterval(start: at(0, day: 33), end: at(0, day: 54)))

        // The next page is loaded already; only the week after it loads now.
        await model.browse(
            DateInterval(start: at(0, day: 47), end: at(0, day: 54)),
            around: DateInterval(start: at(0, day: 40), end: at(0, day: 61))
        )
        #expect(source.asked.last == DateInterval(start: at(0, day: 54), end: at(0, day: 61)))
    }

    @Test func keepsTheShownPagesEventsWhileItsNeighboursLoad() async {
        let source = HeldSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let starting = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [swimming()])
        await starting.value
        let first = Task {
            await model.browse(
                DateInterval(start: at(0, day: 40), end: at(0, day: 47)),
                around: DateInterval(start: at(0, day: 33), end: at(0, day: 54))
            )
        }
        // Home's range is loaded: only the page and its neighbours are read.
        await source.waitForFetches(2)
        source.answer(1, with: [nextPage()])
        await first.value
        #expect(model.events == [swimming(), nextPage()])

        let second = Task {
            await model.browse(
                DateInterval(start: at(0, day: 47), end: at(0, day: 54)),
                around: DateInterval(start: at(0, day: 40), end: at(0, day: 61))
            )
        }
        await source.waitForFetches(3)

        #expect(model.events == [swimming(), nextPage()])
        source.answer(2, with: [nextPage()])
        await second.value
        #expect(model.events == [swimming(), nextPage()])
        #expect(source.count == 3)
    }

    @Test func pagingReadsEverythingWhenTodaysLoadFailed() async {
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()
        source.fails = true
        await model.reload()
        source.fails = false

        await model.browse(DateInterval(start: at(0, day: 40), end: at(0, day: 47)))

        #expect(Array(source.asked.suffix(2)) == [home(), DateInterval(start: at(0, day: 40), end: at(0, day: 47))])
    }

    @Test func loadsAFarPageOnItsOwnHoweverFarItIs() async {
        // Paging back six months mustn't ask for six months of events.
        let source = FakeSource()
        source.events = [swimming()]
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()
        let june = DateInterval(start: at(0, day: -190), end: at(0, day: -148))

        await model.browse(june)

        #expect(Array(source.asked.suffix(2)) == [home(), june])
        #expect(model.events == [swimming()])
        await model.browse(DateInterval(start: at(0, day: -183), end: at(0, day: -176)))
        #expect(source.asked.count == 2)
    }

    @Test func doesNotReloadForAPageAlreadyLoaded() async {
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()
        await model.browse(DateInterval(start: at(0, day: 40), end: at(0, day: 47)))

        await model.browse(DateInterval(start: at(0, day: 41), end: at(0, day: 45)))

        #expect(source.asked.count == 2)
    }

    @Test func goesBackToTheAgendaDaysOnceBrowsingStops() async {
        let source = FakeSource()
        source.events = [swimming(), lastMonth()]
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let days = home()
        let page = DateInterval(start: at(0, day: -30), end: at(0, day: -23))
        await model.start()
        await model.browse(page)

        // Leaving the screen: Glance's "next event" mustn't come from that
        // page. The agenda days are still loaded, so nothing is fetched.
        await model.browse(nil)

        #expect(source.asked == [days, page])
        #expect(model.events == [swimming()])
        // The page is no longer loaded: coming back fetches it again.
        await model.browse(page)
        #expect(source.asked.count == 3)
    }

    @Test func refetchesTheAgendaOnLeavingWhenTheDayHasMovedOn() async {
        let source = FakeSource()
        var time = at(23, 59)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time }
        )
        await model.start()
        await model.browse(DateInterval(start: at(0, day: -30), end: at(0, day: -23)))
        time = at(0, 1, day: 1)

        await model.browse(nil)

        #expect(source.asked.last == home())
    }

    @Test func keepsHomesEventsOnLeavingWhileAPageIsStillLoading() async {
        let source = HeldSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let starting = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [swimming()])
        await starting.value
        let browsing = Task { await model.browse(DateInterval(start: at(0, day: -40), end: at(0, day: -33))) }
        await source.waitForFetches(2)

        await model.browse(nil)
        source.answer(1, with: [lastMonth()])
        await browsing.value

        // Nothing fetched for leaving, and the page's late answer is dropped.
        #expect(source.count == 2)
        #expect(model.events == [swimming()])
    }

    @Test func refetchesOnLeavingWhileAFullReadIsInFlight() async {
        // A calendar change's reload must not be lost by leaving Calendar.
        let source = HeldSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let starting = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [swimming()])
        await starting.value
        let page = DateInterval(start: at(0, day: -40), end: at(0, day: -33))
        let browsing = Task { await model.browse(page) }
        await source.waitForFetches(2)
        source.answer(1, with: [])
        await browsing.value
        let reloading = Task { await model.reload() }
        await source.waitForFetches(3)

        let leaving = Task { await model.browse(nil) }
        await source.waitForFetches(4)
        #expect(source.asked[3] == home())
        source.answer(3, with: [swimming(), lastMonth()])
        await leaving.value
        // The superseded reload reads its page next; answered, it's dropped.
        source.answer(2, with: [])
        await source.waitForFetches(5)
        source.answer(4, with: [])
        await reloading.value
        #expect(model.events == [swimming(), lastMonth()])
    }

    @Test func pagingQuicklyReadsOnlyTheNewPages() async {
        let source = HeldSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let starting = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [swimming()])
        await starting.value
        let first = Task {
            await model.browse(
                DateInterval(start: at(0, day: 40), end: at(0, day: 47)),
                around: DateInterval(start: at(0, day: 33), end: at(0, day: 54))
            )
        }
        await source.waitForFetches(2)

        // The next tap comes before the first page's read is back.
        let second = Task {
            await model.browse(
                DateInterval(start: at(0, day: 47), end: at(0, day: 54)),
                around: DateInterval(start: at(0, day: 40), end: at(0, day: 61))
            )
        }
        await source.waitForFetches(3)
        #expect(source.asked[2] == DateInterval(start: at(0, day: 40), end: at(0, day: 61)))
        source.answer(1, with: [])
        await first.value
        source.answer(2, with: [nextPage()])
        await second.value
        #expect(model.events == [swimming(), nextPage()])
        #expect(source.count == 3)
    }

    /// Dragging on and straight back (#112): the page left behind is still the
    /// one shown, and the read for the other one, back late, can't take it.
    @Test func turningBackBeforeALateReadKeepsThePageShown() async {
        let source = HeldSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let starting = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [swimming()])
        await starting.value
        let page = DateInterval(start: at(0, day: 47), end: at(0, day: 54))
        let first = Task { await model.browse(page) }
        await source.waitForFetches(2)
        source.answer(1, with: [nextPage()])
        await first.value

        let on = Task { await model.browse(DateInterval(start: at(0, day: 60), end: at(0, day: 67))) }
        await source.waitForFetches(3)
        await model.browse(page)
        source.answer(2, with: [])
        await on.value

        #expect(model.events == [swimming(), nextPage()])
        #expect(model.coverage(of: page, family: Family(), now: at(14, 35)).isConfirmed)
        #expect(source.count == 3)
    }

    /// The same with a scheduled refresh in flight: it is kept, and the page
    /// shown is read after it.
    @Test func turningBackDuringARefreshReadsThePageShownAfterIt() async {
        let source = HeldSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let starting = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [swimming()])
        await starting.value
        let page = DateInterval(start: at(0, day: 47), end: at(0, day: 54))
        let first = Task { await model.browse(page) }
        await source.waitForFetches(2)
        source.answer(1, with: [nextPage()])
        await first.value

        let on = Task { await model.browse(DateInterval(start: at(0, day: 60), end: at(0, day: 67))) }
        await source.waitForFetches(3)
        let refresh = Task { await model.reload() }
        await source.waitForFetches(4)
        await model.browse(page)
        source.answer(2, with: [])
        await on.value
        source.answer(3, with: [swimming()])
        await source.waitForFetches(5)
        source.answer(4, with: [])
        await source.waitForFetches(6)
        #expect(source.asked[5] == page)
        source.answer(5, with: [nextPage()])
        await refresh.value

        #expect(model.events == [swimming(), nextPage()])
    }

    /// Yesterday is a drag away on every day, also when a week and a month
    /// both begin today.
    @Test func homesRangeHoldsYesterday() {
        let first = utc.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9))!
        #expect(utc.component(.weekday, from: first) == utc.firstWeekday)
        #expect(CalendarModel.homeRange(now: first, calendar: utc).start == first.addingTimeInterval(-33 * 3600))
    }

    @Test func readsOnlyTheMissingWeekOfAPageNextToHomesRange() async {
        let source = FakeSource()
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        await model.start()

        await model.browse(
            DateInterval(start: at(0, day: 19), end: at(0, day: 26)),
            around: DateInterval(start: at(0, day: 12), end: at(0, day: 33))
        )

        #expect(source.asked == [home(), DateInterval(start: at(0, day: 26), end: at(0, day: 33))])
    }

    @Test func aLeavingCalendarScreenKeepsTheNewOnesPage() async {
        // A cross-fade removes the old screen after the new one has appeared.
        let source = FakeSource()
        source.events = [swimming(), lastMonth()]
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        let page = DateInterval(start: at(0, day: -30), end: at(0, day: -23))
        let (old, new) = (UUID(), UUID())
        await model.start()
        await model.browse(page, by: old)
        await model.browse(page, by: new)

        await model.browse(nil, by: old)
        #expect(model.events.count == 2)

        await model.browse(nil, by: new)
        #expect(model.events == [swimming()])
        #expect(source.asked.count == 2)
    }

    @Test func stillReloadsAtMidnightWhileBrowsingAnEarlierPage() async {
        let source = FakeSource()
        var time = at(23, 59)
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { time }
        )
        await model.start()
        await model.browse(DateInterval(start: at(0, day: -40), end: at(0, day: -33)))

        await model.tick()  // same day, even though the loaded range starts weeks ago
        #expect(source.asked.count == 2)
        time = at(0, 1, day: 1)
        await model.tick()

        // The new day's agenda, and the page, which no longer touches them.
        #expect(Array(source.asked.suffix(2)) == [
            home(),
            DateInterval(start: at(0, day: -40), end: at(0, day: -33)),
        ])
    }
}

@MainActor
struct CalendarKeepTests {
    /// Kept for server "ha1" an hour before the tests' now, over Home's range.
    private func keptSwimming(owner: String = "ha1", savedAt: Date = at(13, 35), range: DateInterval = home()) -> KeptEvents {
        KeptEvents(owner: owner, savedAt: savedAt, range: range, events: [swimming()])
    }

    private func model(_ source: CalendarSource, keep: FakeKeep, owner: String = "ha1") -> CalendarModel {
        let model = CalendarModel(source: FakeSource(), requestAccess: { true }, calendar: utc, now: { at(14, 35) })
        model.use(source: source, requestAccess: { true }, refreshEvery: 300, keep: (keep, owner))
        return model
    }

    @Test func showsKeptEventsAtOnceUntilTheFirstReadReplacesThem() async {
        let source = HeldSource()
        let model = model(source, keep: FakeKeep(keptSwimming()))

        #expect(model.events == [swimming()])
        // Not a read: Home doesn't call an empty day free from them.
        #expect(!model.homeCoverage().isConfirmed)

        let start = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [])
        await start.value

        #expect(model.events.isEmpty)
        #expect(model.homeCoverage().isConfirmed)
    }

    @Test func keepsHomesEventsAfterAGoodRead() async {
        let source = FakeSource()
        source.events = [swimming(), nextPage()]
        let keep = FakeKeep()
        let model = model(source, keep: keep)

        await model.start()

        #expect(keep.kept == KeptEvents(
            owner: "ha1", savedAt: at(14, 35), range: home(), events: [swimming()],
            calendars: CalendarLedger(entries: [.init(id: "home", name: "Home", spans: [.init(range: home(), readAt: at(14, 35))])])
        ))
    }

    @Test func keepsOnlyHomesRangeWhenAPageIsReadWithIt() async {
        let source = FakeSource()
        source.events = [swimming(), nextPage()]
        let keep = FakeKeep()
        let model = model(source, keep: keep)
        await model.start()
        await model.browse(DateInterval(start: at(0, day: 47), end: at(0, day: 54)))

        await model.reload()

        #expect(model.events.contains(nextPage()))
        #expect(keep.kept?.events == [swimming()])
        #expect(keep.kept?.range == home())
    }

    @Test func doesNotWriteAgainWhenAReadChangesNothing() async {
        let source = FakeSource()
        source.events = [swimming()]
        let keep = FakeKeep()
        let model = model(source, keep: keep)
        await model.start()

        await model.reload()

        #expect(keep.saves == 1)
    }

    @Test func rewritesAnUnchangedReadOnceTheKeptOneIsAnHourOld() async {
        // Home's range stays the same for most of a month: a calendar that
        // doesn't change must not age out while HA keeps confirming it.
        let source = FakeSource()
        source.events = [swimming()]
        let keep = FakeKeep()
        var time = at(14, 35)
        let model = CalendarModel(source: FakeSource(), requestAccess: { true }, calendar: utc, now: { time })
        model.use(source: source, requestAccess: { true }, refreshEvery: 300, keep: (keep, "ha1"))
        await model.start()

        time = at(15, 36)
        await model.reload()

        #expect(keep.saves == 2)
        #expect(keep.kept?.savedAt == at(15, 36))
    }

    @Test func showsNothingKeptForAnotherServer() {
        let model = model(FakeSource(), keep: FakeKeep(keptSwimming(owner: "ha2")))

        #expect(model.events.isEmpty)
    }

    @Test func showsNothingKeptAWeekAgoOrMore() {
        let model = model(FakeSource(), keep: FakeKeep(keptSwimming(savedAt: at(14, 35, day: -7))))

        #expect(model.events.isEmpty)
    }

    @Test func showsOnlyTheKeptEventsInTodaysRange() {
        var kept = keptSwimming(range: DateInterval(start: at(0, day: -40), end: at(0, day: 26)))
        kept.events = [lastMonth(), swimming()]
        let model = model(FakeSource(), keep: FakeKeep(kept))

        #expect(model.events == [swimming()])
    }

    @Test func aFailedReadKeepsShowingTheKeptEvents() async {
        let source = FakeSource()
        source.fails = true
        let model = model(source, keep: FakeKeep(keptSwimming()))

        await model.start()

        #expect(model.events == [swimming()])
        #expect(!model.homeCoverage().isConfirmed)
    }

    @Test func aSourceWithNothingKeptStartsEmpty() {
        let model = CalendarModel(source: FakeSource(), requestAccess: { true }, calendar: utc, now: { at(14, 35) })
        model.use(source: FakeSource(), requestAccess: { true }, refreshEvery: nil)

        #expect(model.events.isEmpty)
    }
}

/// Whether an empty day on screen is a free one, and from when what is shown
/// is (#111).
@MainActor
struct CalendarCoverageTests {
    private var time = Clock()

    private final class Clock {
        var now = at(14, 35)
    }

    private func model(_ source: CalendarSource, refreshEvery: TimeInterval? = 300, keep: FakeKeep? = nil) -> CalendarModel {
        let time = time
        let model = CalendarModel(source: FakeSource(), requestAccess: { true }, calendar: utc, now: { time.now })
        model.use(source: source, requestAccess: { true }, refreshEvery: refreshEvery, keep: keep.map { ($0, "ha1") })
        return model
    }

    private func dentist(_ calendar: String) -> CalendarEvent {
        CalendarEvent(
            id: "dentist \(calendar)", title: "Dentist", start: at(9, day: 1), end: at(10, day: 1), isAllDay: false,
            calendarID: calendar, color: EventColor(red: 0, green: 0.6, blue: 0.4)
        )
    }

    /// The family's calendar answers and Mila's fails, with nothing of its own.
    private let milaFails: [CalendarRead.Source] = [
        .init(id: "home", name: "Home"), .init(id: "mila", name: "Mila", outcome: .failed(standIn: [])),
    ]
    private let bothRead: [CalendarRead.Source] = [.init(id: "home", name: "Home"), .init(id: "mila", name: "Mila")]

    @Test func aDayIsNotFreeUntilTheFirstReadAndIsAfterAnEmptyOne() async {
        let source = HeldSource()
        let model = model(source)
        #expect(model.homeCoverage().notices == [.checking])
        let start = Task { await model.start() }
        await source.waitForFetches(1)
        #expect(model.homeCoverage().notices == [.checking])

        source.answer(0, with: [])
        await start.value

        #expect(model.homeCoverage().isConfirmed)
    }

    @Test func saysWhenNothingCouldBeReadAndClearsItOnAnEmptyRead() async {
        let source = FakeSource()
        source.fails = true
        let model = model(source)
        await model.start()
        #expect(model.homeCoverage().notices == [.unavailable])

        source.fails = false
        time.now = at(14, 36)
        await model.tick()

        #expect(model.events.isEmpty)
        #expect(model.homeCoverage(at: at(14, 36)).isConfirmed)
    }

    @Test func aFailedRefreshKeepsTheEventsAndSaysFromWhenTheyAre() async {
        let source = FakeSource()
        source.events = [swimming()]
        let model = model(source)
        await model.start()

        source.fails = true
        time.now = at(14, 40)
        await model.tick()
        #expect(model.events == [swimming()])
        #expect(model.homeCoverage(at: at(14, 40)).notices == [.old([], asOf: at(14, 35))])

        // The retry finds the event cancelled: a verified empty day.
        source.fails = false
        source.events = []
        time.now = at(14, 41)
        await model.tick()
        #expect(model.events.isEmpty)
        #expect(model.homeCoverage(at: at(14, 41)).isConfirmed)
    }

    @Test func aReadThatNeverComesBackStopsVouchingInTime() async {
        let source = FakeSource()
        let model = model(source)
        await model.start()

        #expect(model.homeCoverage(at: at(14, 49)).isConfirmed)
        #expect(model.homeCoverage(at: at(14, 50)).notices == [.old([], asOf: at(14, 35))])
    }

    @Test func theIPadsCalendarsStayConfirmedUntilTheyChange() async {
        let model = model(FakeSource(), refreshEvery: nil)
        await model.start()

        #expect(model.homeCoverage(at: at(22)).isConfirmed)
    }

    @Test func saysTheCalendarsAreOff() async {
        let model = CalendarModel(source: FakeSource(), requestAccess: { false }, calendar: utc, now: { at(14, 35) })
        await model.start()

        #expect(model.homeCoverage().notices == [.off])
    }

    @Test func oneCalendarThatFailsKeepsItsEventsAndItsTime() async {
        let source = FakeSource()
        source.calendars = bothRead
        source.events = [swimming(), dentist("mila")]
        let model = model(source)
        await model.start()

        // The source itself has nothing to stand in for it.
        source.calendars = milaFails
        source.events = [swimming()]
        time.now = at(14, 40)
        await model.tick()

        #expect(model.events == [swimming(), dentist("mila")])
        #expect(model.homeCoverage(at: at(14, 40)).notices == [.old(["Mila"], asOf: at(14, 35))])
        // Those who don't use it are as sure as ever.
        #expect(model.homeCoverage(at: at(14, 40), only: ["home"]).isConfirmed)
        #expect(!model.homeCoverage(at: at(14, 40), only: ["mila"]).isConfirmed)

        source.calendars = bothRead
        time.now = at(14, 45)
        await model.tick()
        #expect(model.events == [swimming()])
        #expect(model.homeCoverage(at: at(14, 45)).isConfirmed)
    }

    @Test func aCalendarNeverReadIsMissing() async {
        let source = FakeSource()
        source.calendars = milaFails
        let model = model(source)
        await model.start()

        #expect(model.homeCoverage().notices == [.missing(["Mila"])])
    }

    @Test func aDroppedEventLeavesItsCalendarUnconfirmed() async {
        let source = FakeSource()
        source.calendars = [.init(id: "home", name: "Home"), .init(id: "mila", name: "Mila", outcome: .partly)]
        source.events = [dentist("mila")]
        let model = model(source)
        await model.start()

        #expect(model.events == [dentist("mila")])
        #expect(model.homeCoverage().notices == [.missing(["Mila"])])
    }

    @Test func aCalendarFailingAfterADroppedEventKeepsItsGoodOnes() async {
        let keep = FakeKeep()
        let source = FakeSource()
        source.calendars = [.init(id: "home", name: "Home"), .init(id: "mila", name: "Mila", outcome: .partly)]
        source.events = [dentist("mila")]
        let first = model(source, keep: keep)
        await first.start()
        source.calendars = milaFails
        source.events = []
        time.now = at(14, 40)
        await first.tick()

        #expect(first.events == [dentist("mila")])
        #expect(first.homeCoverage(at: at(14, 40)).notices == [.missing(["Mila"]), .old(["Mila"], asOf: at(14, 35))])

        // And on the first read after a launch.
        let restarted = model(source, keep: keep)
        await restarted.start()
        #expect(restarted.events == [dentist("mila")])
        #expect(!restarted.homeCoverage(at: at(14, 40), only: ["mila"]).isConfirmed)
    }

    @Test func anOutageIntoADayNotReadYetStillSaysFromWhenTheRestIs() async {
        // On the 28th the agenda runs a day past December's page.
        time.now = at(22, 40, day: 19)
        let source = FakeSource()
        source.events = [swimming()]
        let model = model(source)
        await model.start()
        #expect(model.homeCoverage(at: time.now).isConfirmed)

        source.fails = true
        time.now = at(0, 5, day: 20)
        await model.tick()

        #expect(model.homeCoverage(at: time.now).notices == [.missing([]), .old([], asOf: at(22, 40, day: 19))])
    }

    @Test func aClockSetBackReadsAgainAtOnce() async {
        let source = FakeSource()
        let model = model(source)
        await model.start()
        time.now = at(13, 35)
        #expect(!model.homeCoverage(at: time.now).isConfirmed)

        await model.tick()
        #expect(source.asked.count == 2)
        #expect(model.homeCoverage(at: time.now).isConfirmed)

        // After a failure too.
        source.fails = true
        time.now = at(13, 40)
        await model.tick()
        source.fails = false
        time.now = at(12)
        await model.tick()
        #expect(model.homeCoverage(at: time.now).isConfirmed)
    }

    @Test func aMembersCalendarHomeAssistantLeftOutIsMissing() async {
        let family = Family(members: [FamilyMember(name: "Mila", color: 0, picture: .default, calendars: ["mila"])])
        let model = model(FakeSource())
        await model.start()

        #expect(model.homeCoverage(family: family).notices == [.missing(["Mila"])])
    }

    // MARK: Pages

    @Test func aPageIsCheckedOnItsOwnWithNoFetchForHome() async {
        let source = HeldSource()
        let model = model(source)
        let starting = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [])
        await starting.value
        let page = DateInterval(start: at(0, day: 40), end: at(0, day: 47))
        time.now = at(14, 37)

        let browsing = Task { await model.browse(page) }
        await source.waitForFetches(2)
        #expect(model.coverage(of: page, family: Family(), now: at(14, 37)).notices == [.checking])
        #expect(model.homeCoverage(at: at(14, 37)).isConfirmed)
        source.answer(1, with: [])
        await browsing.value

        #expect(model.coverage(of: page, family: Family(), now: at(14, 37)).isConfirmed)
        #expect(source.count == 2)
        // Reading the page didn't make Home's days any newer.
        #expect(model.homeCoverage(at: at(14, 50)).notices == [.old([], asOf: at(14, 35))])
        #expect(model.coverage(of: page, family: Family(), now: at(14, 50)).isConfirmed)
    }

    @Test func aPageThatCannotBeReadSaysSo() async {
        let source = FakeSource()
        let model = model(source)
        await model.start()
        source.fails = true
        let page = DateInterval(start: at(0, day: 40), end: at(0, day: 47))

        await model.browse(page)

        #expect(model.coverage(of: page, family: Family(), now: at(14, 35)).notices == [.unavailable])
        #expect(model.homeCoverage().notices == [.old([], asOf: at(14, 35))])
    }

    @Test func leavingAPageBeforeItIsReadIsNoFailure() async {
        let source = FakeSource()
        let model = model(source)
        await model.start()
        source.hangs = true
        let browsing = Task { await model.browse(DateInterval(start: at(0, day: 40), end: at(0, day: 47))) }
        while source.asked.count < 2 { await Task.yield() }
        browsing.cancel()
        // Back to a page that is loaded: nothing more to read.
        await model.browse(Agenda.range(now: at(14, 35), count: 7, calendar: utc))
        await browsing.value

        #expect(model.homeCoverage().isConfirmed)
        time.now = at(14, 37)
        await model.tick()
        #expect(source.asked.count == 2)
    }

    @Test func aRefreshCutShortIsMadeAgainAtTheNextTick() async {
        let source = FakeSource()
        let model = model(source)
        await model.start()
        source.hangs = true
        time.now = at(14, 40)
        let refresh = Task { await model.tick() }
        while source.asked.count < 2 { await Task.yield() }
        refresh.cancel()
        await refresh.value
        #expect(model.homeCoverage(at: time.now).isConfirmed)

        source.hangs = false
        source.events = [swimming()]
        await model.tick()
        #expect(model.events == [swimming()])
    }

    @Test func aCalendarFailingOnlyOnAPageLeavesHomeConfirmed() async {
        let source = FakeSource()
        source.calendars = bothRead
        let model = model(source)
        await model.start()
        source.calendars = milaFails
        let page = DateInterval(start: at(0, day: 40), end: at(0, day: 47))

        await model.browse(page)

        #expect(model.coverage(of: page, family: Family(), now: at(14, 35)).notices == [.missing(["Mila"])])
        #expect(model.homeCoverage().isConfirmed)
    }

    // MARK: Late answers

    @Test func aLateOlderReadChangesNeitherTheEventsNorTheirTime() async {
        let source = HeldSource()
        let model = model(source)
        let first = Task { await model.start() }
        await source.waitForFetches(1)
        time.now = at(14, 36)
        let second = Task { await model.reload() }
        await source.waitForFetches(2)
        source.answer(1, with: [])
        await second.value

        source.answer(0, with: [swimming()])
        await first.value

        #expect(model.events.isEmpty)
        #expect(model.homeCoverage(at: at(14, 50)).isConfirmed)
        #expect(model.homeCoverage(at: at(14, 51)).notices == [.old([], asOf: at(14, 36))])
    }

    @Test func anotherSourceStartsUncheckedWhateverTheOldOneStillAnswers() async {
        let held = HeldSource()
        let model = model(held)
        let loading = Task { await model.start() }
        await held.waitForFetches(1)
        model.use(source: FakeSource(), requestAccess: { true }, refreshEvery: nil)

        held.answer(0, with: [swimming()])
        await loading.value

        #expect(model.events.isEmpty)
        #expect(model.homeCoverage().notices == [.checking])
    }

    // MARK: Across launches

    @Test func afterARestartOfflineItSaysWhenHomeAssistantLastConfirmed() async {
        let keep = FakeKeep()
        let source = FakeSource()
        source.events = [swimming()]
        await model(source, keep: keep).start()
        time.now = at(16)

        source.fails = true
        let restarted = model(source, keep: keep)
        #expect(restarted.homeCoverage(at: at(16)).notices == [.old([], asOf: at(14, 35))])
        await restarted.start()

        #expect(restarted.events == [swimming()])
        #expect(restarted.homeCoverage(at: at(16)).notices == [.old([], asOf: at(14, 35))])
        source.fails = false
        source.events = []
        await restarted.reload()
        #expect(restarted.homeCoverage(at: at(16)).isConfirmed)
    }

    @Test func writingTheKeptFileAgainDoesNotConfirmAFailedCalendar() async {
        let keep = FakeKeep()
        let source = FakeSource()
        source.calendars = bothRead
        source.events = [swimming(), dentist("mila")]
        let first = model(source, keep: keep)
        await first.start()
        source.calendars = milaFails
        source.events = [swimming()]
        time.now = at(15, 40)
        await first.reload()
        #expect(keep.saves == 2)
        #expect(keep.kept?.savedAt == at(15, 40))
        #expect(keep.kept?.events == [swimming(), dentist("mila")])

        source.fails = true
        let restarted = model(source, keep: keep)
        await restarted.start()

        #expect(restarted.homeCoverage(at: at(15, 40), only: ["mila"]).notices == [.old([], asOf: at(14, 35))])
        #expect(restarted.homeCoverage(at: at(15, 40), only: ["home"]).notices == [.old([], asOf: at(15, 40))])
    }

    @Test func aCalendarFailingOnTheFirstReadKeepsItsKeptEvents() async {
        let keep = FakeKeep()
        let source = FakeSource()
        source.calendars = bothRead
        source.events = [swimming(), dentist("mila")]
        await model(source, keep: keep).start()

        source.calendars = milaFails
        source.events = [swimming()]
        time.now = at(16)
        let restarted = model(source, keep: keep)
        await restarted.start()

        #expect(restarted.events == [swimming(), dentist("mila")])
        #expect(restarted.homeCoverage(at: at(16)).notices == [.old(["Mila"], asOf: at(14, 35))])
    }

    @Test func aCalendarNotConfirmedForAWeekIsNoLongerShownFromTheKeptFile() {
        var ledger = CalendarLedger(entries: [
            .init(id: "home", name: "Home", spans: [.init(range: home(), readAt: at(14))]),
            .init(id: "mila", name: "Mila", spans: [.init(range: home(), readAt: at(14, day: -8))]),
        ])
        let kept = { KeptEvents(owner: "ha1", savedAt: at(14), range: home(), events: [swimming(), self.dentist("mila")], calendars: ledger) }

        let old = model(FakeSource(), keep: FakeKeep(kept()))
        #expect(old.events == [swimming()])
        #expect(!old.homeCoverage(only: ["mila"]).isConfirmed)

        ledger.entries[1].spans[0].readAt = at(14, day: -6)
        #expect(model(FakeSource(), keep: FakeKeep(kept())).events.count == 2)
    }

    @Test func eventsKeptByAnEarlierVersionShowWithoutATime() async {
        let source = FakeSource()
        source.fails = true
        let kept = KeptEvents(owner: "ha1", savedAt: at(13, 35), range: home(), events: [swimming()])
        let model = model(source, keep: FakeKeep(kept))

        await model.start()

        #expect(model.events == [swimming()])
        #expect(model.homeCoverage().notices == [.old([], asOf: nil)])
    }
}
