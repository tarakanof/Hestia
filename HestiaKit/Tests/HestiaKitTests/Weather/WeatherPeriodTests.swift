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

private func periods(_ weather: WeatherReport, now: Date) -> [WeatherPeriod] {
    WeatherPeriod.upcoming(weather, now: now, calendar: utc)
}

struct WeatherPeriodTests {
    @Test func theFourPeriodsFromTheAfternoon() {
        let four = periods(report(), now: at(14, 35))

        #expect(four.map(\.part) == [.afternoon, .evening, .night, .morning])
        #expect(four.map(\.start) == [at(12), at(18), at(0, day: 1), at(6, day: 1)])
        #expect(four.map(\.isTomorrow) == [false, false, true, true])
    }

    @Test func theyRollOnAcrossMidnight() {
        let late = periods(report(), now: at(23, 30))
        #expect(late.map(\.part) == [.evening, .night, .morning, .afternoon])
        #expect(late.map(\.isTomorrow) == [false, true, true, true])

        let small = periods(report(), now: at(2, day: 1))
        #expect(small.map(\.part) == [.night, .morning, .afternoon, .evening])
        #expect(small.map(\.isTomorrow) == [false, false, false, false])
    }

    @Test func eachTakesItsOwnHours() throws {
        let hours = forecast(from: 14, count: 24) { offset, hour in
            hour.temperature = Double(offset)
        }
        let four = periods(report(hours: hours), now: at(14, 35))

        let afternoon = try #require(four[0].forecast)
        #expect(afternoon.low == 14 && afternoon.high == 17)
        let night = try #require(four[2].forecast)
        #expect(night.low == 24 && night.high == 29)
    }

    @Test func hoursAlreadyOverAreLeftOut() throws {
        let hours = forecast(from: 12, count: 6) { offset, hour in hour.temperature = Double(offset) }

        let afternoon = try #require(periods(report(hours: hours), now: at(14, 35))[0].forecast)

        #expect(afternoon.low == 14)
    }

    @Test func aPeriodWithoutHoursHasNoForecast() {
        // The source's hours stop at 19:00.
        let four = periods(report(hours: forecast(from: 14, count: 5)), now: at(14, 35))

        #expect(four.map { $0.forecast != nil } == [true, true, false, false])
    }

    @Test func dryWhenNoHourIsWet() throws {
        let hours = forecast(from: 14, count: 4) { offset, hour in
            hour.precipitationChance = 0.4
            hour.precipitationAmount = 0
            hour.condition = offset == 15 ? .partlyCloudy : .cloudy
        }

        let afternoon = try #require(periods(report(hours: hours), now: at(14, 35))[0].forecast)

        #expect(afternoon.rain == .dry)
        #expect(afternoon.condition == .cloudy)
    }

    @Test func wetWithTheHighestChanceAndTheSumOfAmounts() throws {
        let hours = forecast(from: 18, count: 6) { offset, hour in
            guard (20...22).contains(offset) else { return }
            hour.condition = .rain
            hour.precipitationChance = [20: 0.7, 21: 0.8, 22: 0.55][offset]
            hour.precipitationAmount = 0.8
        }

        let evening = try #require(periods(report(hours: hours), now: at(18))[0].forecast)

        #expect(evening.condition == .rain)
        guard case .wet(let kind, let chance, let amount) = evening.rain else {
            Issue.record("expected rain")
            return
        }
        #expect(kind == .rain)
        #expect(chance == 0.8)
        #expect(abs(try #require(amount) - 2.4) < 0.001)
    }

    @Test func theWorstWetSkyNamesThePeriod() throws {
        let hours = forecast(from: 18, count: 6) { offset, hour in
            hour.condition = offset == 21 ? .thunderstorm : .drizzle
        }

        let evening = try #require(periods(report(hours: hours), now: at(18))[0].forecast)

        #expect(evening.condition == .thunderstorm)
    }

    @Test func aHighChanceUnderCloudsIsRainOrSnow() throws {
        let hours = forecast(from: 18, count: 6) { _, hour in
            hour.precipitationChance = 0.6
            hour.temperature = -2
        }

        let evening = try #require(periods(report(hours: hours), now: at(18))[0].forecast)

        #expect(evening.condition == .snow)
        #expect(evening.rain == .wet(.snow, chance: 0.6, amount: nil))
    }

    @Test func daylightComesFromTheHoursElseFromThePartOfTheDay() throws {
        let four = periods(report(hours: forecast(from: 14, count: 24)), now: at(14, 35))

        #expect(try #require(four[0].forecast).isDaylight)
        #expect(try !#require(four[2].forecast).isDaylight)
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
    @Test func theCurveRunsFromTheColdestToTheWarmest() {
        let hours = forecast(from: 0, count: 3) { offset, hour in hour.temperature = [0, 5, 10][offset] }

        #expect(WeatherChart.temperatureCurve(hours) == [0, 0.5, 1])
    }

    @Test func asmallSwingStaysFlat() {
        let hours = forecast(from: 0, count: 2) { offset, hour in hour.temperature = [9, 11][offset] }

        // Two degrees of an eight-degree scale, in the middle of it.
        #expect(WeatherChart.temperatureCurve(hours) == [0.375, 0.625])
    }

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

    @Test func noHoursNoCurve() {
        #expect(WeatherChart.temperatureCurve([]) == [])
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
        guard case .wet(.rain, chance: 0.3, let amount) = afternoon.rain else {
            Issue.record("expected rain")
            return
        }
        #expect(abs(try #require(amount) - 3.2) < 0.001)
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
