import Foundation

/// What a row made from a school timetable stands for.
public struct SchoolMark: Equatable, Hashable, Sendable, Codable {
    public enum Part: Equatable, Hashable, Sendable, Codable {
        /// One lesson, by its place in the shift.
        case lesson(number: Int)
        /// The whole school day, from the first bell to the last. Its row has
        /// no title: the screen names it.
        case day(SchoolShift)
    }

    /// The member whose timetable it is.
    public var student: UUID
    public var part: Part

    public init(student: UUID, part: Part) {
        self.student = student
        self.part = part
    }
}

extension Family {
    /// The members with lessons to show: all of them, or `member` alone when
    /// picked. Turned off or blank, a timetable has none.
    public func students(for member: UUID? = nil) -> [FamilyMember] {
        members.filter { ($0.id == member || member == nil) && activeTimetable(of: $0.id)?.hasLessons == true }
    }

    /// The lessons of the day `day` falls on, one row each, to list with that
    /// day's events. Their IDs hold the student, the date and the timetable's
    /// row, so neither half of a double lesson nor the next week's is mistaken
    /// for another.
    public func lessons(on day: Date, for member: UUID? = nil, calendar: Calendar) -> [CalendarEvent] {
        school(on: day, for: member, calendar: calendar) { day in
            day.lessons.map { lesson in
                Row(id: lesson.id.uuidString, title: lesson.subject, start: lesson.start, end: lesson.end,
                    part: .lesson(number: lesson.number))
            }
        }
    }

    /// The same day's school as one row a student, first bell to last.
    public func schoolDays(on day: Date, for member: UUID? = nil, calendar: Calendar) -> [CalendarEvent] {
        school(on: day, for: member, calendar: calendar) { day in
            guard let start = day.start, let end = day.end else { return [] }
            return [Row(id: "day", title: "", start: start, end: end, part: .day(day.shift))]
        }
    }

    /// The timetables beside the calendars (#111): always known, so a student
    /// without a calendar has a day that can be called free.
    public func schoolCoverage(for member: UUID? = nil, theme: Theme) -> ScheduleCoverage {
        ScheduleCoverage(parts: !theme.showsSchool ? [] : students(for: member).map {
            .init(kind: .other, name: $0.name, standing: .confirmed)
        })
    }

    private struct Row {
        var id: String
        var title: String
        var start: TimeOfDay
        var end: TimeOfDay
        var part: SchoolMark.Part
    }

    private func school(
        on date: Date, for member: UUID?, calendar: Calendar, rows: (SchoolDay) -> [Row]
    ) -> [CalendarEvent] {
        let day = CountdownDay(date, calendar: calendar)
        func at(_ time: TimeOfDay) -> Date? {
            calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: date)
        }
        return students(for: member).flatMap { student -> [CalendarEvent] in
            guard let timetable = activeTimetable(of: student.id) else { return [] }
            let colors = CalendarPalette.colors
            return rows(timetable.schoolDay(day)).compactMap { row in
                guard let start = at(row.start), let end = at(row.end) else { return nil }
                var event = CalendarEvent(
                    id: "school|\(student.id.uuidString)|\(day.year)-\(day.month)-\(day.day)|\(row.id)",
                    title: row.title, start: start, end: end, isAllDay: false, calendarID: "",
                    color: colors[colors.indices.contains(student.color) ? student.color : 0]
                )
                event.school = SchoolMark(student: student.id, part: row.part)
                return event
            }
        }
    }
}

/// One student's school day, for a line or a card.
public struct StudentDay: Equatable, Identifiable, Sendable {
    public var member: FamilyMember
    public var day: SchoolDay
    public var id: UUID { member.id }
}

public struct StudentWeek: Equatable, Identifiable, Sendable {
    public var member: FamilyMember
    public var week: SchoolWeek
    public var id: UUID { member.id }
}

/// What Frame's Home says about school beside the agenda's lessons (#109), for
/// everyone or the person picked. Empty without a timetable.
public struct HomeSchool: Equatable, Sendable {
    /// The day shown, for its shift and times: everyone's view leaves out a
    /// student with no lessons, their own says so.
    public var today: [StudentDay] = []
    /// Each student's first school day after it, to pack for.
    public var next: [StudentDay] = []
    /// The week that holds the day, while Home shows it.
    public var weeks: [StudentWeek] = []

    public static let empty = HomeSchool()

    private init() {}

    public init(family: Family, member: UUID?, day: CountdownDay, showsWeek: Bool) {
        let timetables = family.students(for: member).compactMap { student in
            family.activeTimetable(of: student.id).map { (student, $0) }
        }
        today = timetables
            .map { StudentDay(member: $0, day: $1.schoolDay(day)) }
            .filter { member != nil || !$0.day.lessons.isEmpty }
        next = timetables.compactMap { student, timetable in
            timetable.nextSchoolDay(after: day).map { StudentDay(member: student, day: $0) }
        }
        if showsWeek {
            weeks = timetables.map { StudentWeek(member: $0, week: $1.week(containing: day)) }
        }
    }

    /// There is a school week to open.
    public static func isAvailable(in family: Family, for member: UUID?) -> Bool {
        !family.students(for: member).isEmpty
    }
}

extension SchoolWeek {
    /// The rows of the week's table: each lesson some day has, in order, with
    /// one day's subject.
    public var periods: [SchoolLesson] {
        var seen = Set<UUID>()
        return days.flatMap(\.lessons).filter { seen.insert($0.id).inserted }.sorted { $0.number < $1.number }
    }
}

extension HomeLayout {
    /// Home's days: `count` from today, or the one day browsed. The first has
    /// its lessons among the events; the days after it, there to plan by, have
    /// school as one row, or a week's lessons would bury the appointments.
    public static func days(
        _ events: [CalendarEvent], family: Family, member: UUID?, theme: Theme, browsed: Date?, count: Int,
        now: Date, calendar: Calendar
    ) -> [AgendaDay] {
        let first = calendar.startOfDay(for: browsed ?? now)
        let count = browsed == nil ? count : 1
        var shown = family.events(events, for: member, shared: theme.sharedInPersonalView)
        if theme.showsSchool {
            shown += family.lessons(on: first, for: member, calendar: calendar)
            for offset in 1..<max(count, 1) {
                let day = calendar.date(byAdding: .day, value: offset, to: first)!
                shown += family.schoolDays(on: day, for: member, calendar: calendar)
            }
        }
        return Agenda.days(shown, from: first, count: count, now: now, calendar: calendar)
    }
}
