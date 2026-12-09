import Foundation
import Testing
@testable import HestiaKit

/// Hours from 14:00 on 2026-12-08 (UTC), one per entry of `conditions`.
func hours(
    from start: Int = 14, _ conditions: [WeatherCondition], temperature: Double = 6,
    chance: Double? = nil
) -> [HourForecast] {
    conditions.enumerated().map { offset, condition in
        HourForecast(
            date: at(start + offset), temperature: temperature, condition: condition,
            precipitationChance: chance
        )
    }
}

func report(
    now: WeatherNow = WeatherNow(temperature: 6, condition: .partlyCloudy),
    hours: [HourForecast] = [],
    days: [DayForecast] = [],
    fetchedAt: Date = at(14, 30)
) -> WeatherReport {
    WeatherReport(now: now, hours: hours, days: days, provider: .apple, fetchedAt: fetchedAt)
}

struct WeatherReportTests {
    @Test func hoursStartWithTheHourUnderway() {
        let weather = report(hours: hours(from: 12, Array(repeating: .cloudy, count: 6)))

        let next = weather.hours(from: at(14, 35), count: 3)

        #expect(next.map(\.date) == [at(14), at(15), at(16)])
    }

    @Test func daysStartToday() {
        let days = (-1...3).map { DayForecast(date: at(0, day: $0), high: 9, low: 2, condition: .clear) }
        let weather = report(days: days)

        #expect(weather.days(from: at(14), calendar: utc).map(\.date) == [at(0), at(0, day: 1), at(0, day: 2), at(0, day: 3)])
        #expect(weather.today(at(14), calendar: utc)?.date == at(0))
    }

    @Test func temperatureRangeCoversEveryDaysLowAndHigh() {
        let days = [
            DayForecast(date: at(0), high: 9, low: 2, condition: .clear),
            DayForecast(date: at(0, day: 1), high: 5, low: -1, condition: .clear),
            DayForecast(date: at(0, day: 2), high: 11, low: nil, condition: .clear),
        ]

        #expect(WeatherReport.temperatureRange(days) == -1...11)
        #expect(WeatherReport.temperatureRange([]) == nil)
    }

    @Test func survivesACacheRoundTrip() throws {
        let weather = WeatherReport(
            now: WeatherNow(temperature: 6, condition: .partlyCloudy, feelsLike: 4, isDaylight: true),
            hours: hours([.cloudy, .rain], chance: 0.6),
            days: [DayForecast(date: at(0), high: 9, low: 2, condition: .rain, precipitationChance: 0.8, sunrise: at(7, 21), sunset: at(16, 2))],
            provider: .homeAssistant,
            fetchedAt: at(14, 30),
            attribution: WeatherAttribution(text: "Weather forecast from met.no")
        )

        let data = try JSONEncoder().encode(weather)

        #expect(try JSONDecoder().decode(WeatherReport.self, from: data) == weather)
    }
}

struct WeatherConditionTests {
    @Test func knowsWhatFallsFromTheSky() {
        #expect(WeatherCondition.rain.precipitation == .rain)
        #expect(WeatherCondition.thunderstorm.precipitation == .rain)
        #expect(WeatherCondition.snow.precipitation == .snow)
        #expect(WeatherCondition.sleet.precipitation == .snow)
        #expect(WeatherCondition.cloudy.precipitation == nil)
        #expect(WeatherCondition.lightning.precipitation == nil)
    }

    @Test func readsHomeAssistantConditions() {
        #expect(WeatherCondition(homeAssistant: "sunny") == .clear)
        #expect(WeatherCondition(homeAssistant: "clear-night") == .clear)
        #expect(WeatherCondition(homeAssistant: "partlycloudy") == .partlyCloudy)
        #expect(WeatherCondition(homeAssistant: "pouring") == .heavyRain)
        #expect(WeatherCondition(homeAssistant: "lightning-rainy") == .thunderstorm)
        #expect(WeatherCondition(homeAssistant: "lightning") == .lightning)
        #expect(WeatherCondition(homeAssistant: "snowy-rainy") == .sleet)
        #expect(WeatherCondition(homeAssistant: "windy-variant") == .windy)
        #expect(WeatherCondition(homeAssistant: "something-new") == .unknown)
    }
}

