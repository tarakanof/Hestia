import Foundation
import HestiaKit
import Testing

/// What Frame's header draws for a report and a time (#115).
struct HeaderSceneTests {
    /// Midnight of a fictional day.
    private static let midnight = Date(timeIntervalSince1970: 1_800_000_000)
    private static let sunrise = at(7)
    private static let sunset = at(16)

    private static func at(_ hour: Double) -> Date { midnight.addingTimeInterval(hour * 3600) }

    private func report(
        at hour: Double = 12, _ condition: WeatherCondition = .clear, cover: Double? = nil,
        wind: WeatherWind? = nil, isDaylight: Bool? = nil, hours: [HourForecast] = [],
        sunTimes: Bool = true, sun: WeatherSun? = nil
    ) -> WeatherReport {
        var report = WeatherReport(
            now: WeatherNow(temperature: 5, condition: condition, isDaylight: isDaylight, cloudCover: cover, wind: wind),
            hours: hours,
            days: sunTimes ? [DayForecast(
                date: Self.midnight, high: 8, low: 1, condition: condition, sunrise: Self.sunrise, sunset: Self.sunset
            )] : [],
            provider: .sample, fetchedAt: Self.at(hour)
        )
        report.sun = sun
        return report
    }

    private func scene(_ report: WeatherReport, at hour: Double) -> HeaderScene {
        HeaderScene(report, now: Self.at(hour))
    }

    // MARK: Light

    @Test(arguments: [
        (0.0, HeaderScene.Light.night), (6.4, .night), (6.6, .dawn), (7.0, .dawn), (7.6, .dawn),
        (7.7, .day), (12, .day), (15.3, .day), (15.4, .dusk), (16.4, .dusk), (16.6, .night), (23, .night),
    ])
    func theLightFollowsSunriseAndSunset(hour: Double, light: HeaderScene.Light) {
        #expect(scene(report(at: hour), at: hour).light == light)
    }

    @Test func theSunCrossesTheSkyAndSetsWithTheSunset() throws {
        #expect(try #require(scene(report(at: 7), at: 7).sun).progress == 0)
        #expect(try #require(scene(report(at: 11.5), at: 11.5).sun).progress == 0.5)
        #expect(scene(report(at: 16.2), at: 16.2).sun == nil)
        #expect(scene(report(at: 6.8), at: 6.8).sun == nil)
        #expect(scene(report(at: 22), at: 22).sun == nil)
    }

    /// Home Assistant names only the next sunrise and sunset: the same times
    /// a day away tell this morning's and tomorrow evening's light.
    @Test(arguments: [
        (12.0, HeaderScene.Light.day), (7.2, .dawn), (15.8, .dusk), (20, .night), (3, .night),
        // The same report a day later is still right about the light.
        (31, .dawn), (35, .day),
    ])
    func theNextSunriseAndSunsetAreEnough(hour: Double, light: HeaderScene.Light) {
        let sun = WeatherSun(nextSunrise: Self.at(31), nextSunset: Self.at(16))
        #expect(scene(report(at: 12, sunTimes: false, sun: sun), at: hour).light == light)
    }

    /// Without the sun's times only day and night are known, never a dawn.
    @Test func withoutSunTimesTheReadingSaysDayOrNight() {
        let day = scene(report(isDaylight: true, sunTimes: false), at: 12)
        #expect(day.light == .day)
        // No made-up place on its arc.
        #expect(day.sun != nil && day.sun?.progress == nil)
        #expect(scene(report(isDaylight: false, sunTimes: false), at: 12).light == .night)

        let unknown = scene(report(sunTimes: false), at: 12)
        #expect(unknown.light == .unknown)
        #expect(unknown.sun == nil)
    }

    @Test func theHourUnderwayKnowsTheLightBetterThanTheReading() {
        let hours = [HourForecast(date: Self.at(12), temperature: 5, condition: .clear, isDaylight: false)]
        #expect(scene(report(isDaylight: true, hours: hours, sunTimes: false), at: 12.2).light == .night)
    }

    /// Months without a sunrise: the far-off one says nothing about today.
    @Test func aSunriseWeeksAwayIsNoTransition() {
        let sun = WeatherSun(nextSunrise: Self.at(24 * 30), nextSunset: Self.at(24 * 30 + 1))
        #expect(scene(report(isDaylight: false, sunTimes: false, sun: sun), at: 12).light == .night)
        #expect(scene(report(sunTimes: false, sun: sun), at: 12).light == .unknown)
    }

    // MARK: Clouds and sun

    @Test func theCloudsFollowTheReportedCover() {
        #expect(scene(report(.partlyCloudy, cover: 0.45), at: 12).clouds == 0.45)
        #expect(scene(report(.cloudy, cover: 0.9), at: 12).clouds == 0.9)
        // The words on the page win over a cover that contradicts them.
        #expect(scene(report(.clear, cover: 1), at: 12).clouds <= 0.3)
        #expect(scene(report(.rain, cover: 0), at: 12).clouds >= 0.7)
    }

