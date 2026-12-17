import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Records what it was asked for and answers with fixed events, or fails.
private final class FakeSource: CalendarSource, @unchecked Sendable {
    var events: [CalendarEvent] = []
    var fails = false
    var error: Error = CocoaError(.fileReadUnknown)
    private(set) var asked: [DateInterval] = []

    func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        asked.append(interval)
        if fails { throw error }
        return events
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

    func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        await withCheckedContinuation { continuation in
            lock.withLock {
                ranges.append(interval)
                held.append(continuation)
            }
        }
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

    @Test func saysWhetherAnythingHasBeenReadYet() async {
        // Home mustn't call the calendars clear before it has read them.
        let source = FakeSource()
        source.fails = true
        let model = CalendarModel(
            source: source, requestAccess: { true }, calendar: utc, now: { at(14, 35) }
        )
        #expect(!model.hasLoaded)

        await model.start()
        #expect(!model.hasLoaded)

        source.fails = false
        await model.reload()
        #expect(model.hasLoaded)

        // A failure after a good read keeps what was read.
        source.fails = true
        await model.reload()
        #expect(model.hasLoaded)

        // Another source starts from nothing.
        model.use(source: FakeSource(), requestAccess: { true }, refreshEvery: nil)
        #expect(!model.hasLoaded)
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
        #expect(!model.hasLoaded)

        let start = Task { await model.start() }
        await source.waitForFetches(1)
        source.answer(0, with: [])
        await start.value

        #expect(model.events.isEmpty)
        #expect(model.hasLoaded)
    }

    @Test func keepsHomesEventsAfterAGoodRead() async {
        let source = FakeSource()
        source.events = [swimming(), nextPage()]
        let keep = FakeKeep()
        let model = model(source, keep: keep)

        await model.start()

        #expect(keep.kept == KeptEvents(owner: "ha1", savedAt: at(14, 35), range: home(), events: [swimming()]))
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
        #expect(!model.hasLoaded)
    }

    @Test func aSourceWithNothingKeptStartsEmpty() {
        let model = CalendarModel(source: FakeSource(), requestAccess: { true }, calendar: utc, now: { at(14, 35) })
        model.use(source: FakeSource(), requestAccess: { true }, refreshEvery: nil)

        #expect(model.events.isEmpty)
    }
}
