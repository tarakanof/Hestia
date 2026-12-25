import Foundation
@testable import HestiaKit
import Testing

/// What the season and the wind do to the scene, and the snow that lies (#151).
struct LandscapeTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func date(_ month: Int, _ day: Int = 15, _ hour: Int = 12) -> Date {
        utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private static func snow(_ hours: ClosedRange<Double>, _ amount: Double?, _ condition: WeatherCondition = .snow, before now: Date) -> [HourForecast] {
        stride(from: hours.lowerBound, through: hours.upperBound, by: 1).map {
            HourForecast(date: now.addingTimeInterval(-$0 * 3600), temperature: -2, condition: condition, precipitationAmount: amount)
        }.sorted { $0.date < $1.date }
    }

    private static func report(
        _ now: Date, _ condition: WeatherCondition = .partlyCloudy, _ temperature: Double = 5,
        wind: WeatherWind? = WeatherWind(speed: 7, gust: nil), hours: [HourForecast] = [], latitude: Double? = 45
    ) -> WeatherReport {
        WeatherReport(
            now: WeatherNow(temperature: temperature, condition: condition, wind: wind), hours: hours, days: [],
            provider: .sample, fetchedAt: now,
            location: latitude.flatMap { WeatherLocation(latitude: $0, longitude: 20) }
        )
    }

    private static func scene(
        _ now: Date, _ condition: WeatherCondition = .partlyCloudy, _ temperature: Double = 5,
        wind: WeatherWind? = WeatherWind(speed: 7, gust: nil), hours: [HourForecast] = [], latitude: Double? = 45
    ) -> HeaderScene {
        HeaderScene(report(now, condition, temperature, wind: wind, hours: hours, latitude: latitude), now: now, calendar: utc)
    }

    // MARK: Season

    @Test(arguments: [
        (1, Season.winter), (2, .winter), (3, .summer), (5, .summer), (8, .summer), (9, .autumn), (11, .autumn), (12, .winter),
    ])
    func theSeasonIsTheMonthsAndTurnedRoundInTheSouth(month: Int, season: Season) {
        #expect(Self.scene(Self.date(month)).landscape?.season == season)
        // Nobody says where: the northern half, where most people live.
        #expect(Self.scene(Self.date(month), latitude: nil).landscape?.season == season)
        let turned = (month + 5) % 12 + 1
        #expect(Self.scene(Self.date(turned), latitude: -34).landscape?.season == season)
    }

    @Test func theMonthsAreTheGregorianOnesByThePanelsClock() {
        var islamic = Calendar(identifier: .islamicUmmAlQura)
        islamic.timeZone = Self.utc.timeZone
        #expect(Season(at: Self.date(10), isSouth: false, calendar: islamic) == .autumn)
        var west = Self.utc
        west.timeZone = TimeZone(secondsFromGMT: -5 * 3600)!
        // Still August there.
        #expect(Season(at: Self.date(9, 1, 2), isSouth: false, calendar: west) == .summer)
        #expect(Season(at: Self.date(9, 1, 2), isSouth: false, calendar: Self.utc) == .autumn)
    }

    // MARK: What flies

    @Test(arguments: [(10, Flight.Kind.leaves), (6, .petals), (4, .petals)])
    func theSeasonsOwnFliesFromAFreshWind(month: Int, kind: Flight.Kind) throws {
        func flight(_ speed: Double?, gust: Double? = nil) -> Flight? {
            Self.scene(Self.date(month), wind: WeatherWind(speed: speed, gust: gust)).landscape?.flight
        }
        #expect(flight(4) == nil)
        let fresh = try #require(flight(5)), storm = try #require(flight(15))
        #expect(fresh.kind == kind && storm.kind == kind)
        #expect(0 < fresh.strength && fresh.strength < storm.strength && storm.strength <= 1)
        // A gust says a wind of a good half of it.
        #expect(flight(nil, gust: 6) == nil && flight(nil, gust: 10)?.kind == kind)
        #expect(Self.scene(Self.date(month), wind: nil).landscape?.flight == nil)
    }

