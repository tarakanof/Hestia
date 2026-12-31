import Foundation
import Testing
@testable import HestiaKit

private func ok(_ status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(url: URL(string: "http://ha.local:8123/api/calendars")!, statusCode: status, httpVersion: nil, headerFields: nil)!
}

private let family = HACalendar(entityID: "calendar.family", name: "Family")
private let violet = EventColor(red: 0.5, green: 0.3, blue: 1)

private func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func events(_ json: String, in panel: Calendar = utc) throws -> [CalendarEvent] {
    try HACalendarAPI.readEvents(from: Data(json.utf8), response: ok(), calendar: family, color: violet, panel: panel).events
}

struct HACalendarListTests {
    @Test func readsTheCalendarEntitiesAndTheirNames() throws {
        let json = #"[{"entity_id": "calendar.family", "name": "Family"}, {"entity_id": "calendar.mila", "name": "Mila"}]"#

        let calendars = try HACalendarAPI.readCalendars(from: Data(json.utf8), response: ok()).calendars

        #expect(calendars == [
            HACalendar(entityID: "calendar.family", name: "Family"),
            HACalendar(entityID: "calendar.mila", name: "Mila"),
        ])
    }

    @Test func dropsEntriesThatAreNotCalendarEntities() throws {
        // The entity ID goes into a URL path, so only HA's own ID form is accepted.
        let json = #"""
        [{"entity_id": "calendar.family", "name": "Family"},
         {"entity_id": "sensor.power", "name": "Power"},
         {"entity_id": "calendar.../../api/states", "name": "Sneaky"},
         {"entity_id": "calendar.Mila?x=1", "name": "Mila"},
         {"entity_id": "calendar.", "name": "Empty"},
         {"entity_id": "calendar.mila.x", "name": "Two dots"},
         {"entity_id": "calendar.mila/x", "name": "Slash"},
         {"entity_id": "calendar.mila\n", "name": "New line"},
         {"entity_id": "calendar.änna", "name": "Not ASCII"},
         {"entity_id": "calendar.١", "name": "Not an ASCII digit"},
         {"name": "No ID"},
         {"entity_id": 7, "name": "Number"},
         "calendar.text"]
        """#

        let calendars = try HACalendarAPI.readCalendars(from: Data(json.utf8), response: ok()).calendars

        #expect(calendars.map(\.entityID) == ["calendar.family"])
    }

    @Test func namesACalendarWithoutANameAfterItsEntity() throws {
        let json = #"[{"entity_id": "calendar.school_holidays"}]"#

        let calendars = try HACalendarAPI.readCalendars(from: Data(json.utf8), response: ok()).calendars

        #expect(calendars.first?.name == "school_holidays")
    }

    @Test func refusesAnAnswerThatIsNotAList() {
        #expect(throws: HAAuthError.malformedResponse) {
            try HACalendarAPI.readCalendars(from: Data(#"{"message": "API running."}"#.utf8), response: ok()).calendars
        }
        #expect(throws: HAAuthError.malformedResponse) {
            try HACalendarAPI.readCalendars(from: Data("<html>".utf8), response: ok()).calendars
        }
    }

    @Test func refusesAnErrorStatus() {
        #expect(throws: HAAuthError.server(500)) {
            try HACalendarAPI.readCalendars(from: Data("[]".utf8), response: ok(500)).calendars
        }
    }
}

struct HACalendarEventTests {
    @Test func asksForTheRangeInUTC() {
        let path = HACalendarAPI.eventsPath(
            entityID: "calendar.family", in: DateInterval(start: at(0), end: at(0, day: 2))
        )

        #expect(path == "/api/calendars/calendar.family?start=2026-12-08T00:00:00Z&end=2026-12-10T00:00:00Z")
    }

    @Test func readsATimedEventWithItsOffset() throws {
        let json = #"""
        [{"summary": "Swimming", "uid": "abc",
          "start": {"dateTime": "2026-12-08T17:30:00+01:00"},
          "end": {"dateTime": "2026-12-08T18:30:00+01:00"},
          "description": "Bring a towel", "location": "Pool"}]
        """#

        let read = try events(json)

        #expect(read == [CalendarEvent(
            id: "calendar.family|abc|2026-12-08T17:30:00+01:00", title: "Swimming",
            start: at(16, 30), end: at(17, 30), isAllDay: false,
            calendarID: "calendar.family", calendarTitle: "Family", color: violet, location: "Pool"
        )])
    }

    @Test func readsABlankOrMissingPlaceAsNone() throws {
        let json = #"""
        [{"summary": "A", "start": {"date": "2026-12-08"}, "end": {"date": "2026-12-09"}, "location": "  "},
         {"summary": "B", "start": {"date": "2026-12-08"}, "end": {"date": "2026-12-09"}, "location": null},
         {"summary": "C", "start": {"date": "2026-12-08"}, "end": {"date": "2026-12-09"}, "location": 7}]
        """#

        #expect(try events(json).map(\.location) == [nil, nil, nil])
    }

    @Test func readsFractionalSecondsAndZulu() throws {
        let json = #"[{"summary": "Call", "start": {"dateTime": "2026-12-08T09:00:00.000Z"}, "end": {"dateTime": "2026-12-08T09:30:00.500Z"}}]"#

        let read = try events(json)

        #expect(read.first?.start == at(9))
        #expect(read.first?.end == at(9, 30).addingTimeInterval(0.5))
    }

    @Test func readsMicrosecondsAndNullFieldsAsHA2026SendsThem() throws {
        // The shape of HA 2026.12's demo calendar.
        let json = #"[{"start": {"dateTime": "2026-12-08T15:10:20.237520+00:00"}, "end": {"dateTime": "2026-12-08T16:10:20.237520+00:00"}, "summary": "Future Event", "uid": null, "recurrence_id": null, "rrule": null, "status": null}]"#

        let read = try events(json)

        #expect(read.map(\.title) == ["Future Event"])
        let start = try #require(read.first?.start)
        #expect(abs(start.timeIntervalSince(at(15, 10, 20)) - 0.23752) < 0.001)
    }

    @Test func readsAnAllDayEventAsLocalMidnightsWithTheEndExclusive() throws {
        let json = #"[{"summary": "Recycling day", "start": {"date": "2026-12-08"}, "end": {"date": "2026-12-09"}}]"#
        let berlin = calendar("Europe/Berlin")

        let read = try events(json, in: berlin)

        let midnight = berlin.date(from: DateComponents(year: 2026, month: 12, day: 8))!
        #expect(read.first?.isAllDay == true)
        #expect(read.first?.start == midnight)
        #expect(read.first?.end == berlin.date(byAdding: .day, value: 1, to: midnight))
        #expect(Agenda.days(read, now: midnight.addingTimeInterval(3600), count: 2, calendar: berlin)
            .map(\.allDay.count) == [1, 0])
    }

    @Test func readsAllDayDatesAsGregorianWhateverCalendarTheIPadUses() throws {
        // HA's dates are ISO dates; an iPad set to the Buddhist or Japanese
        // calendar must still put them on the same day.
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = utc.timeZone
        let json = #"[{"summary": "Dad in Berlin", "start": {"date": "2026-12-09"}, "end": {"date": "2026-12-12"}}]"#

        let read = try events(json, in: buddhist)

        #expect(read.first?.start == at(0, day: 1))
        #expect(read.first?.end == at(0, day: 4))
    }

    @Test(arguments: [
        "2026-2-28", "2026-002-8", "26-02-28", "2026-02-29", "2026-13-01", "2026-00-10", "2026-12-00", "0000-01-01",
        "2026-02-28 ", "2026-02-28T00:00:00Z", "2026/02/28", "٢٠٢٦-٠٢-٢٨", "2026-02", "2026-02-28-", "--", "",
    ])
    func dropsAnAllDayEventWithAnOddDate(_ date: String) throws {
        let json = #"[{"summary": "Odd", "start": {"date": "\#(date)"}, "end": {"date": "2030-01-01"}}]"#
        #expect(try events(json).isEmpty)
    }

    @Test func readsAnAllDayEventWhereTheClocksSkipMidnight() throws {
        // Cairo's 24 April 2026 starts at 01:00.
        let json = #"[{"summary": "Clocks change", "start": {"date": "2026-04-24"}, "end": {"date": "2026-04-25"}}]"#

        let read = try #require(try events(json, in: calendar("Africa/Cairo")).first)

        #expect(read.start == ISO8601DateFormatter().date(from: "2026-04-23T22:00:00Z"))
        #expect(read.end.timeIntervalSince(read.start) == 23 * 3600)
    }

    @Test func readsAnAllDayEventOnTheDayClocksGoForward() throws {
        // 29 March 2026 in Berlin has 23 hours.
        let json = #"[{"summary": "Clocks change", "start": {"date": "2026-03-29"}, "end": {"date": "2026-03-30"}}]"#
        let berlin = calendar("Europe/Berlin")

        let read = try events(json, in: berlin)

        let start = try #require(read.first?.start)
        let end = try #require(read.first?.end)
        #expect(berlin.component(.hour, from: start) == 0)
        #expect(berlin.component(.hour, from: end) == 0)
        #expect(end.timeIntervalSince(start) == 23 * 3600)
    }

    @Test func readsATimedEventAcrossTheDSTChange() throws {
        // 01:30 CET to 03:30 CEST is one hour of real time.
        let json = #"[{"summary": "Night shift", "start": {"dateTime": "2026-03-29T01:30:00+01:00"}, "end": {"dateTime": "2026-03-29T03:30:00+02:00"}}]"#

        let read = try events(json, in: calendar("Europe/Berlin"))

        #expect(read.first.map { $0.end.timeIntervalSince($0.start) } == 3600)
    }

    @Test func givesEachOccurrenceOfARepeatingEventItsOwnID() throws {
        let json = #"""
        [{"summary": "Piano", "uid": "piano", "recurrence_id": "20261208T090000", "start": {"dateTime": "2026-12-08T09:00:00+00:00"}, "end": {"dateTime": "2026-12-08T09:45:00+00:00"}},
         {"summary": "Piano", "uid": "piano", "recurrence_id": "20261209T090000", "start": {"dateTime": "2026-12-09T09:00:00+00:00"}, "end": {"dateTime": "2026-12-09T09:45:00+00:00"}},
         {"summary": "Walk", "start": {"dateTime": "2026-12-08T09:00:00+00:00"}, "end": {"dateTime": "2026-12-08T10:00:00+00:00"}},
         {"summary": "Walk", "start": {"dateTime": "2026-12-09T09:00:00+00:00"}, "end": {"dateTime": "2026-12-09T10:00:00+00:00"}}]
        """#

        let read = try events(json)

        #expect(Set(read.map(\.id)).count == 4)
    }

    @Test func keepsEventsWithoutAUidApart() throws {
        let json = """
            [{"summary": "Call", "uid": null, "start": {"dateTime": "2026-12-08T10:00:00+00:00"}, "end": {"dateTime": "2026-12-08T10:30:00+00:00"}},
             {"summary": "Call", "uid": null, "start": {"dateTime": "2026-12-08T10:00:00+00:00"}, "end": {"dateTime": "2026-12-08T11:00:00+00:00"}},
             {"summary": "Call", "start": {"dateTime": "2026-12-08T10:00:00+00:00"}, "end": {"dateTime": "2026-12-08T11:00:00+00:00"}}]
            """

        let read = try events(json)

        #expect(read.count == 3)
        #expect(Set(read.map(\.id)).count == 3)
    }

    @Test func dropsMalformedEventsAndKeepsTheRest() throws {
        let json = #"""
        [{"summary": "Good", "start": {"dateTime": "2026-12-08T09:00:00+00:00"}, "end": {"dateTime": "2026-12-08T10:00:00+00:00"}},
         {"start": {"dateTime": "2026-12-08T09:00:00+00:00"}, "end": {"dateTime": "2026-12-08T10:00:00+00:00"}},
         {"summary": "No end", "start": {"dateTime": "2026-12-08T09:00:00+00:00"}},
         {"summary": "No zone", "start": {"dateTime": "2026-12-08T09:00:00"}, "end": {"dateTime": "2026-12-08T10:00:00"}},
         {"summary": "Mixed", "start": {"date": "2026-12-08"}, "end": {"dateTime": "2026-12-08T10:00:00+00:00"}},
         {"summary": "Backwards", "start": {"dateTime": "2026-12-08T10:00:00+00:00"}, "end": {"dateTime": "2026-12-08T09:00:00+00:00"}},
         {"summary": "Empty all-day", "start": {"date": "2026-12-08"}, "end": {"date": "2026-12-08"}},
         {"summary": "No such day", "start": {"date": "2026-02-30"}, "end": {"date": "2026-03-01"}},
         {"summary": "Garbage", "start": {"dateTime": "tomorrow"}, "end": {"dateTime": "later"}},
         {"summary": 42, "start": {"dateTime": "2026-12-08T09:00:00+00:00"}, "end": {"dateTime": "2026-12-08T10:00:00+00:00"}},
         "not an event", null]
        """#

        let read = try events(json)

        #expect(read.map(\.title) == ["Good"])
    }

    @Test func refusesAnAnswerThatIsNotAList() {
        #expect(throws: HAAuthError.malformedResponse) {
            try events(#"{"events": []}"#)
        }
    }

    @Test func refusesAnErrorStatus() {
        #expect(throws: HAAuthError.server(400)) {
            try HACalendarAPI.readEvents(from: Data("[]".utf8), response: ok(400), calendar: family, color: violet, panel: utc).events
        }
    }
}
