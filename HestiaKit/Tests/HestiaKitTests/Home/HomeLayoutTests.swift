import Foundation
import Testing
@testable import HestiaKit

private let pink = EventColor(red: 0.9, green: 0.2, blue: 0.5)

private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> CalendarEvent {
    CalendarEvent(id: title, title: title, start: start, end: end, isAllDay: allDay, calendarID: "home", color: pink)
}

struct HomeLeadTests {
    @Test func anEventGoingOnSaysHowLongIsLeft() {
        let carving = event("Pumpkin carving", at(16), at(18))
        #expect(HomeLayout.lead(carving, now: at(17, 40), calendar: utc) == .now(left: HomeDuration(hours: 0, minutes: 20)))
    }

    @Test func anEventLaterTodaySaysHowSoon() {
        let swim = event("Swimming", at(16, 30), at(17, 30))
        #expect(HomeLayout.lead(swim, now: at(14, 30), calendar: utc) == .soon(in: HomeDuration(hours: 2, minutes: 0)))
    }

    @Test func tomorrowAndLaterSayTheTime() {
        let piano = event("Piano", at(9, day: 1), at(10, day: 1))
        let market = event("Market", at(10, day: 3), at(12, day: 3))
        #expect(HomeLayout.lead(piano, now: at(14, 30), calendar: utc) == .tomorrow(at: at(9, day: 1)))
        #expect(HomeLayout.lead(market, now: at(14, 30), calendar: utc) == .later(at: at(10, day: 3)))
    }

    @Test(arguments: [(Int, Int, Int)]([
        // Seconds count as a whole minute, never "0 min".
        (20, 0, 1),
        (60, 0, 1),
        (61, 0, 2),
        (59 * 60, 0, 59),
        (60 * 60, 1, 0),
        (95 * 60, 1, 35),
        (179 * 60, 2, 59),
        // From three hours on, whole hours, rounded.
        (3 * 3600, 3, 0),
        (3 * 3600 + 29 * 60, 3, 0),
        (3 * 3600 + 30 * 60, 4, 0),
    ]))
    func durationsRound(seconds: Int, hours: Int, minutes: Int) {
        #expect(HomeLayout.duration(TimeInterval(seconds)) == HomeDuration(hours: hours, minutes: minutes))
    }
}

struct HomeTimelineTests {
    private func today(_ events: [CalendarEvent], now: Date) -> AgendaDay {
        Agenda.days(events, now: now, count: 1, calendar: utc)[0]
    }

    @Test func placesEventsAndNowOnTheHoursFromThreeToTwentyOne() {
        let day = today([event("Dentist", at(9), at(12)), event("Carving", at(16), at(18))], now: at(17, 40))

        let line = HomeLayout.timeline(day, now: at(17, 40), calendar: utc)

        #expect(line.pills.map(\.id) == ["Dentist", "Carving"])
        #expect(line.pills[0].start == 6.0 / 18)
        #expect(line.pills[0].end == 9.0 / 18)
        #expect(line.pills[0].isOver)
        #expect(!line.pills[1].isOver)
        #expect(close(line.now, (14.0 + 40.0 / 60) / 18))
        #expect(line.lanes == 1)
    }

    @Test func clipsEventsToTheWindowAndDropsThoseOutside() {
        let day = today([
            event("Early swim", at(2), at(4)),
            event("Night out", at(20), at(2, day: 1)),
            event("Way too early", at(0, 30), at(2, 30)),
            event("All day", at(0), at(0, day: 1), allDay: true),
        ], now: at(10))

        let line = HomeLayout.timeline(day, now: at(10), calendar: utc)

        #expect(line.pills.map(\.id) == ["Early swim", "Night out"])
        #expect(line.pills[0].start == 0)
        #expect(line.pills[1].end == 1)
    }

    @Test func overlappingEventsTakeLanesUpToThree() {
        let day = today([
            event("Football", at(18), at(19)),
            event("Parents", at(18, 30), at(19, 30)),
            event("Choir", at(18, 45), at(20, 15)),
            event("Late", at(19), at(20)),
            event("After", at(20, 30), at(21)),
        ], now: at(9))

        let line = HomeLayout.timeline(day, now: at(9), calendar: utc)

        #expect(line.lanes == 3)
        #expect(line.pills.map(\.lane) == [0, 1, 2, 0, 0])
    }

