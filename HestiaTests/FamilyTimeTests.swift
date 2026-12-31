import HestiaKit
import SwiftUI
import Testing
@testable import Hestia

@MainActor
struct FamilyTimeTests {
    @Test func freshForecastAtBothEndsOnly() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(4 * 3600)
        let report = WeatherReport(now: .init(temperature: 8, condition: .clear), hours: [
            .init(date: start, temperature: 9, condition: .clear),
            .init(date: end, temperature: 6, condition: .rain)
        ], days: [], provider: .sample, fetchedAt: start)
        let track = HomeForecastTrack(report, now: start, calendar: .current)
        let walk = DateInterval(start: start, end: end)
        let fresh = SchoolJourney(walk: walk, forecast: track, age: .fresh, now: start)
        #expect(fresh.outbound?.condition == .clear)
        #expect(fresh.returning?.condition == .rain)
        let stale = SchoolJourney(walk: walk, forecast: track, age: .hours(1), now: start)
        #expect(stale.outbound == nil && stale.returning == nil)
        let later = SchoolJourney(walk: walk, forecast: track, age: .fresh, now: start.addingTimeInterval(900))
        #expect(later.outbound == nil && later.returning?.condition == .rain)
    }
}
