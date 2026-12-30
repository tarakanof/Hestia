import Foundation
import Testing
@testable import HestiaKit

/// `count` hourly forecasts from `start` (hours after 2026-12-08 00:00 UTC),
/// changed hour by hour by `change`.
private func forecast(
    from start: Int, count: Int, change: (Int, inout HourForecast) -> Void = { _, _ in }
) -> [HourForecast] {
    (start..<(start + count)).map { offset in
        var hour = HourForecast(date: at(offset), temperature: 6, condition: .cloudy, precipitationChance: 0.1)
        change(offset, &hour)
        return hour
    }
}

/// The parts of a day, today unless said otherwise.
private func periods(_ weather: WeatherReport, now: Date, day: Int = 0, calendar: Calendar = utc) -> [WeatherPeriod] {
    let timeline = WeatherTimeline(weather, now: now, calendar: calendar)
    return timeline.days.first { $0.index == day }.map { timeline.parts(of: $0, calendar: calendar) } ?? []
}

private func week() -> [DayForecast] {
    (0..<7).map { DayForecast(date: at(0, day: $0), high: 9, low: 1, condition: .cloudy) }
}

struct WeatherPeriodTests {
    @Test func todayLeavesOutThePartsAlreadyOver() {
        let parts = periods(report(hours: forecast(from: 14, count: 24)), now: at(14, 35))
        #expect(parts.map(\.part) == [.afternoon, .evening, .night])
        #expect(parts.map(\.isUnderway) == [true, false, false])
        #expect(parts.map(\.window) == [
            DateInterval(start: at(14, 35), end: at(18)), DateInterval(start: at(18), end: at(0, day: 1)),
            DateInterval(start: at(0, day: 1), end: at(6, day: 1)),
        ])
        #expect(periods(report(hours: forecast(from: 14, count: 24)), now: at(18)).map(\.part) == [.evening, .night])
    }

    /// Both nights of today: the one underway and the one after it.
    @Test func inTheSmallHoursTheNightUnderwayComesFirst() {
        let parts = periods(report(hours: forecast(from: 2, count: 48), fetchedAt: at(2)), now: at(2))
        #expect(parts.map(\.part) == [.night, .morning, .afternoon, .evening, .night])
        #expect(Set(parts.map(\.id)).count == 5)
    }

    @Test func anotherDayHasFourPartsAndEndsWithItsNight() {
        let parts = periods(report(hours: forecast(from: 14, count: 72), days: week()), now: at(14, 35), day: 1)
        #expect(parts.map(\.part) == [.morning, .afternoon, .evening, .night])
        #expect(parts.map(\.window.start) == [at(6, day: 1), at(12, day: 1), at(18, day: 1), at(0, day: 2)])
        #expect(parts.allSatisfy { !$0.isUnderway && $0.forecast != nil })
    }

    @Test func eachTakesItsOwnHours() throws {
        let hours = forecast(from: 14, count: 24) { offset, hour in hour.temperature = Double(offset) }
        let parts = periods(report(hours: hours), now: at(14, 35))

        let afternoon = try #require(parts[0].forecast)
        #expect(afternoon.low == 14 && afternoon.high == 17)
        #expect(afternoon.known == DateInterval(start: at(14, 35), end: at(18)))
        let night = try #require(parts[2].forecast)
        #expect(night.low == 24 && night.high == 29 && night.hours.count == 6)
    }

    /// By the wall clock, on a day of 25 hours too.
    @Test func thePartsKeepTheirHoursWhenTheClocksChange() throws {
        var belgrade = Calendar(identifier: .gregorian)
        belgrade.timeZone = try #require(TimeZone(identifier: "Europe/Belgrade"))
        let now = try #require(belgrade.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 1)))
        let hours = (0..<40).map { HourForecast(date: now.addingTimeInterval(Double($0) * 3600), temperature: 9, condition: .clear) }
        let parts = periods(report(hours: hours, fetchedAt: now), now: now, calendar: belgrade)
        #expect(parts.map { belgrade.component(.hour, from: $0.window.end) } == [6, 12, 18, 0, 6])
        #expect(parts[0].forecast?.hours.count == 6)
    }

    // MARK: What isn't known

    @Test func aPartWithoutHoursHasNoForecast() {
        // The source's hours stop at 19:00.
        let parts = periods(report(hours: forecast(from: 14, count: 5)), now: at(14, 35))
        #expect(parts.map { $0.forecast != nil } == [true, true, false])
        // The evening speaks only for the hour it knows.
        #expect(parts[1].forecast?.known == DateInterval(start: at(18), end: at(19)))
    }

    @Test func aDayWithTooFewHoursIsLeftToItsSummary() {
        // To 10:00 tomorrow: four hours of its morning. The night before them
        // is today's.
        let few = report(hours: forecast(from: 14, count: 20), days: week())
        #expect(periods(few, now: at(14, 35), day: 1).isEmpty)
        #expect(periods(few, now: at(14, 35), day: 3).isEmpty)
        #expect(!periods(few, now: at(14, 35)).isEmpty)
        let enough = report(hours: forecast(from: 14, count: 22), days: week())
        #expect(periods(enough, now: at(14, 35), day: 1).map { $0.forecast != nil } == [true, false, false, false])
        #expect(periods(report(days: week()), now: at(14, 35)).isEmpty)
    }

    /// Hours missing in the middle: it rains, but nobody knows since when.
    @Test func aGapLeavesTheTimeOfTheRainOpen() throws {
        let hours = forecast(from: 18, count: 6) { offset, hour in
            if offset >= 21 { hour.condition = .rain }
        }.filter { $0.date != at(20) }
        let evening = try #require(periods(report(hours: hours, fetchedAt: at(18)), now: at(18))[0].forecast)
        #expect(evening.falls.map(\.start) == [nil] && evening.falls.map(\.end) == [nil])
    }

    // MARK: Rain and snow

    @Test func dryWhenNoHourIsWet() throws {
        let hours = forecast(from: 14, count: 4) { offset, hour in
            hour.precipitationChance = 0.4
            hour.precipitationAmount = 0
            hour.condition = offset == 15 ? .partlyCloudy : .cloudy
        }
        let afternoon = try #require(periods(report(hours: hours), now: at(14, 35))[0].forecast)
        #expect(afternoon.falls.isEmpty)
        #expect(afternoon.condition == .cloudy)
    }

    @Test func rainSaysWhenHowMuchAndHowLikely() throws {
        let hours = forecast(from: 18, count: 6) { offset, hour in
            guard (20...22).contains(offset) else { return }
            hour.condition = .rain
            hour.precipitationChance = [20: 0.7, 21: 0.8, 22: 0.55][offset]
            hour.precipitationAmount = 0.8
        }
        let evening = try #require(periods(report(hours: hours, fetchedAt: at(18)), now: at(18))[0].forecast)
        #expect(evening.condition == .rain)
        let rain = try #require(evening.falls.first)
        #expect(evening.falls.count == 1 && rain.kind == .rain)
        #expect(rain.start == at(20) && rain.end == at(23))
        let amount = try #require(rain.amount)
        #expect(rain.chance == 0.8 && abs(amount - 2.4) < 0.001)
    }

    @Test func rainAllThroughHasNoTimes() throws {
        let hours = forecast(from: 18, count: 12) { _, hour in hour.condition = .rain }
        let evening = try #require(periods(report(hours: hours, fetchedAt: at(18)), now: at(18))[0].forecast)
        #expect(evening.falls == [.init(kind: .rain, start: nil, end: nil, amount: nil, chance: 0.1)])
    }

    @Test func rainTurningToSnowIsTwoSpells() throws {
        let hours = forecast(from: 18, count: 6) { offset, hour in
            hour.condition = offset < 21 ? .rain : .snow
            hour.precipitationAmount = 1
        }
        let evening = try #require(periods(report(hours: hours, fetchedAt: at(18)), now: at(18))[0].forecast)
        #expect(evening.falls.map(\.kind) == [.rain, .snow])
        #expect(evening.falls.map(\.end) == [at(21), nil] && evening.falls.map(\.start) == [nil, at(21)])
        #expect(evening.falls.map(\.amount) == [3, 3])
        #expect(evening.note.boots && evening.note.rainGear != nil)
    }

    /// The reading says it rains, the hour underway doesn't: it rains now.
    @Test func whatFallsNowCountsForThePartUnderway() throws {
        let wet = WeatherNow(temperature: 6, condition: .drizzle)
        let weather = report(now: wet, hours: forecast(from: 14, count: 24))
        let parts = periods(weather, now: at(14, 35))
        // The dry hour's 10% isn't the chance of what already falls.
        #expect(parts[0].forecast?.falls == [.init(kind: .rain, start: nil, end: at(15), amount: nil, chance: nil)])
        #expect(parts[0].forecast?.hours.first?.precipitationChance == nil)
        #expect(parts[0].forecast?.condition == .drizzle)
        #expect(parts[1].forecast?.falls.isEmpty == true)
        // An old reading isn't the weather now.
        #expect(periods(weather, now: at(15, 35))[0].forecast?.falls.isEmpty == true)
    }

    /// Four hours known with a gap between them aren't six.
    @Test func missingHoursBetweenDoNotCount() {
        let hours = forecast(from: 6, count: 6).filter { ![at(8), at(9)].contains($0.date) }.map { hour in
            var hour = hour
            hour.date += 86400
            return hour
        }
        #expect(periods(report(hours: hours, days: week()), now: at(14, 35), day: 1).isEmpty)
    }

    @Test func aDayWithoutASummaryIsOutlinedByItsHours() throws {
        let hours = forecast(from: 14, count: 40) { offset, hour in
            hour.temperature = Double(offset % 24)
            hour.precipitationAmount = 0.5
        }
        let days = WeatherTimeline(report(hours: hours), now: at(14, 35), calendar: utc).days
        // Today's hours to come; all of tomorrow; the day after only to 06.
        #expect(days[0].outline?.high == 23 && days[0].outline?.low == 14 && days[0].outline?.precipitationAmount == 5)
        #expect(days[1].outline?.high == 23 && days[1].outline?.low == 0 && days[1].outline?.precipitationAmount == 12)
        #expect(days.dropFirst(2).allSatisfy { $0.outline == nil })
        #expect(days.allSatisfy { $0.summary == nil })
        // The source's own summary comes first.
        #expect(WeatherTimeline(report(hours: hours, days: week()), now: at(14, 35), calendar: utc).days[1].outline == week()[1])
    }

    /// A source may begin with the next hour, during the day's first hour too.
    @Test func todayIsOutlinedAfterMidnightFromTheNextHour() {
        let days = WeatherTimeline(report(hours: forecast(from: 1, count: 23)), now: at(0, 30), calendar: utc).days

        #expect(days[0].outline != nil)
    }

    @Test func theWorstWetSkyNamesThePart() throws {
        let hours = forecast(from: 18, count: 6) { offset, hour in
            hour.condition = offset == 21 ? .thunderstorm : .drizzle
        }
        #expect(periods(report(hours: hours), now: at(18))[0].forecast?.condition == .thunderstorm)
    }

    @Test func aHighChanceUnderCloudsIsRainOrSnow() throws {
        let hours = forecast(from: 18, count: 6) { _, hour in
            hour.precipitationChance = 0.6
            hour.temperature = -2
        }
        let evening = try #require(periods(report(hours: hours, fetchedAt: at(18)), now: at(18))[0].forecast)
        #expect(evening.condition == .snow)
        #expect(evening.falls == [.init(kind: .snow, start: nil, end: nil, amount: nil, chance: 0.6)])
    }

    /// Every third hour, off the parts' edges: an entry speaks for both.
    @Test func anEntryOfThreeHoursIsSharedBetweenParts() throws {
        let hours = (0..<8).map { index in
            HourForecast(date: at(17 + index * 3), temperature: 5, condition: index == 0 ? .rain : .cloudy, precipitationAmount: index == 0 ? 3 : 0)
        }
        let parts = periods(report(hours: hours, fetchedAt: at(17)), now: at(17))
        #expect(parts[0].forecast?.falls.first?.amount == 1)
        #expect(parts[1].forecast?.falls.first?.amount == 2)
        #expect(parts[1].forecast?.falls.first?.end == at(20))
        #expect(parts[1].forecast?.note.rainGear == .either)
    }

    // MARK: Wind, light and advice

    @Test func onlyStrongWindIsNamedByTheNotesRule() {
        func wind(_ speed: Double?, _ gust: Double?, _ sky: WeatherCondition = .cloudy) -> WeatherPeriod.StrongWind? {
            let hours = forecast(from: 18, count: 6) { _, hour in
                hour.wind = WeatherWind(speed: speed, gust: gust)
                hour.condition = sky
            }
            return periods(report(hours: hours, fetchedAt: at(18)), now: at(18))[0].forecast?.wind
        }
        #expect(wind(8, 13.9) == nil)
        #expect(wind(8, 14) == .gusts(14))
        #expect(wind(11, nil) == .speed(11))
        #expect(wind(nil, nil, .windy) == .unmeasured)
        #expect(wind(nil, nil) == nil)
    }

    @Test func daylightComesFromTheHourElseTheSunElseThePartOfTheDay() throws {
        let hours = forecast(from: 14, count: 24)
        let plain = periods(report(hours: hours), now: at(14, 35))
        #expect(plain.map { $0.forecast?.isDaylight } == [true, true, false])
        let days = [DayForecast(date: at(0), high: 9, low: 1, condition: .cloudy, sunrise: at(7), sunset: at(16))]
        let sunny = periods(report(hours: hours, days: days), now: at(14, 35))
        #expect(sunny[1].forecast?.isDaylight == false)
        #expect(sunny[0].forecast?.hours.map(\.isDaylight) == [true, true, false, false])
    }

    /// The same thresholds as Home's note: over the same hours, the same words.
    @Test(arguments: [(-3.0, WeatherNote.Wear.warmCoat), (10, .coat), (10.1, .jacket), (17, .jacket), (17.1, .noJacket)])
    func theClothesFollowTheNotesRules(celsius: Double, wear: WeatherNote.Wear) {
        let hours = forecast(from: 12, count: 24) { _, hour in hour.temperature = celsius }
        let weather = report(now: WeatherNow(temperature: celsius, condition: .cloudy), hours: hours, fetchedAt: at(12))
        #expect(WeatherNote(weather, now: at(12)).wear == wear)
        #expect(periods(weather, now: at(12)).map { $0.forecast?.note.wear } == [wear, wear, wear])
        // What is left of a part is enough to say so.
        #expect(periods(weather, now: at(16, 30))[0].forecast?.note.wear == wear)
    }

    @Test func eachPartHasItsOwnAdvice() {
        let hours = forecast(from: 12, count: 24) { offset, hour in
            hour.temperature = offset < 18 ? 12 : -1
            hour.wind = WeatherWind(speed: 6, gust: offset < 24 ? 8 : 15)
            if offset >= 18 { hour.condition = offset < 24 ? .rain : .snow }
        }
        let parts = periods(report(now: WeatherNow(temperature: 12, condition: .cloudy), hours: hours, fetchedAt: at(12)), now: at(12))
        #expect(parts.map { $0.forecast?.note.wear } == [.jacket, .warmCoat, .warmCoat])
        #expect(parts.map { $0.forecast?.note.rainGear } == [nil, .umbrella, nil])
        #expect(parts.map { $0.forecast?.note.boots } == [false, false, true])
        #expect(parts.map { $0.forecast?.wind } == [nil, nil, .gusts(15)])
    }
}

