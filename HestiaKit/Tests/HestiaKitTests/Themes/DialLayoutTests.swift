import Foundation
import Testing
@testable import HestiaKit

private func event(
    _ id: String, _ start: Date, _ end: Date, calendar: String = "mila", allDay: Bool = false
) -> CalendarEvent {
    CalendarEvent(
        id: id, title: id, start: start, end: end, isAllDay: allDay, calendarID: calendar,
        color: EventColor(red: 0, green: 0, blue: 0)
    )
}

private func today(_ events: [CalendarEvent], now: Date = at(12)) -> AgendaDay {
    Agenda.days(events, now: now, count: 1, calendar: utc)[0]
}

struct DialLayoutTests {
    @Test func dayFractionGoesRoundOnceADay() {
        #expect(DialLayout.dayFraction(at(0), calendar: utc) == 0)
        #expect(DialLayout.dayFraction(at(6), calendar: utc) == 0.25)
        #expect(DialLayout.dayFraction(at(18), calendar: utc) == 0.75)
    }

    @Test func dayFractionFollowsAShortDay() {
        // 29 March 2026: clocks go forward in Berlin, so the day has 23 hours.
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let noon = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 12))!
        #expect(abs(DialLayout.dayFraction(noon, calendar: berlin) - 11.0 / 23) < 1e-9)
    }

    @Test func ringPlacesTimedEventsAndLeavesAllDayOnesOut() {
        let day = today([
            event("swim", at(6), at(12)),
            event("holiday", at(0), at(0, day: 1), allDay: true),
        ])
        let ring = DialLayout.ring(day, calendar: utc)
        #expect(ring.count == 1)
        #expect(ring[0].start == 0.25)
        #expect(ring[0].end == 0.5)
    }

    @Test func ringCutsEventsAtMidnight() {
        let day = today([event("party", at(21), at(2, day: 1)), event("night", at(22, day: -1), at(3))])
        let ring = DialLayout.ring(day, calendar: utc)
        #expect(ring.map(\.start) == [0, 0.875])
        #expect(ring.map(\.end) == [0.125, 1])
    }

    @Test func timelineSpansItsHoursAndCutsAtTheEnds() {
        let day = today([
            event("early", at(5), at(6)),
            event("breakfast", at(6), at(9)),
            event("dentist", at(15), at(16)),
            event("late", at(22), at(23, 30)),
        ])
        let timeline = DialLayout.timeline(day, hours: 7...23, calendar: utc)
        #expect(timeline.spans.map(\.event.id) == ["breakfast", "dentist", "late"])
        #expect(timeline.spans[0].start == 0)
        #expect(timeline.spans[0].end == 2.0 / 16)
        #expect(timeline.spans[1].start == 0.5)
        #expect(timeline.spans[2].end == 1)
    }

    @Test func timelineGivesEachCalendarItsOwnLane() {
        let day = today([
            event("school", at(8), at(9), calendar: "dad"),
            event("dentist", at(10), at(11), calendar: "mila"),
            event("lunch", at(13), at(14), calendar: "mum"),
            event("swim", at(16), at(17), calendar: "mila"),
        ])
        let timeline = DialLayout.timeline(day, calendar: utc)
        #expect(timeline.spans.map(\.lane) == [0, 1, 2, 1])
        #expect(timeline.lanes == 3)
    }

    @Test func anEmptyDayHasNoLanes() {
        #expect(DialLayout.timeline(today([]), calendar: utc).lanes == 0)
    }

    @Test func placesATimeOnTheTimeline() {
        let day = utc.startOfDay(for: at(12))
        #expect(DialLayout.fraction(of: at(15), in: day, hours: 7...23, calendar: utc) == 0.5)
        #expect(DialLayout.fraction(of: at(6), in: day, hours: 7...23, calendar: utc) < 0)
    }

    private var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 29 March 2026 in Berlin: clocks go forward at 02:00 (a 23-hour day).
    private func march29(_ hour: Int, _ minute: Int = 0) -> Date {
        berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: hour, minute: minute))!
    }

    @Test func timelineHoursAreWallClockHoursOnAClockChangeDay() {
        let day = Agenda.days([event("dentist", march29(8), march29(9))], now: march29(12), count: 1, calendar: berlin)[0]
        let timeline = DialLayout.timeline(day, hours: 7...23, calendar: berlin)
        #expect(timeline.spans[0].start == 1.0 / 16)
        #expect(DialLayout.fraction(of: march29(15), in: day.day, hours: 7...23, calendar: berlin) == 0.5)
    }

    @Test func ringTicksFollowAClockChangeDay() {
        let ticks = DialLayout.hourTicks(on: march29(0), calendar: berlin)
        #expect(ticks.count == 24)
        #expect(abs(ticks[12] - 11.0 / 23) < 1e-9)
        #expect(ticks[0] == 0)
    }

    @Test func aZeroLengthEventStaysAsAPoint() {
        let day = today([event("reminder", at(15), at(15))])
        #expect(DialLayout.ring(day, calendar: utc).map(\.start) == [0.625])
        let timeline = DialLayout.timeline(day, calendar: utc)
        #expect(timeline.spans.map(\.start) == [0.5])
        #expect(timeline.spans.map(\.end) == [0.5])
    }

    @Test func eachLabelHasRoomUpToTheNextSpanInItsLane() {
        let day = today([
            event("dentist", at(10), at(11)),
            event("swim", at(12), at(13)),
            event("school", at(10, 30), at(11), calendar: "dad"),
        ])
        let spans = DialLayout.timeline(day, calendar: utc).spans
        let room = Dictionary(uniqueKeysWithValues: spans.map { ($0.event.id, $0.room) })
        #expect(room["dentist"] == 1.0 / 16)
        #expect(room["swim"] == 10.0 / 16)
        #expect(room["school"] == 12.0 / 16)
    }
}

