import Foundation
import Testing
@testable import HestiaKit

/// What the weather screens show for an instant and for a day (#146). The
/// clock is 14:35 on 2026-12-08 UTC unless said otherwise.
struct WeatherTimelineTests {
    private static let now = at(14, 35)

    /// Hourly from `start` (hours after midnight UTC), the temperature being
    /// the offset unless `change` says otherwise.
    private static func hours(
        from start: Int = 14, count: Int, change: (Int, inout HourForecast) -> Void = { _, _ in }
    ) -> [HourForecast] {
        (start..<(start + count)).map { offset in
            var hour = HourForecast(date: at(offset), temperature: Double(offset), condition: .cloudy)
            change(offset, &hour)
            return hour
        }
    }

    private static func week(sunTimes: Bool = true) -> [DayForecast] {
        (0..<7).map { day in
            DayForecast(
                date: at(0, day: day), high: 9, low: 1, condition: .rain,
                sunrise: sunTimes ? at(7, day: day) : nil, sunset: sunTimes ? at(16, day: day) : nil
            )
        }
    }

    private static func timeline(
        _ weather: WeatherReport, now: Date = now, calendar: Calendar = utc
    ) -> WeatherTimeline {
        WeatherTimeline(weather, now: now, calendar: calendar)
    }

    // MARK: The reading

    @Test func nowIsTheReadingNotTheForecast() throws {
        let reading = try #require(Self.timeline(report(hours: Self.hours(count: 24))).reading(at: Self.now))
        #expect(reading.isNow)
        #expect(reading.temperature == 6 && reading.condition == .partlyCloudy)
    }

    /// An old reading isn't the weather now: the hour underway is.
    @Test func anOldReadingGivesWayToTheHourUnderway() throws {
        let old = report(hours: Self.hours(count: 24), fetchedAt: at(12))
        let reading = try #require(Self.timeline(old).reading(at: Self.now))
        #expect(reading.isNow && reading.condition == .cloudy)
        #expect(abs(reading.temperature - (14 + 35.0 / 60)) < 0.001)
        // With no hour either, the old reading is all there is.
        #expect(Self.timeline(report(fetchedAt: at(12))).reading(at: Self.now)?.temperature == 6)
    }

    /// What the windsock and its words say is the figure beside them.
    @Test func theWholeWindAgreesWithTheFigure() throws {
        var weather = report(hours: Self.hours(count: 24) { offset, hour in
            hour.wind = WeatherWind(speed: 2, gust: Double(offset) / 2, direction: Double(offset) * 10)
        })
        weather.now.wind = WeatherWind(speed: 5, gust: nil, direction: 90)
        let line = Self.timeline(weather)
        let later = try #require(line.reading(at: at(18, 30)))
        #expect(later.air?.gust == later.wind && later.air?.speed == 2 && later.air?.direction == 180)
        // Now has no gust of its own: the forecast's, in the wind of now.
        let now = try #require(line.reading(at: Self.now))
        #expect(now.air?.gust == now.wind && now.air?.speed == 5 && now.air?.direction == 90)
        // The forecast's gust is weaker than the wind measured now.
        weather.now.wind = WeatherWind(speed: 30, gust: nil, direction: 90)
        let strong = try #require(Self.timeline(weather).reading(at: Self.now))
        #expect(strong.wind == 30 && strong.air?.gust == 30 && strong.air?.speed == 30)
    }

    /// Gusts given for some hours only: the others still have their wind.
    @Test func anHourWithoutAGustSaysTheWind() throws {
        var weather = report(hours: Self.hours(count: 24) { offset, hour in
            hour.wind = WeatherWind(speed: 5, gust: offset == 20 ? 12 : nil)
        })
        weather.now.wind = WeatherWind(speed: 5, gust: nil)
        let line = Self.timeline(weather)

        for date in [Self.now, at(17)] {
            let reading = try #require(line.reading(at: date))
            #expect(reading.wind == 5 && reading.air?.speed == 5 && reading.air?.gust == nil && !reading.isGusts)
        }
        let gusty = try #require(line.reading(at: at(20)))
        #expect(gusty.wind == 12 && gusty.air?.gust == 12 && gusty.air?.speed == 5 && gusty.isGusts)
    }

