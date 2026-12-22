import Foundation
import Testing
@testable import HestiaKit

private let calm = WeatherWind(speed: 3, gust: 6)
private let gusty = WeatherWind(speed: 9, gust: 18)

/// Hours from 14:00, one per temperature.
private func hours(temperatures: [Double], from start: Int = 14, _ condition: WeatherCondition = .cloudy) -> [HourForecast] {
    temperatures.enumerated().map { HourForecast(date: at(start + $0.offset), temperature: $0.element, condition: condition) }
}

/// Each hour with the wind at its place in `wind`.
private func blowing(_ wind: [WeatherWind?], _ hours: [HourForecast]) -> [HourForecast] {
    zip(hours, wind).map { hour, wind in
        var hour = hour
        hour.wind = wind
        return hour
    }
}

/// Rain and snow: when it starts, stops and changes, and what isn't known
/// (docs/weather-advice.md).
struct WeatherNoteSkyTests {
    @Test func saysWhenRainStarts() {
        let weather = report(hours: hours([.cloudy, .cloudy, .cloudy, .cloudy, .rain, .rain]))

        #expect(WeatherNote(weather, now: at(14, 35)).sky == .falls(.rain, .from(at(18))))
    }

    @Test func countsALikelyChanceOfRainAsRain() {
        var forecast = hours([.cloudy, .cloudy, .cloudy])
        forecast[2].precipitationChance = 0.6

        #expect(WeatherNote(report(hours: forecast), now: at(14)).sky == .falls(.rain, .from(at(16))))
    }

    @Test func countsAnAmountOfRainAsRainLikeTheWeatherWindow() {
        var forecast = hours(Array(repeating: .cloudy, count: 12))
        forecast[3].precipitationAmount = 1.2

        #expect(WeatherNote(report(hours: forecast), now: at(14)).sky == .falls(.rain, .from(at(17))))
    }

    @Test func trustsAClearSkyOverAChanceOfRain() {
        // Some Home Assistant integrations (the demo) pair "sunny" with a high chance.
        let weather = report(hours: hours(Array(repeating: .clear, count: 12), chance: 0.9))

        #expect(WeatherNote(weather, now: at(14)).sky == .dry)
    }

    @Test func saysWhenRainStopsWhileItRains() {
        let weather = report(
            now: WeatherNow(temperature: 4, condition: .rain),
            hours: hours([.rain, .rain, .cloudy, .rain])
        )

        #expect(WeatherNote(weather, now: at(14, 10)).sky == .falls(.rain, .until(at(16))))
    }