struct DialMonthRingTests {
    @Test func splitsADaysRingIntoOneSegmentPerEventWithAGapAfterEach() {
        let segments = DialLayout.segments(count: 4, gap: 0.02)

        #expect(segments.count == 4)
        #expect(segments[0] == DialLayout.Segment(start: 0, end: 0.23))
        #expect(abs(segments[3].start - 0.75) < 1e-9)
        #expect(abs(segments[3].end - 0.98) < 1e-9)
    }

    @Test func oneEventClosesTheRingAndAnEmptyDayHasNone() {
        #expect(DialLayout.segments(count: 1, gap: 0.02) == [DialLayout.Segment(start: 0, end: 1)])
        #expect(DialLayout.segments(count: 0, gap: 0.02).isEmpty)
    }

    @Test func capsTheSegmentsSoEachStaysVisible() {
        #expect(DialLayout.segments(count: 20, gap: 0.02).count == DialLayout.maxSegments)
    }
}

struct DialTimelineLabelTests {
    @Test func marksTheSecondDayOfAnOvernightEventAsContinued() {
        let train = event("train", at(22), at(6, 30, day: 1))
        let first = Agenda.days([train], now: at(12), count: 2, calendar: utc)[0]
        let second = Agenda.days([train], now: at(12), count: 2, calendar: utc)[1]

        let evening = DialLayout.timeline(first, hours: 0...24, calendar: utc).spans[0]
        let morning = DialLayout.timeline(second, hours: 0...24, calendar: utc).spans[0]

        #expect(!evening.startsBeforeDay && evening.endsAfterDay)
        #expect(morning.startsBeforeDay && !morning.endsAfterDay)
    }
}

struct DialLaneTests {
    @Test func capsLanesAndBarsWhenThereIsRoom() {
        let lanes = DialLayout.lanes(height: 230, count: 2)
        #expect(lanes.pitch == 36)
        #expect(lanes.bar == 22)
    }

    @Test func keepsEveryBarVisibleWhenManyCalendarsShareARow() {
        for count in [1, 4, 8, 12, 30] {
            let lanes = DialLayout.lanes(height: 60, count: count)
            #expect(lanes.bar > 0)
            #expect(lanes.bar <= lanes.pitch)
            #expect(lanes.pitch * Double(count) <= 60)
        }
    }
}

/// Two events of one calendar at once would print over each other (#86).
struct DialOverlapLaneTests {
    @Test func givesOverlappingEventsOfOneCalendarLanesOfTheirOwn() {
        let day = today([
            event("football", at(17), at(18, 30)),
            event("piano", at(17), at(18)),
            event("choir", at(17, 45), at(19), calendar: "mum"),
            event("dinner", at(18), at(19, 30)),
            event("late", at(20), at(21)),
        ])
        let timeline = DialLayout.timeline(day, calendar: utc)
        let lanes = Dictionary(uniqueKeysWithValues: timeline.spans.map { ($0.event.id, $0.lane) })

        #expect(lanes["football"] != lanes["piano"])
        // Dinner starting as piano ends would cover piano's title.
        #expect(![lanes["football"], lanes["piano"]].contains(lanes["dinner"]))
        #expect(![lanes["football"], lanes["piano"], lanes["dinner"]].contains(lanes["choir"]))
        // After a gap a lane is taken again: no fifth one for the late event.
        #expect(timeline.lanes == 4)
    }
}
