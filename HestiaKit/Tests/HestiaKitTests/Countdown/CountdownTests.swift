import Foundation
import Testing
@testable import HestiaKit

struct CountdownTests {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func moment(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private let christmas = CountdownDay(year: 2026, month: 12, day: 25)

    @Test func countsWholeDays() {
        let calendar = calendar("Europe/Belgrade")
        let countdown = Countdown(title: "Christmas", day: christmas)
        #expect(countdown.daysLeft(now: moment(2026, 12, 15, 14, in: calendar), calendar: calendar) == 10)
    }

    @Test func theDayItselfIsZeroAtAnyHour() {
        let calendar = calendar("Europe/Belgrade")
        let countdown = Countdown(title: "Christmas", day: christmas)
        #expect(countdown.daysLeft(now: moment(2026, 12, 25, 0, 1, in: calendar), calendar: calendar) == 0)
        #expect(countdown.daysLeft(now: moment(2026, 12, 25, 23, 59, in: calendar), calendar: calendar) == 0)
    }

    @Test func lateEveningBeforeIsOneDay() {
        let calendar = calendar("Europe/Belgrade")
        let countdown = Countdown(title: "Christmas", day: christmas)
        #expect(countdown.daysLeft(now: moment(2026, 12, 24, 23, 59, in: calendar), calendar: calendar) == 1)
    }

    @Test func pastDaysAreNegative() {
        let calendar = calendar("Europe/Belgrade")
        let countdown = Countdown(title: "Christmas", day: christmas)
        #expect(countdown.daysLeft(now: moment(2026, 12, 26, 8, in: calendar), calendar: calendar) == -1)
    }

    @Test func theSameInstantIsAnotherDayInAnotherZone() {
        // 23:30 in Belgrade on the 24th is already the 25th in Auckland.
        let belgrade = calendar("Europe/Belgrade")
        let auckland = calendar("Pacific/Auckland")
        let instant = moment(2026, 12, 24, 23, 30, in: belgrade)
        let countdown = Countdown(title: "Christmas", day: christmas)
        #expect(countdown.daysLeft(now: instant, calendar: belgrade) == 1)
        #expect(countdown.daysLeft(now: instant, calendar: auckland) == 0)
    }

    @Test func daylightSavingDoesNotShiftTheCount() {
        // Clocks go forward in Europe on 29 March 2026.
        let calendar = calendar("Europe/Belgrade")
        let countdown = Countdown(title: "Easter", day: CountdownDay(year: 2026, month: 4, day: 5))
        #expect(countdown.daysLeft(now: moment(2026, 3, 28, 23, 30, in: calendar), calendar: calendar) == 8)
        #expect(countdown.daysLeft(now: moment(2026, 3, 29, 0, 30, in: calendar), calendar: calendar) == 7)
    }

    @Test func aDayThatDoesNotExistHasNoCount() {
        let calendar = calendar("Europe/Belgrade")
        let countdown = Countdown(title: "?", day: CountdownDay(year: 2026, month: 2, day: 31))
        #expect(countdown.daysLeft(now: .now, calendar: calendar) == nil)
    }

    @Test func upcomingIsNearestFirstAndHidesThePast() {
        let calendar = calendar("Europe/Belgrade")
        let now = moment(2026, 12, 15, 9, in: calendar)
        let list = [
            Countdown(title: "Later", day: CountdownDay(year: 2027, month: 1, day: 10)),
            Countdown(title: "Past", day: CountdownDay(year: 2026, month: 12, day: 14)),
            Countdown(title: "Today", day: CountdownDay(year: 2026, month: 12, day: 15)),
            Countdown(title: "Soon", day: CountdownDay(year: 2026, month: 12, day: 24)),
        ]
        let upcoming = Countdowns.upcoming(list, now: now, calendar: calendar)
        #expect(upcoming.map(\.countdown.title) == ["Today", "Soon", "Later"])
        #expect(upcoming.map(\.daysLeft) == [0, 9, 26])
    }

    @Test func sameDayKeepsSettingsOrder() {
        let calendar = calendar("Europe/Belgrade")
        let now = moment(2026, 12, 15, 9, in: calendar)
        let list = [
            Countdown(title: "B", day: christmas),
            Countdown(title: "A", day: christmas),
        ]
        #expect(Countdowns.upcoming(list, now: now, calendar: calendar).map(\.countdown.title) == ["B", "A"])
    }

    @Test func nothingUpcomingWhenEmptyOrAllPast() {
        let calendar = calendar("Europe/Belgrade")
        let now = moment(2026, 12, 15, 9, in: calendar)
        #expect(Countdowns.upcoming([], now: now, calendar: calendar).isEmpty)
        let past = [Countdown(title: "Past", day: CountdownDay(year: 2020, month: 1, day: 1))]
        #expect(Countdowns.upcoming(past, now: now, calendar: calendar).isEmpty)
    }

    @Test func validationTrimsCutsAndDropsBadEntries() {
        let long = String(repeating: "x", count: 100)
        let id = UUID()
        let list = [
            Countdown(id: id, title: "  Trip  ", day: christmas, emoji: "✈️🎉"),
            Countdown(id: id, title: "Repeat", day: christmas),
            Countdown(title: "   ", day: christmas),
            Countdown(title: "Bad day", day: CountdownDay(year: 2026, month: 2, day: 30)),
            Countdown(title: long, day: christmas, emoji: "  "),
        ]
        let valid = Countdowns.validated(list)
        #expect(valid.count == 2)
        #expect(valid[0].title == "Trip")
        #expect(valid[0].emoji == "✈️")
        #expect(valid[1].title.count == Countdown.maxTitleLength)
        #expect(valid[1].emoji == nil)
    }

    @Test func settingsListsThemByDateAndKeepsTheOrderOfTies() {
        let list = [
            Countdown(title: "late", day: CountdownDay(year: 2027, month: 1, day: 2)),
            Countdown(title: "tie one", day: christmas), Countdown(title: "tie two", day: christmas),
            Countdown(title: "early", day: CountdownDay(year: 2025, month: 1, day: 2)),
        ]
        #expect(Countdowns.byDate(list).map(\.title) == ["early", "tie one", "tie two", "late"])
    }

    @Test func validationKeepsAtMostMaxCount() {
        let list = (0..<30).map { Countdown(title: "n\($0)", day: christmas) }
        #expect(Countdowns.validated(list).count == Countdown.maxCount)
    }

    @Test func theIPadsOwnCalendarDoesNotChangeTheDay() {
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = TimeZone(identifier: "Europe/Belgrade")!
        let belgrade = calendar("Europe/Belgrade")
        let now = moment(2026, 12, 15, 14, in: belgrade)
        let countdown = Countdown(title: "Christmas", day: christmas)

        #expect(countdown.daysLeft(now: now, calendar: hebrew) == 10)
        #expect(CountdownDay(moment(2026, 12, 25, 9, in: belgrade), calendar: hebrew) == christmas)
        #expect(Countdowns.validated([countdown]).count == 1)
    }
}
