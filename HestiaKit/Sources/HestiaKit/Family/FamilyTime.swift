import Foundation

extension Family {
    /// From the start of the ten-minute walk to dismissal, including breaks.
    public func schoolWalks(on day: Date, calendar: Calendar) -> [UUID: DateInterval] {
        var walks: [UUID: DateInterval] = [:]
        for school in schoolDays(on: day, calendar: calendar) {
            guard let student = school.school?.student, school.end > school.start else { continue }
            walks[student] = DateInterval(start: school.start.addingTimeInterval(-600), end: school.end)
        }
        return walks
    }
}

extension AgendaDay {
    /// Everyone's agenda. Nil means the schedules can't support a suggestion.
    public func gaps(in family: Family, selected: Set<UUID>, minimumMinutes: Int,
                     coverage: ScheduleCoverage, now: Date, calendar: Calendar) -> [DateInterval]? {
        guard coverage.isConfirmed, !selected.isEmpty, selected.allSatisfy({ id in
            guard let member = family.member(id) else { return false }
            return !member.calendars.isEmpty || !family.students(for: id).isEmpty
        }) else { return nil }
        func included(_ event: CalendarEvent) -> Bool {
            guard event.school == nil else { return false }
            let owners = family.members.filter { $0.calendars.contains(event.calendarID) }
            // A shared all-day entry is more often a reminder than a plan.
            if owners.isEmpty { return !event.isAllDay }
            return owners.contains { selected.contains($0.id) }
        }
        guard !allDay.contains(where: included),
              let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day),
              let evening = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day) else { return [] }
        var cursor = calendar.isDate(day, inSameDayAs: now) ? now : max(morning, now)
        var busy = timed.map(\.event).filter(included).map {
            DateInterval(start: $0.start, end: max($0.end, $0.start.addingTimeInterval(60)))
        }
        for (id, walk) in family.schoolWalks(on: day, calendar: calendar) where selected.contains(id) {
            busy.append(walk)
        }
        var result: [DateInterval] = []
        func appendGap(until end: Date) {
            if end.timeIntervalSince(cursor) >= Double(max(1, minimumMinutes)) * 60 {
                result.append(DateInterval(start: cursor, end: end))
            }
        }
        for interval in busy.sorted(by: { $0.start < $1.start }) where interval.start < evening {
            appendGap(until: interval.start)
            cursor = max(cursor, interval.end)
        }
        appendGap(until: evening)
        return result
    }
}

extension AgendaDay {
    /// Flag appointments, never assume who attends a household event.
    public func conflicts(in family: Family, calendar: Calendar) -> Set<String> {
        let school = family.schoolWalks(on: day, calendar: calendar)
        var latest: [UUID: CalendarEvent] = [:]
        var result = Set<String>()
        // Agenda entries are sorted by start. The furthest end also catches nested events.
        for item in timed {
            let event = item.event
            guard event.school == nil else { continue }
            for member in family.members where member.calendars.contains(event.calendarID) {
                let owner = member.id
                if let walk = school[owner], event.falls(in: walk) { result.insert(event.id) }
                if let previous = latest[owner] {
                    if event.start < max(previous.end, previous.start.addingTimeInterval(60)) {
                        result.insert(previous.id)
                        result.insert(event.id)
                    }
                    if previous.end >= event.end { continue }
                }
                latest[owner] = event
            }
        }
        return result
    }
}
