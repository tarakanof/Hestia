import Foundation
import Testing
import HestiaKit

struct HolidayTests {
    private let zone = TimeZone(identifier: "Europe/Belgrade")!

    private func holiday(_ local: String, events: [CalendarEvent] = []) throws -> Holiday? {
        let date = try Date(local, strategy: .iso8601)
        return Holiday.at(date, timeZone: zone, events: events)
    }

    @Test func newYearChangesAtLocalMidnight() throws {
        #expect(try holiday("2026-12-31T22:59:59Z") == .tree)
        #expect(try holiday("2026-12-31T23:00:00Z") == .fireworks)
        #expect(try holiday("2027-01-02T23:00:00Z") == nil)
        #expect(try holiday("2027-01-07T12:00:00Z") == nil)
    }

    @Test func householdDates() throws {
        for (day, art) in [
            "01-02": "new-year", "01-14": "new-year", "01-27": "saint-sava",
            "02-14": "valentine", "02-15": "sretenje", "02-16": "sretenje", "02-23": "defender",
            "03-08": "womens-day", "05-01": "may-day", "05-09": "victory",
            "06-12": "russia-day", "06-28": "vidovdan", "10-31": "halloween",
            "11-04": "unity", "11-11": "armistice",
        ] {
            #expect(try holiday("2027-\(day)T12:00:00Z")?.rawValue == art)
        }
        #expect(try holiday("2027-01-13T16:59:59Z") == nil)
        #expect(try holiday("2027-01-13T17:00:00Z") == .tree)
    }

    @Test func orthodoxEasterAndFinalMaslenitsaWeekend() throws {
        for day in ["2026-04-12", "2027-05-02", "2028-04-16", "2029-04-08"] {
            #expect(try holiday("\(day)T10:00:00Z")?.rawValue == "easter")
        }
        #expect(try holiday("2027-03-13T11:00:00Z")?.rawValue == "maslenitsa")
        #expect(try holiday("2027-03-14T11:00:00Z")?.rawValue == "maslenitsa")
        #expect(try holiday("2027-03-15T11:00:00Z") == nil)
        #expect(try holiday("2026-05-02T11:00:00Z") == .mayDay)
    }

    @Test func birthdayUsesCalendarMetadataOnlyWhileActive() throws {
        var event = CalendarEvent(
            id: "1", title: "Birthday", start: try Date("2027-01-01T23:00:00Z", strategy: .iso8601),
            end: try Date("2027-01-02T23:00:00Z", strategy: .iso8601), isAllDay: true,
            calendarID: "1", color: EventColor(red: 1, green: 0, blue: 0)
        )
        #expect(try holiday("2027-01-02T11:00:00Z", events: [event]) == .fireworks)
        event.isBirthday = true
        #expect(try holiday("2027-01-02T11:00:00Z", events: [event])?.rawValue == "birthday")
        #expect(try holiday("2027-01-02T23:00:00Z", events: [event]) == nil)
    }
}