    @Test func aMissingCoverTakesTheConditions() {
        let covers = [WeatherCondition.clear, .partlyCloudy, .cloudy, .heavyRain].map { scene(report($0), at: 12).clouds }
        #expect(covers == covers.sorted())
        #expect(covers.first! < 0.1 && covers.last! > 0.9)
    }

    @Test func cloudsSoftenTheSun() throws {
        let clear = try #require(scene(report(.clear), at: 12).sun)
        let hazy = try #require(scene(report(.partlyCloudy, cover: 0.6), at: 12).sun)
        #expect(clear.strength > 0.9)
        #expect(hazy.strength < clear.strength && hazy.strength > 0.2)
        #expect(scene(report(.cloudy, cover: 1), at: 12).sun == nil)
        #expect(scene(report(.rain), at: 12).sun == nil)
        #expect(scene(report(.fog), at: 12).sun == nil)
    }

    // MARK: Rain, snow, fog and wind

    /// Every kind of weather is its own scene (#150): what falls, fog,
    /// lightning and hailstones.
    @Test(arguments: [
        (WeatherCondition.clear, nil, false, false, false),
        (.partlyCloudy, nil, false, false, false),
        (.cloudy, nil, false, false, false),
        (.fog, nil, true, false, false),
        (.windy, nil, false, false, false),
        (.lightning, nil, false, true, false),
        (.drizzle, .drizzle, false, false, false),
        (.rain, .rain, false, false, false),
        (.heavyRain, .downpour, false, false, false),
        (.thunderstorm, .downpour, false, true, false),
        (.snow, .snow, false, false, false),
        (.sleet, .sleet, false, false, false),
        (.hail, .rain, false, false, true),
        (.unknown, nil, false, false, false),
    ] as [(WeatherCondition, HeaderScene.Fall?, Bool, Bool, Bool)])
    func everyConditionHasItsScene(
        condition: WeatherCondition, fall: HeaderScene.Fall?, fog: Bool, lightning: Bool, hail: Bool
    ) {
        let scene = scene(report(condition), at: 12)
        #expect(scene.fall == fall)
        #expect(scene.fog == fog)
        #expect(scene.lightning == lightning)
        #expect(scene.hail == hail)
    }

    /// No two kinds of weather look alike, but for those told apart by the sky
    /// itself (clouds and wind).
    @Test func everyKindOfFallAndSkyCanBeToldApart() {
        let kinds = WeatherCondition.allCases.filter { ![.clear, .partlyCloudy, .cloudy, .windy, .unknown].contains($0) }
        let looks = kinds.map { condition in
            let scene = scene(report(condition), at: 12)
            return "\(scene.fall?.rawValue ?? "-") \(scene.fog) \(scene.lightning) \(scene.hail)"
        }
        #expect(Set(looks).count == kinds.count)
    }

    @Test func theWindMovesTheCloudsAndIsShownOnlyWhenStrong() {
        let calm = scene(report(wind: WeatherWind(speed: 1, gust: nil)), at: 12)
        let gale = scene(report(wind: WeatherWind(speed: 15, gust: 22)), at: 12)
        let unknown = scene(report(), at: 12)
        #expect(calm.drift < gale.drift)
        #expect(!calm.isWindy && gale.isWindy && !unknown.isWindy)
        #expect(unknown.drift > calm.drift && unknown.drift < gale.drift)
        #expect(scene(report(.windy), at: 12).isWindy)
        // A gust alone still says something, and a hurricane stays watchable.
        #expect(scene(report(wind: WeatherWind(speed: nil, gust: 20)), at: 12).drift > unknown.drift)
        #expect(scene(report(wind: WeatherWind(speed: 100, gust: nil)), at: 12).drift <= HeaderScene.fastest)
    }

    // MARK: Moon and the wind's way

    /// Greenwich on Christmas night of 2026: the Moon rose at 17:40 and stands
    /// highest at two in the morning (JPL Horizons).
    private func christmas(_ hour: Double, _ condition: WeatherCondition = .clear, cover: Double? = nil, place: Bool = true) -> HeaderScene {
        let evening = ISO8601DateFormatter().date(from: "2026-12-25T00:00:00Z")!
        let now = evening.addingTimeInterval(hour * 3600)
        return HeaderScene(WeatherReport(
            now: WeatherNow(temperature: 5, condition: condition, cloudCover: cover), hours: [],
            days: (0..<2).map { day in
                let date = evening.addingTimeInterval(Double(day) * 86_400)
                return DayForecast(
                    date: date, high: 8, low: 1, condition: condition,
                    sunrise: date.addingTimeInterval(8.1 * 3600), sunset: date.addingTimeInterval(15.9 * 3600)
                )
            },
            provider: .sample, fetchedAt: now, location: place ? WeatherLocation(latitude: 51.48, longitude: 0) : nil
        ), now: now)
    }