    @Test func saysItKeepsRainingWhenNoDryHourComes() {
        let raining = WeatherNow(temperature: 4, condition: .rain)

        #expect(WeatherNote(report(now: raining, hours: hours(Array(repeating: .rain, count: 14))), now: at(14)).sky
            == .falls(.rain, .continues))
        // "For hours" needs six of them.
        #expect(WeatherNote(report(now: raining, hours: hours(Array(repeating: .rain, count: 6))), now: at(14)).sky
            == .falls(.rain, .continues))
        #expect(WeatherNote(report(now: raining, hours: hours(Array(repeating: .rain, count: 5))), now: at(14)).sky
            == .falls(.rain, .now))
    }

    @Test func callsSnowSnow() {
        #expect(WeatherNote(report(hours: hours([.cloudy, .snow])), now: at(14)).sky == .falls(.snow, .from(at(15))))
        #expect(WeatherNote(report(hours: hours([.cloudy, .sleet])), now: at(14)).sky == .falls(.snow, .from(at(15))))
    }

    @Test func saysWhenRainTurnsToSnow() {
        let raining = report(now: WeatherNow(temperature: 2, condition: .rain), hours: hours([.rain, .rain, .rain, .snow, .snow]))
        #expect(WeatherNote(raining, now: at(14, 20)).sky == .turns(.rain, from: nil, to: .snow, at(17)))

        let later = report(hours: hours([.cloudy, .cloudy, .rain, .rain, .snow]))
        #expect(WeatherNote(later, now: at(14)).sky == .turns(.rain, from: at(16), to: .snow, at(18)))

        let thaw = report(hours: hours([.cloudy, .snow, .rain]))
        #expect(WeatherNote(thaw, now: at(14)).sky == .turns(.snow, from: at(15), to: .rain, at(16)))
    }

    @Test func rainThatEndsBeforeTheSnowKeepsItsEnd() {
        let raining = WeatherNow(temperature: 2, condition: .rain)
        let broken = report(now: raining, hours: hours([.rain, .cloudy, .cloudy, .snow]))
        #expect(WeatherNote(broken, now: at(14)).sky == .both(.rain, .until(at(15)), .snow, .from(at(17))))

        let later = report(hours: hours([.cloudy, .rain, .cloudy, .snow]))
        #expect(WeatherNote(later, now: at(14)).sky == .both(.rain, .from(at(15)), .snow, .from(at(17))))
    }

    @Test func aChangeAcrossAGapHasNoExactTimes() {
        // Every third hour.
        let sparse = [WeatherCondition.cloudy, .rain, .snow].enumerated().map {
            HourForecast(date: at(14 + $0.offset * 3), temperature: 2, condition: $0.element)
        }
        #expect(WeatherNote(report(hours: sparse), now: at(14)).sky == .both(.rain, .around(at(17)), .snow, .around(at(20))))

        // The gap is before the rain only.
        let first = [HourForecast(date: at(14), temperature: 2, condition: .cloudy)] + hours(from: 18, [.rain, .snow])
        #expect(WeatherNote(report(hours: first), now: at(14)).sky == .both(.rain, .around(at(18)), .snow, .from(at(19))))

        // Rain now, then nothing known until the snow.
        let raining = report(
            now: WeatherNow(temperature: 2, condition: .rain),
            hours: [HourForecast(date: at(14), temperature: 2, condition: .rain)] + hours(from: 18, [.snow])
        )
        #expect(WeatherNote(raining, now: at(14)).sky == .both(.rain, .now, .snow, .around(at(18))))
    }

    @Test func theReadingDoesNotFillInAnHourThatSaysNothing() {
        var forecast = hours(Array(repeating: .cloudy, count: 12))
        forecast[0].condition = .unknown
        #expect(WeatherNote(report(hours: forecast), now: at(14, 5)).sky == .unavailable)

        forecast[1].condition = .rain
        #expect(WeatherNote(report(hours: forecast), now: at(14, 5)).sky == .falls(.rain, .around(at(15))))
    }

    @Test func looksOnlyTwelveHoursAhead() {
        let weather = report(hours: hours(Array(repeating: .cloudy, count: 12) + [.rain]))

        #expect(WeatherNote(weather, now: at(14)).sky == .dry)
        // At 14:01 the hour from 02:00 is within reach.
        #expect(WeatherNote(weather, now: at(14, 1)).sky == .falls(.rain, .from(at(26))))
    }

    @Test func boundsTheOutlookByTimeNotByEntries() {
        // Every third hour: twelve entries would reach 47 hours ahead.
        let forecast = (0..<12).map {
            HourForecast(date: at(14 + $0 * 3), temperature: 6, condition: $0 == 5 ? .rain : .cloudy)
        }

        #expect(WeatherNote(report(hours: forecast), now: at(14)).sky == .dryUntil(at(15)))
    }

    @Test func promisesDrynessOnlyAsFarAsTheForecastReaches() {
        #expect(WeatherNote(report(hours: hours([.cloudy, .cloudy])), now: at(14)).sky == .dryUntil(at(16)))
        #expect(WeatherNote(report(hours: hours(Array(repeating: .cloudy, count: 11))), now: at(14)).sky == .dryUntil(at(25)))
        #expect(WeatherNote(report(hours: hours(Array(repeating: .cloudy, count: 12))), now: at(14)).sky == .dry)
        // Not worth a promise for the last minutes of an hour.
        #expect(WeatherNote(report(hours: hours([.cloudy])), now: at(14, 40)).sky == .unavailable)
    }

    @Test func aGapInTheHoursIsNotDry() {
        var forecast = hours(Array(repeating: .cloudy, count: 12))
        forecast.remove(at: 4)
        #expect(WeatherNote(report(hours: forecast), now: at(14)).sky == .dryUntil(at(18)))

        // An hour that says nothing about its sky is a gap too, unless it
        // gives a chance or an amount.
        var silent = hours(Array(repeating: .cloudy, count: 12))
        silent[4].condition = .unknown
        #expect(WeatherNote(report(hours: silent), now: at(14)).sky == .dryUntil(at(18)))
        silent[4].precipitationChance = 0.1
        #expect(WeatherNote(report(hours: silent), now: at(14)).sky == .dry)
    }

    @Test func rainAfterAGapHasNoExactStart() {
        let forecast = [
            HourForecast(date: at(14), temperature: 6, condition: .cloudy),
            HourForecast(date: at(18), temperature: 6, condition: .rain),
        ]

        #expect(WeatherNote(report(hours: forecast), now: at(14)).sky == .falls(.rain, .around(at(18))))
    }

    @Test func rainNowBeforeAGapHasNoEnd() {
        let forecast = [
            HourForecast(date: at(14), temperature: 6, condition: .rain),
            HourForecast(date: at(18), temperature: 6, condition: .cloudy),
        ]

        #expect(WeatherNote(report(hours: forecast), now: at(14)).sky == .falls(.rain, .now))
    }

    @Test func aFreshReadingStandsInForTheHourUnderway() {
        // Some sources start their hours at the next full one.
        let weather = report(hours: hours(from: 15, Array(repeating: .cloudy, count: 12)))
        #expect(WeatherNote(weather, now: at(14, 35)).sky == .dry)

        let raining = report(now: WeatherNow(temperature: 6, condition: .rain), hours: hours(from: 15, [.rain, .cloudy]))
        #expect(WeatherNote(raining, now: at(14, 35)).sky == .falls(.rain, .until(at(16))))
    }

    @Test func saysWhenThereIsNoHourlyForecast() {
        #expect(WeatherNote(report(hours: []), now: at(14)).sky == .unavailable)
        // Rain now is known without one.
        let raining = report(now: WeatherNow(temperature: 4, condition: .rain), hours: [])
        #expect(WeatherNote(raining, now: at(14)).sky == .falls(.rain, .now))
    }

    @Test func anOldForecastPromisesNoDryness() {
        let weather = report(hours: hours(Array(repeating: .cloudy, count: 24)), fetchedAt: at(14))
        #expect(WeatherNote(weather, now: at(14, 39)).sky == .dry)
        #expect(WeatherNote(weather, now: at(14, 40)).sky == .outdated)

        // The rain it saw coming is still worth a warning.
        let wet = report(hours: hours([.cloudy, .cloudy, .cloudy, .rain]), fetchedAt: at(14))
        #expect(WeatherNote(wet, now: at(15, 30)).sky == .falls(.rain, .from(at(17))))
        // Kept hours that have run out say nothing.
        #expect(WeatherNote(wet, now: at(20)).sky == .outdated)
    }

    @Test func anOldReadingIsNotTheWeatherNow() {
        let weather = report(
            now: WeatherNow(temperature: -5, condition: .rain),
            hours: hours(Array(repeating: .cloudy, count: 24), temperature: 14), fetchedAt: at(14)
        )
        let note = WeatherNote(weather, now: at(18))

        #expect(note.sky == .outdated)
        #expect(note.wear == .jacket)
        #expect(note.rainGear == nil)
    }
}