struct RainTodayTests {
    private func today(_ condition: WeatherCondition, chance: Double? = nil, amount: Double? = nil) -> RainOutlook? {
        let day = DayForecast(
            date: at(0), high: 9, low: 2, condition: condition,
            precipitationChance: chance, precipitationAmount: amount
        )
        return RainOutlook.today(report(days: [day]), now: at(14), calendar: utc)
    }

    @Test func anAmountMakesItWet() {
        #expect(today(.rain, chance: 0.8, amount: 2.4) == .wet(.rain, chance: 0.8, amount: 2.4))
        #expect(today(.cloudy, chance: 0.2, amount: 0.6) == .wet(.rain, chance: 0.2, amount: 0.6))
    }

    @Test func aWetSkyWithoutAnAmountStaysWet() {
        #expect(today(.snow, chance: 0.6) == .wet(.snow, chance: 0.6, amount: nil))
        #expect(today(.snow, amount: 0) == .wet(.snow, chance: nil, amount: nil))
    }

    @Test func dryOtherwise() {
        #expect(today(.cloudy, chance: 0.2, amount: 0) == .dry)
        #expect(today(.clear, chance: 0.9) == .dry)
        #expect(today(.cloudy, amount: 0.04) == .dry)
    }

    @Test func unknownWithoutTodaysForecast() {
        #expect(RainOutlook.today(report(), now: at(14), calendar: utc) == nil)
    }
}