struct WeatherNoteTests {
    @Test func saysWhenRainStarts() {
        let weather = report(hours: hours([.cloudy, .cloudy, .cloudy, .cloudy, .rain, .rain]))

        let note = WeatherNote(weather, now: at(14, 35))

        #expect(note.sky == .from(.rain, at(18)))
    }

    @Test func countsALikelyChanceOfRainAsRain() {
        var forecast = hours([.cloudy, .cloudy, .cloudy])
        forecast[2].precipitationChance = 0.6
        let weather = report(hours: forecast)

        #expect(WeatherNote(weather, now: at(14)).sky == .from(.rain, at(16)))
    }

    @Test func trustsAClearSkyOverAChanceOfRain() {
        // Some Home Assistant integrations (the demo) pair "sunny" with a high chance.
        let weather = report(hours: hours(Array(repeating: .clear, count: 6), chance: 0.9))

        #expect(WeatherNote(weather, now: at(14)).sky == .dry)
    }

    @Test func saysWhenRainStopsWhileItRains() {
        let weather = report(
            now: WeatherNow(temperature: 4, condition: .rain),
            hours: hours([.rain, .rain, .cloudy, .rain])
        )

        #expect(WeatherNote(weather, now: at(14, 10)).sky == .until(.rain, at(16)))
    }

    @Test func saysItKeepsRainingWhenNoDryHourComes() {
        let weather = report(
            now: WeatherNow(temperature: 4, condition: .rain),
            hours: hours(Array(repeating: .rain, count: 14))
        )

        #expect(WeatherNote(weather, now: at(14)).sky == .continues(.rain))
    }

    @Test func callsSnowSnow() {
        let weather = report(hours: hours([.cloudy, .snow]))

        #expect(WeatherNote(weather, now: at(14)).sky == .from(.snow, at(15)))
    }

    @Test func saysNothingAboutRainWithoutAnHourlyForecast() {
        #expect(WeatherNote(report(hours: []), now: at(14)).sky == nil)
        let raining = report(now: WeatherNow(temperature: 4, condition: .rain), hours: [])
        #expect(WeatherNote(raining, now: at(14)).sky == nil)
        // Kept hours that have run out count as none.
        #expect(WeatherNote(report(hours: hours([.cloudy, .cloudy])), now: at(20)).sky == nil)
    }

    @Test func promisesNoDryDayFromAFewHoursOnly() {
        #expect(WeatherNote(report(hours: hours([.cloudy, .cloudy])), now: at(14)).sky == nil)
        #expect(WeatherNote(report(hours: hours(Array(repeating: .cloudy, count: 6))), now: at(14)).sky == .dry)
    }

    @Test func looksOnlyTwelveHoursAhead() {
        let weather = report(hours: hours(Array(repeating: .cloudy, count: 12) + [.rain]))

        #expect(WeatherNote(weather, now: at(14)).sky == .dry)
    }

    @Test func picksClothesForTheColdestHourAhead() {
        func wear(_ temperatures: [Double], feelsLike: Double? = nil) -> WeatherNote.Wear? {
            let forecast = temperatures.enumerated().map {
                HourForecast(date: at(14 + $0.offset), temperature: $0.element, condition: .clear)
            }
            let now = WeatherNow(temperature: temperatures.first ?? 20, condition: .clear, feelsLike: feelsLike)
            return WeatherNote(report(now: now, hours: forecast), now: at(14)).wear
        }

        #expect(wear([20, 18, -1]) == .warmCoat)
        #expect(wear([12, 6]) == .coat)
        #expect(wear([16, 14]) == .jacket)
        #expect(wear([22, 19]) == nil)
        #expect(wear([12], feelsLike: 9) == .coat)
    }
}

struct WeatherRefreshTests {
    let policy = WeatherRefresh()

    @Test func loadsAtOnceWhenNothingIsKept() {
        #expect(policy.isDue(fetchedAt: nil, lastAttempt: nil, now: at(14)))
    }