/// Clothes, by the coldest hour ahead, and when that changes.
struct WeatherNoteWearTests {
    private func note(_ temperatures: [Double], feelsLike: Double? = nil, now: Date = at(14)) -> WeatherNote {
        let reading = WeatherNow(temperature: temperatures.first ?? 20, condition: .clear, feelsLike: feelsLike)
        return WeatherNote(report(now: reading, hours: hours(temperatures: temperatures)), now: now)
    }

    @Test func picksClothesForTheColdestHourAhead() {
        #expect(note([20, 18, -1]).wear == .warmCoat)
        #expect(note([12, 6]).wear == .coat)
        #expect(note([16, 14]).wear == .jacket)
        #expect(note([12], feelsLike: 9).wear == .coat)
    }

    @Test(arguments: [
        (0, WeatherNote.Wear.warmCoat), (0.1, .coat), (10, .coat), (10.1, .jacket), (17, .jacket), (17.1, .noJacket),
    ])
    func changesClothesAtTheseTemperatures(temperature: Double, wear: WeatherNote.Wear) {
        #expect(note(Array(repeating: temperature, count: 12)).wear == wear)
    }

    @Test func leavesTheJacketOnlyWithSixHoursOfForecast() {
        #expect(note(Array(repeating: 22, count: 6)).wear == .noJacket)
        #expect(note(Array(repeating: 22, count: 5)).wear == nil)
        #expect(note([]).wear == nil)
    }