    @Test func aShortEventStillTakesRoomForItsPill() {
        // Ten minutes apart, but each pill is drawn at least half an hour wide.
        let day = today([event("Call", at(9), at(9, 5)), event("Call 2", at(9, 15), at(9, 20))], now: at(8))

        let line = HomeLayout.timeline(day, now: at(8), calendar: utc)

        #expect(line.pills.map(\.lane) == [0, 1])
    }

    @Test func nowIsLeftOutOnAnotherDayOrOutsideTheWindow() {
        let tomorrow = Agenda.days([], from: at(0, day: 1), count: 1, now: at(14), calendar: utc)[0]
        #expect(HomeLayout.timeline(tomorrow, now: at(14), calendar: utc).now == nil)
        #expect(HomeLayout.timeline(today([], now: at(22)), now: at(22), calendar: utc).now == nil)
        #expect(HomeLayout.timeline(today([], now: at(2)), now: at(2), calendar: utc).now == nil)
    }

    @Test func hoursNearNowGiveWayToItsLabel() {
        let line = HomeLayout.timeline(today([], now: at(17, 40)), now: at(17, 40), calendar: utc)

        #expect(line.ticks.map(\.hour) == [3, 6, 9, 12, 15, 18, 21])
        #expect(line.ticks.filter(\.isHidden).map(\.hour) == [18])
        #expect(line.ticks[1].position == 3.0 / 18)
    }
}

struct HomeCardTimelineTests {
    private func days(_ events: [CalendarEvent], now: Date) -> [AgendaDay] {
        Agenda.days(events, now: now, count: 2, calendar: utc)
    }

    @Test func marksOnlyTodaysEvents() {
        let swim = event("Swimming", at(16, 30), at(17, 30))
        let capoeira = event("Capoeira", at(19, day: 1), at(20, day: 1))

        let today = HomeLayout.cardTimeline(days([swim, capoeira], now: at(14)), now: at(14), calendar: utc)
        #expect(today.pills.map(\.id) == ["Swimming"])

        let dentist = event("Dentist", at(9), at(10))
        let tomorrow = HomeLayout.cardTimeline(days([dentist, capoeira], now: at(14)), now: at(14), calendar: utc)
        #expect(tomorrow.pills.map(\.id) == ["Dentist"])
        #expect(close(tomorrow.now, 11.0 / 18))
    }

    @Test func drawsAnEmptyTodayWithoutItsDay() {
        let tomorrow = Agenda.days(
            [event("Capoeira", at(19, day: 1), at(20, day: 1))], from: at(0, day: 1), count: 1, now: at(14), calendar: utc
        )

        let line = HomeLayout.cardTimeline(tomorrow, now: at(14), calendar: utc)

        #expect(line.pills.isEmpty)
        #expect(close(line.now, 11.0 / 18))
    }
}

struct HomeHoursTests {
    private func hour(_ h: Int, _ temperature: Double, _ condition: WeatherCondition = .cloudy, chance: Double? = nil) -> HourForecast {
        HourForecast(date: at(h), temperature: temperature, condition: condition, precipitationChance: chance)
    }

    @Test func groupsHoursInStepsAndKeepsTheWettest() {
        let hours = [
            hour(19, 12), hour(20, 12, chance: 0.3),
            hour(21, 12), hour(22, 11, .rain, chance: 0.7),
            hour(23, 11),
        ]

        let columns = HomeLayout.columns(hours, step: 2, count: 6)

        #expect(columns.map(\.date) == [at(19), at(21), at(23)])
        #expect(columns.map(\.temperature) == [12, 12, 11])
        #expect(columns.map(\.isWet) == [false, true, false])
        #expect(columns[0].precipitationChance == 0.3)
        #expect(columns[1].precipitationChance == 0.7)
        // A wet column shows the wet hour's sky.
        #expect(columns[1].condition == .rain)
        #expect(columns[0].condition == .cloudy)
    }

    @Test func stopsAtCount() {
        let hours = (0..<24).map { hour($0, Double($0)) }
        #expect(HomeLayout.columns(hours, step: 2, count: 6).count == 6)
        #expect(HomeLayout.columns([], step: 2, count: 6).isEmpty)
    }