    /// The sky now has the last word on the hour underway.
    @Test func rainFallingNowIsAWetStretch() throws {
        var weather = report(hours: Self.hours(count: 24) { offset, hour in
            if offset == 18 || offset == 19 { hour.condition = .rain }
        })
        weather.now.condition = .rain
        let line = Self.timeline(weather)

        let stretches = line.wetStretches(of: try #require(line.days.first))
        #expect(stretches.map(\.falls) == [.rain, .rain])
        #expect(stretches.map(\.hours) == [
            DateInterval(start: at(14), end: at(15)), DateInterval(start: at(18), end: at(20)),
        ])
        // The hour that is wet only by the sky now has no figure to show: its
        // forecast's were for dry weather.
        #expect(stretches.map { $0.forecast.map(\.date) } == [[], [at(18), at(19)]])
    }

    /// The wind may pass the last known gust before the next hour.
    @Test func aGustTheWindHasPassedIsNotSaid() throws {
        let line = Self.timeline(report(hours: Self.hours(count: 24) { offset, hour in
            hour.wind = offset == 21 ? WeatherWind(speed: 14, gust: nil) : WeatherWind(speed: 5, gust: offset == 20 ? 12 : nil)
        }))
        let reading = try #require(line.reading(at: at(20, 50)))

        #expect(!reading.isGusts && reading.wind == reading.air?.speed)
        #expect(try #require(reading.wind) > 12)
    }

    @Test func betweenTwoHoursItLiesBetweenThem() throws {
        let line = Self.timeline(report(hours: Self.hours(count: 24) { offset, hour in
            hour.feelsLike = Double(offset) - 4
            hour.wind = WeatherWind(speed: 2, gust: Double(offset) / 2)
            if offset == 18 { hour.condition = .rain; hour.precipitationAmount = 1.2 }
        }))
        let reading = try #require(line.reading(at: at(18, 30)))
        #expect(!reading.isNow)
        #expect(abs(reading.temperature - 18.5) < 0.001)
        #expect(abs(reading.feelsLike! - 14.5) < 0.001)
        #expect(line.windIsGusts && abs(reading.wind! - 9.25) < 0.001)
        // The sky and the rain are the hour's own.
        #expect(reading.condition == .rain && reading.rain == .wet(.rain, chance: nil, amount: 1.2))
        #expect(line.reading(at: at(19))?.rain == .dry)
    }

    @Test func theLastHourSpeaksForItselfAndNoFurther() throws {
        let line = Self.timeline(report(hours: Self.hours(count: 4)))
        #expect(line.reading(at: at(17, 59))?.temperature == 17)
        #expect(line.reading(at: at(18)) == nil)
        #expect(line.reading(at: at(20)) == nil)
    }

    @Test func aMissingHourStaysMissing() {
        let line = Self.timeline(report(hours: Self.hours(count: 10).filter { $0.date != at(18) }))
        #expect(line.reading(at: at(17, 30))?.temperature == 17)
        #expect(line.reading(at: at(18, 30)) == nil)
        #expect(line.reading(at: at(19))?.temperature == 19)
        #expect(line.temperature.pieces(in: DateInterval(start: at(14), end: at(23))).count == 2)
        #expect(line.temperature.gaps(in: DateInterval(start: at(14), end: at(2, day: 1))) == [
            DateInterval(start: at(18), end: at(19)), DateInterval(start: at(0, day: 1), end: at(2, day: 1)),
        ])
    }

    @Test func aSourceOfEveryThirdHourJoinsUp() {
        let line = Self.timeline(report(hours: Self.hours(from: 12, count: 24).filter { utc.component(.hour, from: $0.date) % 3 == 0 }))
        #expect(abs(line.reading(at: at(16, 30))!.temperature - 16.5) < 0.001)
    }

    @Test func missingWindIsNotCalm() {
        let line = Self.timeline(report(hours: Self.hours(count: 10) { offset, hour in
            if offset != 18 { hour.wind = WeatherWind(speed: 5, gust: nil) }
        }))
        #expect(!line.windIsGusts)
        #expect(line.reading(at: at(16))?.wind == 5)
        #expect(line.reading(at: at(18, 30))?.wind == nil)
        #expect(line.reading(at: at(18, 30))?.temperature == 18.5)
        #expect(Self.timeline(report(hours: Self.hours(count: 10))).reading(at: at(16))?.wind == nil)
    }

    @Test func aSkyNobodyDescribedIsNotDry() {
        let line = Self.timeline(report(hours: Self.hours(count: 4) { _, hour in hour.condition = .unknown }))
        #expect(line.reading(at: at(16))?.rain == nil)
    }

    /// Rain now and a dry hour in the forecast: the page says one thing.
    @Test func rainNowIsNotCalledDry() {
        let wet = report(now: WeatherNow(temperature: 6, condition: .rain), hours: Self.hours(count: 4))
        #expect(Self.timeline(wet).reading(at: Self.now)?.rain == .wet(.rain, chance: nil, amount: nil))
    }

    // MARK: The line

    /// The curve goes through its hours and never beyond them.
    @Test func theLineNeverOvershoots() {
        let values = [3.0, 3, 9, 9, 2, 5, 5]
        let line = Self.timeline(report(hours: Self.hours(count: values.count) { offset, hour in
            hour.temperature = values[offset - 14]
        })).temperature
        for minute in stride(from: 0, through: 360, by: 5) {
            let value = line.value(at: at(14, minute))!
            let (from, to) = (values[minute / 60], values[min(minute / 60 + 1, values.count - 1)])
            #expect(value >= min(from, to) - 0.001 && value <= max(from, to) + 0.001)
        }
        #expect((0..<7).allSatisfy { abs(line.value(at: at(14 + $0))! - values[$0]) < 0.001 })
    }

    @Test func windIsInTheRegionsUnit() {
        #expect(WeatherText.wind(11.4, locale: Locale(identifier: "sr_RS")).hasPrefix("11"))
        #expect(WeatherText.wind(11.4, locale: Locale(identifier: "ru_RS")) == "11 м/с" || WeatherText.wind(11.4, locale: Locale(identifier: "ru_RS")) == "11\u{a0}м/с")
        #expect(WeatherText.wind(10, locale: Locale(identifier: "en_US")).hasPrefix("22"))
    }

    // MARK: The days

    @Test func todayIsTheNext24HoursAndAnotherDayItsOwn() throws {
        let days = Self.timeline(report(hours: Self.hours(count: 150), days: Self.week())).days
        #expect(days.count == 6)
        #expect(days[0].window == DateInterval(start: at(14), end: at(14, day: 1)))
        #expect(days[0].hours.first?.date == at(14) && days[0].hours.last?.date == at(13, day: 1))
        #expect(days[1].window == DateInterval(start: at(0, day: 1), end: at(0, day: 2)))
        #expect(days[1].hours.count == 24)
    }

    @Test func theHandleStartsAtNowAndAtNoon() {
        let line = Self.timeline(report(hours: Self.hours(count: 150), days: Self.week()))
        #expect(line.start(of: line.days[0]) == Self.now)
        #expect(line.start(of: line.days[2]) == at(12, day: 2))
    }

    @Test func theHandleKeepsToTheHoursThereAre() {
        let line = Self.timeline(report(hours: Self.hours(count: 20), days: Self.week()))
        // Tomorrow ends at 10:00: noon is past the last hour.
        let tomorrow = line.days[1]
        #expect(line.start(of: tomorrow) == at(9, 50, day: 1))
        #expect(line.instant(near: at(23, day: 1), in: tomorrow) == at(9, 50, day: 1))
        // Neither before now nor into the next day.
        #expect(line.instant(near: at(14), in: line.days[0]) == Self.now)
        let full = Self.timeline(report(hours: Self.hours(count: 150), days: Self.week()))
        #expect(full.instant(near: at(0, day: 3), in: full.days[2]) == at(23, 50, day: 2))
        // In steps, so that a drag redraws no more often than it says something new.
        #expect(full.instant(near: at(18, 13), in: full.days[0]) == at(18, 10))
    }

    @Test func aDayWithoutHoursIsToldByItsSummary() {
        let days = Self.timeline(report(hours: Self.hours(count: 13), days: Self.week())).days
        #expect(!days[0].hours.isEmpty)
        // 00, 01 and 02 are no day.
        #expect(days[1].hours.isEmpty && days[1].summary?.high == 9)
        #expect(days[5].hours.isEmpty && days[5].summary != nil)
        let bare = Self.timeline(report(days: Self.week())).days
        #expect(bare.count == 6 && bare.allSatisfy { $0.hours.isEmpty })
        // Today is there even when the source has nothing on it.
        #expect(Self.timeline(report()).days.map(\.index) == [0])
    }

    @Test(arguments: [(3, 29, 23), (10, 25, 25)])
    func aDayKeepsItsLengthWhenTheClocksChange(month: Int, day: Int, length: Int) throws {
        var belgrade = Calendar(identifier: .gregorian)
        belgrade.timeZone = try #require(TimeZone(identifier: "Europe/Belgrade"))
        let eve = try #require(belgrade.date(from: DateComponents(year: 2026, month: month, day: day - 1, hour: 20)))
        let hours = (0..<72).map { HourForecast(date: eve.addingTimeInterval(Double($0) * 3600), temperature: Double($0), condition: .clear) }
        let line = Self.timeline(report(hours: hours, fetchedAt: eve), now: eve, calendar: belgrade)
        let changing = line.days[1]
        #expect(changing.window.duration == Double(length) * 3600 && changing.hours.count == length)
        #expect(belgrade.component(.hour, from: line.start(of: changing)) == 12)
        // The next 24 hours are 24 hours all the same.
        #expect(line.days[0].window.duration == 24 * 3600 && line.days[0].hours.count == 24)
    }

    // MARK: The sun

    @Test func nightsAndTheSunsTimes() {
        let days = Self.timeline(report(hours: Self.hours(count: 150), days: Self.week())).days
        #expect(days[0].nights == [DateInterval(start: at(16), end: at(7, day: 1))])
        #expect(days[0].turns.map(\.date) == [at(16), at(7, day: 1)])
        #expect(days[0].turns.map(\.isSunrise) == [false, true])
        #expect(days[1].nights == [
            DateInterval(start: at(0, day: 1), end: at(7, day: 1)), DateInterval(start: at(16, day: 1), end: at(0, day: 2)),
        ])
        #expect(days[1].turns.map(\.isExact) == [true, true])
    }

    /// Home Assistant names only the next ones: the days after shade the night
    /// but give no minute.
    @Test func aGuessedSunriseIsNotGivenAsATime() {
        var weather = report(hours: Self.hours(count: 48), days: Self.week(sunTimes: false))
        weather.sun = WeatherSun(nextSunrise: at(7, day: 1), nextSunset: at(16))
        let days = Self.timeline(weather).days
        #expect(days[0].turns.map(\.isExact) == [true, true])
        #expect(days[1].turns.map(\.isExact) == [true, false])
        #expect(Self.timeline(report(hours: Self.hours(count: 48))).days[1].nights.isEmpty)
    }

    // MARK: The sky

    @Test(.tags(.good)) func theSkyFollowsTheHourAndTheDaysSummary() {
        let line = Self.timeline(report(
            now: WeatherNow(temperature: 6, condition: .clear), hours: Self.hours(count: 24) { offset, hour in
                if offset >= 15 { hour.condition = .snow }
            }, days: Self.week()
        ))
        #expect(line.scene(at: Self.now, in: line.days[0]).fall == nil)
        // Ten minutes on the forecast speaks, for the words and the sky alike.
        let soon = line.scene(at: at(15, 10), in: line.days[0])
        #expect(soon.fall == .snow && soon.light == .day)
        #expect(line.scene(at: at(22), in: line.days[0]).light == .night)
        // No hours: the day's own sky, at noon.
        let far = line.scene(at: line.start(of: line.days[4]), in: line.days[4])
        #expect(far.fall == .rain && far.light == .day)
    }

    /// Some sources give every third hour: the words and the sky agree all the
    /// way to the next.
    @Test func theSkyOfAnEveryThirdHourLastsUntilTheNext() {
        let line = Self.timeline(report(
            now: WeatherNow(temperature: 6, condition: .clear), hours: Self.hours(count: 24) { offset, hour in
                if offset >= 6 { hour.condition = .rain }
            }.enumerated().filter { $0.offset.isMultiple(of: 3) }.map(\.element), days: Self.week()
        ))
        for hours in stride(from: 1.0, to: 20, by: 0.5) {
            let instant = Self.now.addingTimeInterval(hours * 3600)
            let isWet = line.reading(at: instant)?.condition == .rain
            #expect((line.scene(at: instant, in: line.days[0]).fall == .rain) == isWet, "\(hours) h")
        }
        #expect(line.scene(at: Self.now.addingTimeInterval(15 * 3600), in: line.days[0]).fall == .rain)
    }

    @Test func aChosenInstantIsShownOnlyWhileItLiesAheadInItsDay() {
        let line = Self.timeline(report(hours: Self.hours(count: 72), days: Self.week()))
        let (today, tomorrow) = (line.days[0], line.days[1])
        let ahead = Self.now.addingTimeInterval(3 * 3600)
        #expect(line.shown(ahead, in: today) == ahead)
        #expect(line.shown(nil, in: today) == Self.now)
        // The clock has passed it.
        #expect(line.shown(Self.now.addingTimeInterval(-600), in: today) == Self.now)
        // Another day's.
        #expect(line.shown(ahead, in: line.days[2]) == line.start(of: line.days[2]))
        #expect(line.shown(tomorrow.window.end, in: tomorrow) == line.start(of: tomorrow))
    }

    /// Rain is drawn only over the hours the source spoke of.
    @Test func anHourLeftOutIsNobodysSpan() {
        var hours = Self.hours(count: 24)
        let missing = hours.remove(at: 4).date
        let today = Self.timeline(report(hours: hours, days: Self.week())).days[0]
        #expect(today.spans.count == today.hours.count)
        #expect(!today.spans.contains { $0.start <= missing && missing < $0.end })
        #expect(today.spans.allSatisfy { today.window.start <= $0.start && $0.end <= today.window.end })
        #expect(today.spans[3].duration == 3600)
    }
}