    @Test func usesTheHoursFeelsLikeWhenGiven() {
        var forecast = hours(temperatures: [12, 12, 12])
        forecast[2].feelsLike = -1
        let weather = report(now: WeatherNow(temperature: 12, condition: .cloudy), hours: forecast)

        #expect(WeatherNote(weather, now: at(14)).wear == .warmCoat)
    }

    @Test func aColdMorningSaysWhenItWarmsUp() {
        let weather = report(
            now: WeatherNow(temperature: 3, condition: .clear),
            hours: hours(temperatures: [3, 4, 6, 9, 12, 15, 17, 17, 16, 14, 11, 9], from: 7), fetchedAt: at(7)
        )
        let note = WeatherNote(weather, now: at(7, 10))

        #expect(note.wear == .coat)
        // 5° warmer and lighter clothes: 12° at 11:00, not 9° at 10:00.
        #expect(note.swing == .warmer(at(11)))
    }

    @Test func aWarmAfternoonSaysWhenItGetsCold() {
        let note = note([21, 21, 20, 18, 15, 12, 9])

        #expect(note.wear == .coat)
        #expect(note.swing == .colder(at(18)))
    }

    @Test func aSmallSwingIsNotWorthALine() {
        // From a coat to a jacket, but by 4° only.
        #expect(note([8, 9, 10, 12]).swing == nil)
        // By 6°, but a coat all the same.
        #expect(note([3, 5, 7, 9]).swing == nil)
    }

    @Test func comparesFeelsLikeOnlyWithFeelsLike() {
        // 9° feels like 3° in the wind. Hours without a feels-like must not
        // read as six degrees warmer.
        #expect(note([9, 11, 11, 11], feelsLike: 3).swing == nil)
    }
}

/// Strong wind, and what it does to an umbrella.
struct WeatherNoteWindTests {
    private let cloudy = [WeatherCondition](repeating: .cloudy, count: 12)

    private func note(
        now wind: WeatherWind? = calm, _ hourly: [WeatherWind?], _ conditions: [WeatherCondition]? = nil,
        at time: Date = at(14)
    ) -> WeatherNote {
        let reading = WeatherNow(temperature: 6, condition: .cloudy, wind: wind)
        return WeatherNote(report(now: reading, hours: blowing(hourly, hours(conditions ?? cloudy))), now: time)
    }

    @Test func saysWhenTheWindPicksUpAndDrops() {
        #expect(note([calm, calm, gusty, gusty]).wind == .from(at(16)))
        #expect(note(now: gusty, [gusty, gusty, gusty, calm]).wind == .until(at(17)))
        #expect(note(now: gusty, Array(repeating: gusty, count: 12)).wind == .continues)
        #expect(note(Array(repeating: calm, count: 12)).wind == nil)
    }

