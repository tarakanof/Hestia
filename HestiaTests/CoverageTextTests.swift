import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// What the screens say when plans may be missing (#111).
struct CoverageTextTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func at(_ hour: Int, day: Int = 8) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func line(_ parts: [ScheduleCoverage.Part], isOff: Bool = false) -> String? {
        CoverageText.line(
            ScheduleCoverage(parts: parts, isOff: isOff), now: at(16), calendar: calendar, locale: Locale(identifier: "en_GB")
        )
    }

    @Test func saysNothingWhenEveryPlanIsThere() {
        #expect(line([.init(name: "Mila", standing: .confirmed)]) == nil)
    }

    @Test func saysWhosePlansAreMissingAndFromWhenTheRestAre() {
        let home = ScheduleCoverage.Part(name: "Home", standing: .confirmed)
        #expect(line([home, .init(name: "Mila", standing: .missing), .init(name: "Dad", standing: .old(asOf: at(14)))])
            == "Some plans may be missing: Mila · Dad as of 14:00")
        #expect(line([.init(name: "Mila", standing: .old(asOf: at(14)))]) == "Calendars as of 14:00")
        // On another day, with its date.
        #expect(line([.init(name: "Mila", standing: .old(asOf: at(14, day: 6)))])?.contains("6 Dec") == true)
        #expect(line([.init(name: "Mila", standing: .old(asOf: nil))]) == "Calendars may be out of date")
        #expect(line([home, .init(name: "Mila", standing: .old(asOf: nil))]) == "May be out of date: Mila")
        #expect(line([.init(name: "", standing: .missing)]) == "The calendars can't be read right now")
        #expect(line([]) == "No calendars to show")
        #expect(line([], isOff: true) == "Calendars are off")
    }

    @Test func callsAnEmptyDayFreeOnlyWhenItIs() {
        let missing = ScheduleCoverage(parts: [.init(name: "Mila", standing: .missing)])

        #expect(CoverageText.empty(.confirmed, free: "Free") == "Free")
        #expect(CoverageText.empty(.checking, free: "Free") != "Free")
        #expect(CoverageText.empty(missing, free: "Free") != "Free")
        #expect(CoverageText.empty(.off, free: "Free") != "Free")
        #expect(CoverageText.empty(ScheduleCoverage(parts: []), free: "Free") != "Free")
        // With no calendar nothing went wrong either.
        #expect(CoverageText.empty(ScheduleCoverage(parts: []), free: "Free") != CoverageText.empty(missing, free: "Free"))
    }
}