struct WeatherChartTests {
    @Test func barsFollowTheAmounts() {
        let hours = forecast(from: 0, count: 3) { offset, hour in
            hour.condition = offset == 0 ? .cloudy : .rain
            hour.precipitationAmount = [0, 1, 4][offset]
        }

        #expect(WeatherChart.rainBars(hours) == [0, 0.25, 1])
    }

    @Test func barsFollowTheChanceWithoutAmounts() {
        let hours = forecast(from: 0, count: 2) { offset, hour in
            hour.condition = offset == 0 ? .cloudy : .rain
            hour.precipitationChance = offset == 0 ? 0.3 : 0.7
        }

        #expect(WeatherChart.rainBars(hours) == [0, 0.7])
    }

    @Test func noHoursNoBars() {
        #expect(WeatherChart.rainBars([]) == [])
    }
}

struct TemperatureRangeTextTests {
    @Test func oneFigureForARange() {
        let locale = Locale(identifier: "en_GB")
        #expect(WeatherText.range(11, 13, locale: locale) == "11–13°")
        #expect(WeatherText.range(12.8, 13.2, locale: locale) == "13°")
        #expect(WeatherText.range(-2, 1, locale: locale) == "-2° – 1°")
    }
}

struct RainAmountTextTests {
    @Test func millimetresOrInchesByRegion() {
        #expect(WeatherText.rain(2.4, locale: Locale(identifier: "en_GB")) == "2.4 mm")
        #expect(WeatherText.rain(25.4, locale: Locale(identifier: "en_US")) == "1 in")
        #expect(WeatherText.rain(12, locale: Locale(identifier: "en_GB")) == "12 mm")
    }
}

