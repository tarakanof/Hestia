import Foundation
import Testing
@testable import HestiaKit

struct NightHoursTests {
    @Test(arguments: [
        (22, 59, false), (23, 0, true), (23, 59, true), (0, 0, true),
        (6, 59, true), (7, 0, false), (12, 0, false),
    ])
    func defaultRangeSpansMidnight(hour: Int, minute: Int, isNight: Bool) {
        #expect(NightHours.default.contains(at(hour, minute), calendar: utc) == isNight)
    }

    @Test(arguments: [
        (0, 59, false), (1, 0, true), (5, 29, true), (5, 30, false), (23, 0, false),
    ])
    func rangeWithinOneDay(hour: Int, minute: Int, isNight: Bool) {
        let hours = NightHours(start: .init(hour: 1), end: .init(hour: 5, minute: 30))
        #expect(hours.contains(at(hour, minute), calendar: utc) == isNight)
    }

    @Test func emptyRangeIsNeverNight() {
        let hours = NightHours(start: .init(hour: 7), end: .init(hour: 7))
        #expect(!hours.contains(at(7), calendar: utc))
        #expect(!hours.contains(at(0), calendar: utc))
    }

    @Test func followsTheCalendarsTimeZone() {
        var tokyo = utc
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 14:00 UTC is 23:00 in Tokyo.
        #expect(NightHours.default.contains(at(14), calendar: tokyo))
        #expect(!NightHours.default.contains(at(14), calendar: utc))
    }
}