    @Test func aBareWindyWinterDayHasNothingInTheAir() {
        let scene = Self.scene(Self.date(1), .windy, -3, wind: WeatherWind(speed: 14, gust: 20))
        #expect(scene.landscape?.season == .winter && scene.landscape?.flight == nil && scene.landscape?.snowLies == false)
        #expect(scene.fall == nil && scene.isWindy)
    }

    @Test(arguments: WeatherCondition.allCases)
    func noLeavesOrPetalsWhileItSnowsOrPours(condition: WeatherCondition) throws {
        for month in [6, 10] {
            let flight = Self.scene(Self.date(month), condition, wind: WeatherWind(speed: 9, gust: nil)).landscape?.flight
            switch condition {
            case .snow, .sleet, .hail, .heavyRain, .thunderstorm: #expect(flight == nil)
            case .rain, .drizzle:
                let dry = try #require(Self.scene(Self.date(month), wind: WeatherWind(speed: 9, gust: nil)).landscape?.flight)
                #expect(try #require(flight).strength < dry.strength)
            default: #expect(flight != nil)
            }
        }
    }

    // MARK: Snow that lies

    @Test func snowLiesAfterAboutAMillimetreInTwoDaysWhileItIsCold() {
        let now = Self.date(1)
        func lies(_ hours: [HourForecast], _ temperature: Double = 0) -> Bool {
            Self.scene(now, .cloudy, temperature, hours: hours).landscape?.snowLies == true
        }
        #expect(lies(Self.snow(5...8, 0.3, before: now)))
        #expect(!lies(Self.snow(5...8, 0.2, before: now)))
        #expect(lies(Self.snow(5...8, 0.3, before: now), 1.5))
        #expect(!lies(Self.snow(5...8, 0.3, before: now), 1.6))
        // Older than two days, still to come, rain, or nobody says how much.
        #expect(!lies(Self.snow(49...60, 1, before: now)))
        #expect(!lies(Self.snow(-6 ... -1, 1, before: now)))
        #expect(!lies(Self.snow(5...8, 3, .rain, before: now)))
        #expect(!lies(Self.snow(5...8, nil, before: now)))
        #expect(!lies([]))
        // Half of a sleet is snow.
        #expect(lies(Self.snow(5...8, 0.5, .sleet, before: now)) && !lies(Self.snow(5...8, 0.4, .sleet, before: now)))
    }

    @Test func theHourUnderwayCountsAsFarAsItHasCome() {
        let now = Self.date(1)
        let hour = HourForecast(date: now.addingTimeInterval(-900), temperature: -2, condition: .snow, precipitationAmount: 2)
        #expect(abs(Self.report(now, hours: [hour]).snowfall(before: now) - 0.5) < 0.001)
    }

    /// Wind over lying snow lifts it, low, in any season it lies in; in a
    /// lighter wind it rests.
    @Test func onlySnowThatLiesDriftsAndItBuriesTheLeaves() {
        for month in [1, 4, 11] {
            let now = Self.date(month)
            let hours = Self.snow(5...8, 1, before: now)
            #expect(Self.scene(now, .cloudy, -2, hours: hours).landscape?.flight?.kind == .driftingSnow)
            #expect(Self.scene(now, .cloudy, -2, wind: WeatherWind(speed: 3, gust: nil), hours: hours).landscape?.flight == nil)
            #expect(Self.scene(now, .snow, -2, hours: hours).landscape?.flight?.kind == .driftingSnow)
        }
    }

    // MARK: Trees and smoke