    @Test func refreshesEveryTwentyMinutes() {
        #expect(!policy.isDue(fetchedAt: at(14), lastAttempt: at(14), now: at(14, 19)))
        #expect(policy.isDue(fetchedAt: at(14), lastAttempt: at(14), now: at(14, 20)))
    }

    @Test func waitsBeforeRetryingAfterAFailure() {
        // Kept weather from 13:00; the 14:00 try failed.
        #expect(!policy.isDue(fetchedAt: at(13), lastAttempt: at(14), now: at(14, 4)))
        #expect(policy.isDue(fetchedAt: at(13), lastAttempt: at(14), now: at(14, 5)))
        // With nothing to show, it retries sooner.
        #expect(!policy.isDue(fetchedAt: nil, lastAttempt: at(14), now: at(14, 0, 59)))
        #expect(policy.isDue(fetchedAt: nil, lastAttempt: at(14), now: at(14, 1)))
    }

    @Test func refreshesWhenTheClockWentBackwards() {
        #expect(policy.isDue(fetchedAt: at(15), lastAttempt: at(15), now: at(14)))
    }

    @Test func waitsBeforeRetryingAfterTheClockWentBack() {
        // Kept weather from 15:00, the clock now says 14:00, the 14:00 try failed.
        #expect(!policy.isDue(fetchedAt: at(15), lastAttempt: at(14), now: at(14, 0, 1)))
        #expect(policy.isDue(fetchedAt: at(15), lastAttempt: at(14), now: at(14, 5)))
    }

    @Test func marksWeatherOlderThanFortyMinutesAsStale() {
        #expect(policy.age(of: at(14), now: at(14, 39)) == .fresh)
        #expect(policy.age(of: at(14), now: at(14, 40)) == .minutes(40))
        #expect(policy.age(of: at(14), now: at(16, 10)) == .hours(2))
        #expect(policy.age(of: at(14), now: at(14, day: 2)) == .days(2))
    }

    @Test func dropsWeatherOlderThanADay() {
        #expect(policy.isUsable(fetchedAt: at(14), now: at(13, 59, day: 1)))
        #expect(!policy.isUsable(fetchedAt: at(14), now: at(14, 1, day: 1)))
    }
}

struct WeatherSourceChoiceTests {
    @Test func automaticPrefersHomeAssistantWhenSignedIn() {
        #expect(WeatherSourceChoice.automatic.order(signedIn: true) == [.homeAssistant, .apple])
        #expect(WeatherSourceChoice.automatic.order(signedIn: false) == [.apple])
    }

    @Test func aChosenSourceIsTheOnlyOne() {
        #expect(WeatherSourceChoice.apple.order(signedIn: true) == [.apple])
        #expect(WeatherSourceChoice.homeAssistant.order(signedIn: true) == [.homeAssistant])
        #expect(WeatherSourceChoice.homeAssistant.order(signedIn: false) == [])
    }
}

struct WeatherTextTests {
    @Test func showsWholeDegreesInTheRegionsUnit() {
        #expect(WeatherText.temperature(6.4, locale: Locale(identifier: "en_GB")) == "6°")
        #expect(WeatherText.temperature(6.4, locale: Locale(identifier: "ru_RU")) == "6°")
        #expect(WeatherText.temperature(6.4, locale: Locale(identifier: "en_US")) == "44°")
    }

    @Test func neverShowsMinusZero() {
        #expect(WeatherText.temperature(-0.3, locale: Locale(identifier: "en_GB")) == "0°")
        #expect(WeatherText.temperature(-2.6, locale: Locale(identifier: "en_GB")) == "-3°")
    }
}

struct WeatherLocationTests {
    @Test func acceptsOnlyRealCoordinates() {
        #expect(WeatherLocation(latitude: 44.8, longitude: 20.46) != nil)
        #expect(WeatherLocation(latitude: 91, longitude: 0) == nil)
        #expect(WeatherLocation(latitude: 0, longitude: -181) == nil)
        #expect(WeatherLocation(latitude: .nan, longitude: 0) == nil)
    }
}
