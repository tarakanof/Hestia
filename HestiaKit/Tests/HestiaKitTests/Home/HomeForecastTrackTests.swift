import Foundation
import Testing
@testable import HestiaKit

private func zoned(_ zone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private let gmt = zoned()
/// Clocks go forward on 29 March 2026 at 2:00 and back on 25 October at 3:00.
private let belgrade = zoned("Europe/Belgrade")

private func on(_ month: Int, _ day: Int, _ hour: Int = 0, in calendar: Calendar = gmt) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

/// Made-up hours from `start`, one every `step` hours.
private func report(
    from start: Date, count: Int, step: Int = 1, wet: Set<Int> = [], skipping: Set<Int> = []
) -> WeatherReport {
    let hours = (0..<count).filter { !skipping.contains($0) }.map { index in
        HourForecast(
            date: start.addingTimeInterval(Double(index * step) * 3600), temperature: Double(index % 7),
            condition: wet.contains(index) ? .rain : .cloudy
        )
    }
    return WeatherReport(now: WeatherNow(temperature: 99, condition: .clear), hours: hours, days: [], provider: .sample, fetchedAt: start)
}

private func hourNumbers(_ dates: [Date], _ calendar: Calendar = gmt) -> [Int] {
    dates.map { calendar.component(.hour, from: $0) }
}

struct HomeForecastTrackTests {
    /// Home Assistant says nothing about daylight for most of its hours: the
    /// report's own sunrise and sunset tell, so a night hour gets the moon.
    @Test func theSunTimesSayWhichHoursAreNightWhenTheSourceDoesNot() {
        var forecast = report(from: on(12, 22, 12), count: 72)
        forecast.sun = WeatherSun(nextSunrise: on(12, 23, 7), nextSunset: on(12, 22, 16))
        let track = HomeForecastTrack(forecast, now: on(12, 22, 12), calendar: gmt)
        #expect(track.hour(at: on(12, 22, 15))?.isDaylight == true)
        #expect(track.hour(at: on(12, 22, 16))?.isDaylight == false)
        #expect(track.hour(at: on(12, 23, 6))?.isDaylight == false)
        #expect(track.hour(at: on(12, 23, 7))?.isDaylight == true)
        // Days on, the same times still tell.
        #expect(track.hour(at: on(12, 24, 23))?.isDaylight == false)
    }

    /// The source's word wins, and with neither nobody knows.
    @Test func aForecastKeepsItsOwnDaylight() {
        var forecast = report(from: on(12, 22, 22), count: 2)
        #expect(HomeForecastTrack(forecast, now: on(12, 22, 12), calendar: gmt).hours.map(\.isDaylight) == [nil, nil])
        forecast.hours[0].isDaylight = true
        forecast.sun = WeatherSun(nextSunrise: on(12, 23, 7), nextSunset: on(12, 23, 16))
        #expect(HomeForecastTrack(forecast, now: on(12, 22, 12), calendar: gmt).hours.map(\.isDaylight) == [true, false])
    }

    @Test func coversOnlyTheHoursTheSourceGave() {
        let track = HomeForecastTrack(report(from: on(12, 22, 14), count: 4), now: on(12, 22, 14), calendar: gmt)
        #expect(track.hour(at: on(12, 22, 13)) == nil)
        #expect(track.hour(at: on(12, 22, 17).addingTimeInterval(3599))?.date == on(12, 22, 17))
        #expect(track.hour(at: on(12, 22, 18)) == nil)
    }

    /// A report up to a day old still holds yesterday's hours; a past day
    /// says it has no forecast.
    @Test func dropsPastDays() {
        let track = HomeForecastTrack(report(from: on(12, 21, 20), count: 8), now: on(12, 22, 3), calendar: gmt)
        #expect(track.hours.first?.date == on(12, 22))
        #expect(HomeForecastTrack(report(from: on(12, 20), count: 8), now: on(12, 22), calendar: gmt).hours.isEmpty)
    }

    /// The hours gone by that earlier reports told of stay on the strip, up to
    /// where this one begins.
    @Test func keepsTheHoursGoneBy() {
        let earlier = report(from: on(12, 21, 20), count: 24)
        let track = HomeForecastTrack(
            report(from: on(12, 22, 3), count: 8).keepingPast(of: earlier), now: on(12, 22, 3), calendar: gmt
        )
        #expect(track.hours.first?.date == on(12, 21, 20) && track.runs.count == 1)
        #expect(track.hour(at: on(12, 21, 23))?.temperature == 3)
        // The hour both tell of is the later report's.
        #expect(track.hour(at: on(12, 22, 3))?.temperature == 0)
        #expect(track.hours.count == 15)
    }

    /// Hours neither report told of stay without a forecast.
    @Test func anHourGoneByReachesNoFurtherThanItWasTold() {
        let track = HomeForecastTrack(
            report(from: on(12, 22, 12), count: 4).keepingPast(of: report(from: on(12, 22, 9), count: 1)),
            now: on(12, 22, 12), calendar: gmt
        )
        #expect(track.hours.first?.end == on(12, 22, 10))
        #expect(track.gaps(in: DateInterval(start: on(12, 22, 9), end: on(12, 22, 13))) == [DateInterval(start: on(12, 22, 10), end: on(12, 22, 12))])
    }

    /// A sparse entry from before midnight still speaks for today's first
    /// hours; one that ends at midnight doesn't.
    @Test func keepsAnEntryThatReachesIntoToday() {
        let track = HomeForecastTrack(report(from: on(12, 21, 23), count: 3, step: 3), now: on(12, 22), calendar: gmt)
        #expect(track.hour(at: on(12, 22, 1))?.date == on(12, 21, 23))
        #expect(track.gaps(in: DateInterval(start: on(12, 22), end: on(12, 22, 8))).isEmpty)
    }

    /// The school day ends at 14:00 and the rain begins then: one place on the
    /// axis.
    @Test func rainStartsWhereItsHourDoesOnTheScalesAxis() {
        let track = HomeForecastTrack(report(from: on(12, 22, 9), count: 12, wet: [5, 6]), now: on(12, 22, 9), calendar: gmt)
        let axis = TimeAxis(origin: on(12, 22), hourWidth: 33)
        let onset = track.hours.first { $0.wet != nil }!
        #expect(axis.x(of: onset.date) == axis.x(of: on(12, 22, 14)))
        #expect(axis.length(of: DateInterval(start: onset.date, end: onset.end)) == 33)
    }

    @Test func namesAboutEveryTwoHoursAtOddHoursSoMidnightStaysClear() {
        let track = HomeForecastTrack(report(from: on(12, 22, 20), count: 9), now: on(12, 22, 20), calendar: gmt)
        #expect(hourNumbers(track.samples(calendar: gmt).map(\.date)) == [21, 23, 1, 3])
    }

    /// A source with every third hour has each of its own times named.
    @Test func aSparseSourceIsSampledAtItsOwnHours() {
        let track = HomeForecastTrack(report(from: on(12, 22, 12), count: 4, step: 3), now: on(12, 22, 12), calendar: gmt)
        #expect(hourNumbers(track.samples(calendar: gmt).map(\.date)) == [12, 15, 18, 21])
        #expect(track.runs.count == 1)
        #expect(track.hour(at: on(12, 22, 14))?.date == on(12, 22, 12))
    }

    /// Hourly at first and every sixth hour later: each entry reaches by its
    /// own neighbours, and the later ones are still named.
    @Test func aForecastThatThinsOutKeepsNamingItsEntries() {
        let head = report(from: on(12, 22), count: 6)
        var thinning = head
        thinning.hours += [8, 14, 20].map {
            HourForecast(date: on(12, 22, $0), temperature: 4, condition: .cloudy)
        }
        let track = HomeForecastTrack(thinning, now: on(12, 22), calendar: gmt)
        #expect(hourNumbers(track.samples(calendar: gmt).map(\.date)) == [1, 3, 5, 8, 14, 20])
        #expect(track.hour(at: on(12, 22, 16))?.date == on(12, 22, 14))
        #expect(track.hour(at: on(12, 22, 17)) == nil)
        #expect(track.hour(at: on(12, 22, 1).addingTimeInterval(3600))?.date == on(12, 22, 2))
    }

    @Test func theTraceBreaksWhereHoursAreMissing() {
        let track = HomeForecastTrack(
            report(from: on(12, 22, 8), count: 10, skipping: [3, 4]), now: on(12, 22, 8), calendar: gmt
        )
        #expect(track.runs.map { hourNumbers($0.map(\.date)) } == [[8, 9, 10], [13, 14, 15, 16, 17]])
    }

    @Test func tellsTheStretchesOfADayWithoutAForecast() {
        let track = HomeForecastTrack(report(from: on(12, 22, 14), count: 20), now: on(12, 22, 14), calendar: gmt)
        let today = DateInterval(start: on(12, 22), end: on(12, 23))
        let tomorrow = DateInterval(start: on(12, 23), end: on(12, 24))
        let after = DateInterval(start: on(12, 24), end: on(12, 25))
        #expect(track.gaps(in: today) == [DateInterval(start: on(12, 22), end: on(12, 22, 14))])
        #expect(track.gaps(in: tomorrow) == [DateInterval(start: on(12, 23, 10), end: on(12, 24))])
        #expect(track.gaps(in: after) == [after])
    }

    /// An axis hour is named where no forecast sample is near enough to be
    /// named instead.
    @Test func theScaleNamesItsOwnHoursOnlyWhereTheForecastDoesNot() {
        let track = HomeForecastTrack(report(from: on(12, 22, 9), count: 5), now: on(12, 22, 9), calendar: gmt)
        let axis = stride(from: 1, to: 24, by: 2).map { on(12, 22, $0) }
        #expect(hourNumbers(track.unsampled(axis, calendar: gmt)) == [1, 3, 5, 7, 15, 17, 19, 21, 23])
    }

    /// By elapsed time: a skipped hour crowds no names, the repeated one
    /// adds none.
    @Test func clockChangesKeepSamplesTwoHoursApart() {
        for (month, day) in [(3, 29), (10, 25)] {
            let midnight = on(month, day, in: belgrade)
            let track = HomeForecastTrack(report(from: midnight, count: 30), now: midnight, calendar: belgrade)
            let dates = track.samples(calendar: belgrade).map(\.date)
            #expect(zip(dates, dates.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= 7200 })
            #expect(Set(hourNumbers(dates, belgrade)).allSatisfy { !$0.isMultiple(of: 2) })
        }
    }

    // MARK: The compact strip

    @Test func todayIsTheNextTwelveHoursWithTheUncoveredOnesEmpty() {
        let now = on(12, 22, 14).addingTimeInterval(1200)
        let track = HomeForecastTrack(report(from: on(12, 22, 14), count: 3, wet: [1]), now: now, calendar: gmt)
        let slots = track.slots(on: on(12, 22), now: now, calendar: gmt)
        #expect(slots.count == 12)
        #expect(hourNumbers(slots.map(\.date)) == [14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 0, 1])
        #expect(slots.map { $0.hour != nil } == [true, true, true] + Array(repeating: false, count: 9))
        #expect(slots[1].hour?.wet == .rain)
    }

    /// Two hours to a column, and rain in either is the one shown.
    @Test func anotherDayIsItsOwnTwelveColumns() {
        let track = HomeForecastTrack(report(from: on(12, 22, 14), count: 24, wet: [13]), now: on(12, 22, 14), calendar: gmt)
        let slots = track.slots(on: on(12, 23), now: on(12, 22, 14), calendar: gmt)
        #expect(hourNumbers(slots.map(\.date)) == Array(stride(from: 0, to: 24, by: 2)))
        #expect(slots[1].hour?.wet == .rain)
        #expect(slots[1].hour?.date == on(12, 23, 3))
        #expect(slots[1].date == on(12, 23, 2))
        #expect(slots[7].hour == nil)
        #expect(track.slots(on: on(12, 21), now: on(12, 22, 14), calendar: gmt).allSatisfy { $0.hour == nil })
    }

    @Test func aReportWithoutHoursCoversNothing() {
        let track = HomeForecastTrack(report(from: on(12, 22), count: 0), now: on(12, 22), calendar: gmt)
        #expect(track.hours.isEmpty)
        #expect(track.temperatures == nil)
        #expect(track.gaps(in: DateInterval(start: on(12, 22), end: on(12, 23))).count == 1)
    }
}