    @Test func theTreesLeanWithTheWindAndNeverLieDown() throws {
        let leans = try [0.0, 3, 8, 15, 60].map {
            try #require(Self.scene(Self.date(6), wind: WeatherWind(speed: $0, gust: nil)).landscape)
        }
        #expect(leans[0].lean == 0 && leans[0].sway > 0)
        #expect(leans.map(\.lean) == leans.map(\.lean).sorted() && leans.map(\.sway) == leans.map(\.sway).sorted())
        #expect(leans[4].lean <= 0.4 && leans[3].lean > leans[2].lean)
        // Gusts a half metre a second apart make the same picture.
        #expect(Self.scene(Self.date(6), wind: WeatherWind(speed: 6.1, gust: nil)).landscape
            == Self.scene(Self.date(6), wind: WeatherWind(speed: 6.3, gust: nil)).landscape)
        // Strong by its name alone: the streaks and the trees agree.
        #expect(try #require(Self.scene(Self.date(6), .windy, wind: nil).landscape).lean > leans[1].lean)
    }

    @Test func smokeRisesBelowNineDegreesAndLiesDownInTheWind() throws {
        func land(_ temperature: Double, _ speed: Double = 0) throws -> Landscape {
            try #require(Self.scene(Self.date(11), .cloudy, temperature, wind: WeatherWind(speed: speed, gust: nil)).landscape)
        }
        #expect(try land(9).smoke == 0 && land(20).smoke == 0)
        #expect(try 0 < land(7).smoke && land(7).smoke < land(3).smoke && land(-10).smoke == 1)
        #expect(try land(0).smokeTilt == 0)
        #expect(try land(0, 4).smokeTilt < land(0, 12).smokeTilt && land(0, 40).smokeTilt < 1)
    }

    @Test func withoutAReportOnlyTheSeasonIsKnown() {
        let land = HeaderScene(nil, now: Self.date(10), calendar: Self.utc).landscape
        #expect(land == Landscape(season: .autumn))
        // An old reading's cold and wind aren't now's.
        let old = HeaderScene(Self.report(Self.date(10), .clear, -5), now: Self.date(10, 15, 14), calendar: Self.utc)
        #expect(old.landscape == Landscape(season: .autumn))
    }

    // MARK: Effects

    @Test func calmTakesTheLandscapeAndStillKeepsThePicture() {
        let now = Self.date(1)
        let scene = Self.scene(now, .cloudy, -2, hours: Self.snow(5...8, 1, before: now))
        #expect(scene.shown(with: .all) == scene && scene.shown(with: .still) == scene)
        let calm = scene.shown(with: .calm)
        #expect(calm.landscape == nil)
        #expect(calm.clouds == scene.clouds && calm.drift == scene.drift && calm.fall == scene.fall)
    }

    // MARK: Past hours

    private static func forecast(_ from: Date, _ count: Int, _ condition: WeatherCondition, _ amount: Double, latitude: Double? = 45, provider: WeatherProvider = .apple) -> WeatherReport {
        WeatherReport(
            now: WeatherNow(temperature: -1, condition: condition),
            hours: (0..<count).map {
                HourForecast(date: from.addingTimeInterval(Double($0) * 3600), temperature: -1, condition: condition, precipitationAmount: amount)
            },
            days: [], provider: provider, fetchedAt: from.addingTimeInterval(300),
            location: latitude.flatMap { WeatherLocation(latitude: $0, longitude: 20) }
        )
    }

    @Test func pastHoursComeFromTheReportsBeforeAndAreKeptForTwoDays() {
        let start = Self.date(1, 10, 0)
        var kept = Self.forecast(start, 24, .snow, 0.5)
        for hour in 1...80 {
            let now = start.addingTimeInterval(Double(hour) * 3600)
            // Asked five minutes past the hour, so 47 whole ones fit. It stops snowing after ten.
            kept = Self.forecast(now, 24, hour < 10 ? .snow : .cloudy, hour < 10 ? 0.5 : 0).keepingPast(of: kept)
            let past = kept.past ?? []
            #expect(past.count == min(hour, 47))
            #expect(past.allSatisfy { $0.date < now && $0.date >= now.addingTimeInterval(-Double(48) * 3600 - 300) })
            #expect(Set(past.map(\.date)).count == past.count)
            #expect(abs(kept.snowfall(before: now) - Double(max(min(hour, 10) - max(hour - 47, 0), 0)) * 0.5) < 0.001, "\(hour)")
        }
    }

    /// The forecast of an hour gives way to what a later report said of it.
    @Test func aLaterWordOnAnHourWins() {
        let start = Self.date(1, 10, 0)
        let promised = Self.forecast(start, 24, .snow, 1)
        let dry = Self.forecast(start.addingTimeInterval(3600), 24, .cloudy, 0).keepingPast(of: promised)
        let later = Self.forecast(start.addingTimeInterval(4 * 3600), 24, .cloudy, 0).keepingPast(of: dry)
        #expect(later.past?.count == 4)
        #expect(later.snowfall(before: start.addingTimeInterval(4 * 3600)) == 1)
    }

    /// What was forecast more than a day ahead is no record of what fell.
    @Test func anOldForecastIsNoRecord() {
        let start = Self.date(1, 10, 0)
        let back = Self.forecast(start.addingTimeInterval(40 * 3600), 24, .cloudy, 0).keepingPast(of: Self.forecast(start, 60, .snow, 1))
        #expect(back.past?.last?.date == start.addingTimeInterval(24 * 3600))
    }

    @Test func anotherPlacesSnowIsNotThisOnes() {
        let start = Self.date(1, 10, 0), next = start.addingTimeInterval(3600)
        let here = Self.forecast(start, 24, .snow, 2)
        #expect(Self.forecast(next, 24, .cloudy, 0, latitude: 50).keepingPast(of: here).past == nil)
        #expect(Self.forecast(next, 24, .cloudy, 0, provider: .homeAssistant).keepingPast(of: here).past?.count == 1)
        // Another source that doesn't say where.
        #expect(Self.forecast(next, 24, .cloudy, 0, latitude: nil, provider: .homeAssistant).keepingPast(of: here).past == nil)
        #expect(Self.forecast(next, 24, .cloudy, 0).keepingPast(of: nil).past == nil)
    }

    @Test func aReportKeptByAnOlderHestiaLoads() throws {
        let report = Self.forecast(Self.date(1), 2, .snow, 1)
        let data = try JSONEncoder().encode(report)
        #expect(!String(decoding: data, as: UTF8.self).contains("past"))
        #expect(try JSONDecoder().decode(WeatherReport.self, from: data) == report)
        let grown = Self.forecast(Self.date(1, 15, 14), 2, .snow, 1).keepingPast(of: report)
        #expect(grown.past?.count == 2)
        #expect(try JSONDecoder().decode(WeatherReport.self, from: JSONEncoder().encode(grown)) == grown)
    }

    // MARK: The weather screens

    /// Another instant's sky has that instant's snow and wind.
    @Test func theForecastsSkyCountsTheSnowUpToItsInstant() throws {
        let now = Self.date(1, 10, 0)
        var report = Self.forecast(now, 72, .cloudy, 0)
        for index in 10..<14 {
            report.hours[index].condition = .snow
            report.hours[index].precipitationAmount = 1
        }
        for index in report.hours.indices { report.hours[index].wind = WeatherWind(speed: 8, gust: nil) }
        let timeline = WeatherTimeline(report, now: now.addingTimeInterval(300), calendar: Self.utc)
        func land(_ hours: Double) throws -> Landscape {
            let date = now.addingTimeInterval(hours * 3600)
            let day = try #require(timeline.days.last { $0.window.start <= date })
            return try #require(timeline.scene(at: date, in: day).landscape)
        }
        #expect(try !land(9).snowLies && land(9).flight == nil)
        #expect(try land(20).snowLies && land(20).flight?.kind == .driftingSnow)
        #expect(try !land(63).snowLies)
    }
}