struct ExpectedRainTests {
    @Test func anAmountAloneIsNotDry() throws {
        let hours = forecast(from: 14, count: 4) { _, hour in
            hour.precipitationChance = 0.3
            hour.precipitationAmount = 0.8
        }

        let afternoon = try #require(periods(report(hours: hours), now: at(14, 35))[0].forecast)

        #expect(afternoon.condition == .rain)
        #expect(afternoon.falls.first?.kind == .rain && afternoon.falls.first?.chance == 0.3)
        #expect(abs(try #require(afternoon.falls.first?.amount) - 3.2) < 0.001)
    }

    @Test func anHourExpectsWhatItsAmountSays() {
        var hour = HourForecast(date: at(14), temperature: -3, condition: .cloudy, precipitationAmount: 0.05)
        #expect(hour.expected == nil)
        hour.precipitationAmount = 0.4
        #expect(hour.expected == .snow)
    }

    @Test func onlyTheHourUnderwayIsNow() {
        let hour = HourForecast(date: at(15), temperature: 6, condition: .clear)

        #expect(!hour.isUnderway(at: at(14, 59)))
        #expect(hour.isUnderway(at: at(15)))
        #expect(hour.isUnderway(at: at(15, 59)))
        #expect(!hour.isUnderway(at: at(16)))
    }

    @Test(arguments: [-1, Double.infinity, Double.nan])
    func anImpossibleAmountIsLeftOut(_ millimetres: Double) {
        #expect(WeatherAmount.millimetres(millimetres) == nil)
    }

    @Test func aRealAmountIsKept() {
        #expect(WeatherAmount.millimetres(0) == 0)
        #expect(WeatherAmount.millimetres(2.4) == 2.4)
    }
}
