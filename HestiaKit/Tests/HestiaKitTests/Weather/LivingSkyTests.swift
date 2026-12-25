import Foundation
import Testing
@testable import HestiaKit

/// Living sky's handle (#154): what stands in the sky at an instant and how
/// high, and the 24-hour ring. The clock is 14:35 on 2026-12-08 UTC.
struct LivingSkyTests {
    private static func timeline(sunTimes: Bool = true, place: Bool = true, daylight: Bool? = nil) -> WeatherTimeline {
        let weather = WeatherReport(
            now: WeatherNow(temperature: 5, condition: .cloudy, isDaylight: daylight),
            hours: (0..<48).map { HourForecast(date: at(14 + $0), temperature: 5, condition: .cloudy, isDaylight: daylight) },
            days: (0..<8).map {
                DayForecast(
                    date: at(0, day: $0), high: 9, low: 1, condition: .cloudy,
                    sunrise: sunTimes ? at(7, day: $0) : nil, sunset: sunTimes ? at(16, day: $0) : nil
                )
            },
            provider: .sample, fetchedAt: at(14, 35), location: place ? WeatherLocation(latitude: 45, longitude: 20) : nil
        )
        return WeatherTimeline(weather, now: at(14, 35), calendar: utc)
    }

    @Test func theSunIsLowAtItsEndsAndHighestAtNoon() {
        let timeline = Self.timeline()
        let (rise, noon, set) = (timeline.body(at: at(7, 1, day: 1)), timeline.body(at: at(11, 30, day: 1)), timeline.body(at: at(15, 59, day: 1)))
        #expect([rise, noon, set].allSatisfy { $0.kind == .sun })
        #expect(rise.height < 0.05 && set.height < 0.05 && noon.height > 0.99)
    }

    /// Whatever the clouds do, the Moon is the handle while it is up; its place
    /// is `MoonPosition`'s.
    @Test func atNightItIsTheMoonWhileThatIsUp() throws {
        let timeline = Self.timeline()
        let place = try #require(WeatherLocation(latitude: 45, longitude: 20))
        var seen = Set<Bool>()
        for hour in 17..<31 {
            let date = at(hour, day: 5)
            let body = timeline.body(at: date)
            let moon = MoonPosition(at: date, from: place)
            seen.insert(moon.isUp)
            #expect(body.kind == (moon.isUp ? .moon(MoonPhase(at: date)) : .none), "\(hour)")
            #expect(moon.isUp || body.height == 0)
        }
        // A young Moon goes down in the evening.
        #expect(seen == [true, false])
        // Nobody says where: no Moon, as in the scene.
        #expect(Self.timeline(place: false).body(at: at(20)).kind == .none)
    }

    /// The path has no jump where the sun gives way to the Moon.
    @Test func thePathIsUnbroken() {
        let timeline = Self.timeline()
        let heights = stride(from: 0.0, through: 160 * 3600, by: 300).map { timeline.body(at: at(14).addingTimeInterval($0)).height }
        #expect(heights.allSatisfy { (0...1).contains($0) })
        #expect(zip(heights, heights.dropFirst()).allSatisfy { abs($0 - $1) < 0.12 })
    }

    @Test func withoutSunTimesTheSourcesWordDecides() {
        #expect(Self.timeline(sunTimes: false, daylight: true).body(at: at(20)).kind == .sun)
        #expect(Self.timeline(sunTimes: false, place: false, daylight: false).body(at: at(20)).kind == .none)
        #expect(Self.timeline(sunTimes: false, daylight: nil).body(at: at(20)) == SkyBody(kind: .none, height: 0))
    }

    // MARK: The ring

    @Test func theRingIsTheClock() {
        let day = Self.timeline().days[0]
        let ring = DayRing(window: day.window, calendar: utc)
        #expect(ring.turn(at(18)) == 0.75 && ring.turn(at(24)) == 0)
        // Today runs from 14:00 to 14:00: noon is tomorrow's.
        #expect(ring.date(turn: 0.75, from: nil) == at(18))
        #expect(ring.date(turn: 0.5, from: nil) == at(12, day: 1))
    }

    /// A finger that goes on past the day's end stays there; a tap goes anywhere.
    @Test func aFingerDoesNotJumpOverTheSeam() {
        let window = DateInterval(start: at(0, day: 1), end: at(0, day: 2))
        let ring = DayRing(window: window, calendar: utc)
        #expect(ring.date(turn: 0.99, from: at(0, 30, day: 1)) == window.start)
        #expect(ring.date(turn: 0.01, from: at(23, 30, day: 1)) == window.end)
        #expect(ring.date(turn: 0.75, from: nil) == at(18, day: 1))
    }

    /// On the days the clocks change the hours are still where the clock has them.
    @Test func theRingKeepsToTheClockWhenItChanges() throws {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        for (month, dayOfMonth) in [(3, 29), (10, 25)] {
            let start = try #require(berlin.date(from: DateComponents(year: 2026, month: month, day: dayOfMonth)))
            let end = try #require(berlin.date(byAdding: .day, value: 1, to: start))
            let ring = DayRing(window: DateInterval(start: start, end: end), calendar: berlin)
            for hour in [1, 6, 12, 23] {
                let date = ring.date(turn: Double(hour) / 24, from: nil)
                #expect(berlin.component(.hour, from: date) == hour, "\(month) \(hour)")
            }
        }
    }

    @Test func anArcIsAsLongAsTheClockSays() throws {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        func at(_ month: Int, _ day: Int, _ hour: Int) throws -> Date {
            try #require(berlin.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
        }
        func sweep(_ from: Date, _ to: Date) -> Double {
            DayRing(window: DateInterval(start: from, end: to), calendar: berlin).sweep(DateInterval(start: from, end: to))
        }
        #expect(try sweep(at(6, 1, 1), at(6, 1, 4)) == 3.0 / 24)
        // 29 March: two hours pass from 01:00 to 04:00. 25 October: four.
        #expect(try sweep(at(3, 29, 1), at(3, 29, 4)) == 3.0 / 24)
        #expect(try sweep(at(10, 25, 1), at(10, 25, 4)) == 3.0 / 24)
        #expect(try sweep(at(3, 29, 0), at(3, 30, 0)) == 1)
        #expect(try sweep(at(10, 25, 0), at(10, 26, 0)) == 1)
        // Today's 24 hours over that night go once round, not further.
        #expect(try sweep(at(3, 28, 14), at(3, 28, 14).addingTimeInterval(86_400)) == 1)
    }
}