    @Test(arguments: [
        // speed, gust, strong; nil means it can't be told.
        (10.7, 13.9, false), (10.7, 14, true), (10.8, 10.9, true), (10.8, nil, true),
        (nil, 14, true), (nil, 13.9, false), (7.9, nil, false), (8, nil, nil), (nil, nil, nil),
    ] as [(Double?, Double?, Bool?)])
    func strongWindStartsHere(speed: Double?, gust: Double?, strong: Bool?) {
        #expect(WeatherNote.isStrong(WeatherWind(speed: speed, gust: gust), .cloudy) == strong)
    }

    @Test func aWindySkyCountsWithoutNumbers() {
        #expect(WeatherNote.isStrong(nil, .windy) == true)
        #expect(WeatherNote.isStrong(WeatherWind(speed: 6, gust: nil), .windy) == true)
        // Known gusts win over the word: Apple's "breezy" is drawn as windy too.
        #expect(WeatherNote.isStrong(WeatherWind(speed: 6, gust: 9), .windy) == false)

        let note = note(now: nil, Array(repeating: nil, count: 4), [.cloudy, .cloudy, .windy, .windy])
        #expect(note.wind == .around(at(16)))
    }

    @Test func missingWindIsNotCalm() {
        // Windy now, and no reading for the next hour: no end to name.
        #expect(note(now: gusty, [gusty, nil, calm]).wind == .now)
        // Nothing before the first strong hour says when it starts.
        #expect(note([calm, nil, gusty]).wind == .around(at(16)))
        #expect(note(now: nil, Array(repeating: nil, count: 12)).wind == nil)
    }

    @Test func offersAnUmbrellaOnlyWhenTheWindIsKnownToAllowIt() {
        let rain: [WeatherCondition] = [.cloudy, .cloudy, .rain, .rain, .cloudy]

        #expect(note([calm, calm, calm, calm, calm], rain).rainGear == .umbrella)
        #expect(note([calm, calm, calm, gusty, calm], rain).rainGear == .hood)
        #expect(note([calm, calm, calm, nil, calm], rain).rainGear == .either)
        // Gusts once the rain is over don't matter to the umbrella.
        #expect(note([calm, calm, calm, calm, gusty], rain).rainGear == .umbrella)
        #expect(note([calm, calm, calm, calm, calm]).rainGear == nil)
    }

    @Test func rainNowTakesTheWindNow() {
        func gear(_ wind: WeatherWind?) -> WeatherNote.RainGear? {
            let reading = WeatherNow(temperature: 6, condition: .rain, wind: wind)
            return WeatherNote(report(now: reading, hours: []), now: at(14)).rainGear
        }

        #expect(gear(gusty) == .hood)
        #expect(gear(calm) == .umbrella)
        #expect(gear(nil) == .either)
    }

    @Test func gustsForecastForTheRainyHourUnderwayCountWhateverTheReading() {
        func gear(_ now: WeatherCondition, _ wind: WeatherWind?, hour: WeatherWind?) -> WeatherNote.RainGear? {
            let reading = WeatherNow(temperature: 6, condition: now, wind: wind)
            let weather = report(now: reading, hours: blowing([hour, calm, calm], hours([.rain, .cloudy, .cloudy])))
            return WeatherNote(weather, now: at(14, 5)).rainGear
        }

        #expect(gear(.rain, calm, hour: gusty) == .hood)
        #expect(gear(.cloudy, calm, hour: gusty) == .hood)
        #expect(gear(.rain, gusty, hour: calm) == .hood)
        #expect(gear(.rain, calm, hour: calm) == .umbrella)
        #expect(gear(.rain, calm, hour: nil) == .either)
    }

    @Test func snowAsksForBootsNotAnUmbrella() {
        let snow = note([calm, calm, calm], [.cloudy, .snow, .snow])
        #expect(snow.boots)
        #expect(snow.rainGear == nil)

        let mixed = note([calm, calm, calm], [.cloudy, .rain, .snow])
        #expect(mixed.boots)
        #expect(mixed.rainGear == .umbrella)

        #expect(!note([calm, calm, calm], [.cloudy, .rain, .rain]).boots)
    }
}