    @Test func theMoonStandsInTheNightSkyWhileItIsUp() throws {
        // Dark, and not up yet.
        #expect(christmas(17).light == .night && christmas(17).moon == nil)
        let early = try #require(christmas(18).moon), high = try #require(christmas(26).moon)
        #expect(early.across < 0.2 && early.height < 0.1)
        #expect(abs(high.across - 0.5) < 0.2 && high.height > 0.6)
        #expect(high.phase.name == .waningGibbous || high.phase.name == .full)
        // Still up after the sunrise, but the day has none.
        #expect(christmas(9).light == .day && christmas(9).moon == nil)
    }

    @Test func noPlaceNoMoon() {
        #expect(christmas(26, place: false).moon == nil)
        #expect(christmas(26, place: false).light == .night)
    }

    @Test func cloudsDimTheMoonAndAFullCoverHidesIt() throws {
        let clear = try #require(christmas(26).moon), hazy = try #require(christmas(26, .partlyCloudy, cover: 0.7).moon)
        #expect(hazy.strength < clear.strength)
        #expect(christmas(26, .cloudy, cover: 1).moon == nil)
        for condition in [WeatherCondition.rain, .snow, .fog, .unknown] { #expect(christmas(26, condition).moon == nil) }
        // A bolt takes the Moon's room, under a thin cover too.
        #expect(christmas(26, .lightning, cover: 0.6).moon == nil)
    }

    /// Looking south, east is on the left.
    @Test(arguments: [
        (90.0, false), (45, false), (120, false), (270, true), (225, true), (300, true),
        // Along the view, or nobody knows: as it always went.
        (0, false), (180, false), (360, false), (nil, false),
    ] as [(Double?, Bool)])
    func theSkyGoesWhereTheWindDoes(direction: Double?, left: Bool) {
        let wind = WeatherWind(speed: 5, gust: nil, direction: direction)
        #expect(scene(report(wind: wind), at: 12).blowsLeft == left)
    }

    @Test func theHourSaysWhereTheWindComesFromWhenTheReadingDoesnt() {
        let hours = [HourForecast(date: Self.at(12), temperature: 5, condition: .clear, wind: WeatherWind(speed: 9, gust: nil, direction: 270))]
        let scene = scene(report(wind: WeatherWind(speed: 5, gust: nil), hours: hours), at: 12.2)
        #expect(scene.wind == WeatherWind(speed: 5, gust: nil, direction: 270))
        #expect(scene.blowsLeft)
    }

    // MARK: Old and missing reports

    @Test func anOldReadingIsNotTheWeatherNow() {
        let rain = report(at: 10, .rain, wind: WeatherWind(speed: 15, gust: 20))
        #expect(scene(rain, at: 10.6).fall == .rain)
        let old = scene(rain, at: 11)
        #expect(old.fall == nil)
        #expect(!old.isWindy && !old.fog && !old.lightning && !old.hail)
        // The sunrise and sunset still hold.
        #expect(old.light == .day)
        #expect(scene(rain, at: 20).light == .night)
    }

    @Test func anOldForecastsHourStandsInForTheReading() {
        let hours = [HourForecast(
            date: Self.at(14), temperature: 0, condition: .snow, cloudCover: 0.95, wind: WeatherWind(speed: 12, gust: nil)
        )]
        let old = scene(report(at: 10, .clear, hours: hours), at: 14.5)
        #expect(old.fall == .snow)
        #expect(old.clouds == 0.95)
        #expect(old.isWindy)
    }

    /// Words over the sky name what it draws, not an old reading.
    @Test func theSkysConditionIsTheOneItDraws() {
        let hours = [HourForecast(date: Self.at(14), temperature: 0, condition: .snow, cloudCover: 0.95, wind: nil)]
        let report = report(at: 10, .rain, hours: hours)
        #expect(scene(report, at: 10.2).condition == .rain)
        #expect(scene(report, at: 14.5).condition == .snow)
        // Neither is near enough: no word.
        #expect(scene(report, at: 18).condition == .unknown)
    }

    @Test func withoutAReportTheSkyIsPlain() {
        let scene = HeaderScene(nil, now: Self.at(12))
        #expect(scene.light == .unknown)
        #expect(scene.sun == nil && scene.clouds == 0 && scene.fall == nil && !scene.fog && !scene.isWindy)
        #expect(!scene.lightning && !scene.hail)
        // An old report without hours knows no more, and neither does a sky
        // the source has no word for.
        #expect(self.scene(report(at: 8, .cloudy, cover: 0.9), at: 12).clouds == 0)
        #expect(self.scene(report(.unknown), at: 12).clouds == 0)
        #expect(self.scene(report(.unknown, cover: 0.6), at: 12).clouds == 0.6)
    }
}