    @Test func curveSpansTheStripInsideItsInset() {
        let points = HomeLayout.curve([10, 12, 8, 11], inset: 0.2)

        #expect(points.count == 4)
        #expect(close(points[2], 0.2))
        #expect(close(points[1], 0.8))
        #expect(close(points[0], 0.5))
    }

    @Test func aFlatOrMissingCurveSitsInTheMiddle() {
        #expect(HomeLayout.curve([7, 7, 7]) == [0.5, 0.5, 0.5])
        #expect(HomeLayout.curve([]).isEmpty)
    }
}

private func close(_ value: Double?, _ expected: Double) -> Bool {
    guard let value else { return false }
    return abs(value - expected) < 1e-9
}

struct HomeAgendaTests {
    @Test func anEventOnNowSaysNowOnlyInTodaysRow() {
        // 22:00 to 02:00 shows on today and tomorrow; at 23:00 it is on now.
        let party = event("Party", at(22), at(2, day: 1))
        let days = Agenda.days([party], now: at(23), count: 2, calendar: utc)

        #expect(HomeLayout.isNow(days[0].timed[0], on: days[0], now: at(23), calendar: utc))
        #expect(!HomeLayout.isNow(days[1].timed[0], on: days[1], now: at(23), calendar: utc))
        #expect(!HomeLayout.isNow(days[0].timed[0], on: days[0], now: at(21), calendar: utc))
    }

    @Test func theDaysAreFreeOnlyWithNoEventsAtAll() {
        let birthday = event("Birthday", at(0, day: 1), at(0, day: 2), allDay: true)
        let swim = event("Swim", at(16), at(17))

        #expect(HomeLayout.isFree(Agenda.days([], now: at(9), count: 3, calendar: utc)))
        // All-day events don't make a next event, but the days aren't free.
        #expect(!HomeLayout.isFree(Agenda.days([birthday], now: at(9), count: 3, calendar: utc)))
        #expect(!HomeLayout.isFree(Agenda.days([swim], now: at(9), count: 3, calendar: utc)))
    }
}

/// Paper's Home lists fit a few rows: finished events give way first (#80).
struct HomeTrimmedDayTests {
    private let events = [
        event("Bins", at(0), at(0, day: 1), allDay: true),
        event("School", at(8), at(9)),
        event("Dentist", at(10), at(11)),
        event("Swimming", at(16), at(17)),
        event("Dinner", at(19), at(20)),
    ]

    private func titles(_ limit: Int) -> [String] {
        let day = Agenda.days(events, now: at(14), count: 1, calendar: utc)[0]
        let trimmed = HomeLayout.trimmed(day, limit: limit)
        return (trimmed.allDay + trimmed.timed.map(\.event)).map(\.title)
    }

    @Test func aDayThatFitsIsLeftAlone() {
        #expect(titles(5) == ["Bins", "School", "Dentist", "Swimming", "Dinner"])
    }

    @Test func theEarliestFinishedEventsGoFirst() {
        #expect(titles(4) == ["Bins", "Dentist", "Swimming", "Dinner"])
        #expect(titles(3) == ["Bins", "Swimming", "Dinner"])
    }

    @Test func thenTheLatestToComeAreCut() {
        #expect(titles(2) == ["Bins", "Swimming"])
        #expect(titles(1) == ["Bins"])
        #expect(titles(0) == [])
    }
}

/// Today's list opens at the current or next event (#84).
struct HomeScrollTargetTests {
    private func days(_ events: [CalendarEvent], now: Date) -> [AgendaDay] {
        Agenda.days(events, now: now, count: 3, calendar: utc)
    }

    @Test func nothingOverStaysAtTheTop() {
        let swim = event("Swimming", at(16), at(17))
        #expect(HomeLayout.scrollTarget(days([swim], now: at(9))) == nil)
    }

    @Test func anEmptyTodayStaysAtTheTop() {
        #expect(HomeLayout.scrollTarget(days([], now: at(9))) == nil)
        #expect(HomeLayout.scrollTarget([]) == nil)
    }

    @Test func pastEventsGiveWayToTheOneOn() {
        let school = event("School", at(8), at(9))
        let swim = event("Swimming", at(16), at(17))
        let dinner = event("Dinner", at(19), at(20))
        #expect(HomeLayout.scrollTarget(days([school, swim, dinner], now: at(16, 30))) == .row(day: at(0), id: "Swimming"))
    }

    @Test func pastEventsGiveWayToTheNextOne() {
        let school = event("School", at(8), at(9))
        let dinner = event("Dinner", at(19), at(20))
        #expect(HomeLayout.scrollTarget(days([school, dinner], now: at(14))) == .row(day: at(0), id: "Dinner"))
    }

    @Test func aDayThatIsOverOpensAtItsEnd() {
        let school = event("School", at(8), at(9))
        let lunch = event("Lunch", at(13), at(14))
        #expect(HomeLayout.scrollTarget(days([school, lunch], now: at(21))) == .endOfToday)
    }
}

/// All-day events still apply, so the list never opens below them.
struct HomeAllDayOpeningTests {
    private let birthday = event("Birthday", at(0), at(0, day: 1), allDay: true)
    private let school = event("School", at(8), at(9))
    private let dinner = event("Dinner", at(19), at(20))

    private func days(now: Date) -> [AgendaDay] {
        Agenda.days([birthday, school, dinner], now: now, count: 1, calendar: utc)
    }

    @Test func theListOpensAtTheAllDayRowsOnceSomethingIsOver() {
        #expect(HomeLayout.scrollTarget(days(now: at(10))) == .allDay(finished: 1))
        // Another one finished: it moves above them, and the list opens anew.
        #expect(HomeLayout.scrollTarget(days(now: at(21))) == .allDay(finished: 2))
        #expect(HomeLayout.scrollTarget(days(now: at(7))) == nil)
    }

    @Test func theRowsAboveTheOpeningPlaceAreTheFinishedOnes() {
        let shown = HomeLayout.from(.allDay(finished: 1), in: days(now: at(10)))
        #expect(shown.first?.allDay.map(\.id) == ["Birthday"])
        #expect(shown.first?.timed.map(\.id) == ["Dinner"])
    }
}

/// The temperature beside the clock takes a weather tone (#84).
struct HomeTemperatureToneTests {
    @Test(arguments: [(-10.0, HomeTemperatureTone.cool), (6, .cool), (14.4, .cool), (14.6, .warm), (28, .warm)])
    func toneFollowsTheRoundedDegrees(celsius: Double, tone: HomeTemperatureTone) {
        #expect(HomeLayout.tone(celsius: celsius) == tone)
    }
}

struct HomeListDaysTests {
    private let school = event("School", at(8), at(9))
    private let swim = event("Swimming", at(16), at(17))
    private let piano = event("Piano", at(9, day: 1), at(10, day: 1))
    private let market = event("Market", at(10, day: 2), at(12, day: 2))

    private var days: [AgendaDay] {
        Agenda.days([school, swim, piano, market], now: at(14), count: 3, calendar: utc)
    }

    @Test func tomorrowHasItsOwnCardSoTheListSkipsIt() {
        #expect(HomeLayout.listDays(days).map(\.day) == [at(0), at(0, day: 2)])
        #expect(HomeLayout.tomorrow(days)?.day == at(0, day: 1))
        #expect(HomeLayout.tomorrow([]) == nil)
    }

    @Test func aListOpenedAtARowStartsThere() {
        let shown = HomeLayout.from(.row(day: at(0), id: "Swimming"), in: days)
        #expect(shown.first?.timed.map(\.id) == ["Swimming"])
        #expect(shown.count == 3)
    }

    @Test func aListOpenedAtTheEndOfTodayKeepsTheDaysAfter() {
        let over = Agenda.days([school, piano], now: at(21), count: 3, calendar: utc)
        let shown = HomeLayout.from(.endOfToday, in: over)
        #expect(shown.map(\.day) == over.map(\.day))
        #expect(shown.first?.timed.isEmpty == true)
        #expect(HomeLayout.from(nil, in: days) == days)
    }
}

struct HomeOverlapOpeningTests {
    @Test func aFinishedEventInsideOneStillOnGoesAboveTheOpeningPlace() {
        let fair = event("Fair", at(8), at(17))
        let call = event("Call", at(9), at(10))
        let day = Agenda.days([fair, call], now: at(11), count: 1, calendar: utc)

        #expect(HomeLayout.scrollTarget(day) == .row(day: at(0), id: "Fair"))
        #expect(HomeLayout.finished(day[0]).map(\.id) == ["Call"])
        #expect(HomeLayout.unfinished(day[0]).map(\.id) == ["Fair"])
    }
}
