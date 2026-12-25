import Foundation

/// Which half of the day a school week is in (`CONTEXT.md` › Shift).
public enum SchoolShift: String, CaseIterable, Hashable, Sendable, Codable {
    case first, second

    public var other: SchoolShift { self == .first ? .second : .first }
}

/// One row of a shift's grid: its bell times and the subject on each weekday.
public struct SchoolPeriod: Equatable, Identifiable, Sendable, Codable {
    public var id: UUID
    public var start: TimeOfDay
    public var end: TimeOfDay
    /// Monday to Friday; an empty one is no lesson then.
    public var subjects: [String]

    public init(
        id: UUID = UUID(), start: TimeOfDay, end: TimeOfDay,
        subjects: [String] = Array(repeating: "", count: SchoolTimetable.weekdays)
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.subjects = subjects
    }

    public var hasSubject: Bool {
        subjects.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// One lesson of one day.
public struct SchoolLesson: Equatable, Identifiable, Sendable {
    /// Its row's, so two halves of a double lesson are told apart.
    public var id: UUID
    /// Its row's place in the shift, from 1: a day without a first lesson
    /// starts with the second.
    public var number: Int
    public var subject: String
    public var start: TimeOfDay
    public var end: TimeOfDay
}

/// Days off school, the first and the last included.
public struct SchoolHoliday: Equatable, Identifiable, Sendable, Codable {
    public var id: UUID
    /// May be empty: the screen then says it is a holiday.
    public var name: String
    /// Moved past the last day, it takes that along, and the other way round.
    public var first: CountdownDay { didSet { if last < first { last = first } } }
    public var last: CountdownDay { didSet { if last < first { first = last } } }

    public init(id: UUID = UUID(), name: String = "", first: CountdownDay, last: CountdownDay) {
        self.id = id
        self.name = name
        self.first = first
        self.last = last
    }

    public func contains(_ day: CountdownDay) -> Bool { first <= day && day <= last }
}

/// A dated day's lessons, in order; none on a weekend, a free day or a holiday.
public struct SchoolDay: Equatable, Sendable {
    public var day: CountdownDay
    public var shift: SchoolShift
    public var lessons: [SchoolLesson]
    /// The holiday the day is in.
    public var holiday: SchoolHoliday?

    /// The first bell and the last.
    public var start: TimeOfDay? { lessons.first?.start }
    public var end: TimeOfDay? { lessons.last?.end }
}

/// A dated school week, Monday to Friday.
public struct SchoolWeek: Equatable, Sendable {
    public var monday: CountdownDay
    public var shift: SchoolShift
    public var days: [SchoolDay]
}

/// A student's lessons (`CONTEXT.md` › School timetable): a grid for each
/// shift, and a week whose shift is known. Weeks alternate from it both ways,
/// counted in calendar days, so clock changes, New Year and week 53 don't
/// matter; they alternate through the holidays too. Personal data: never logged.
public struct SchoolTimetable: Equatable, Sendable, Codable {
    /// Monday to Friday.
    public static let weekdays = 5
    /// The most lessons in a shift's day.
    public static let maxLessons = 12
    public static let maxSubjectLength = 40
    public static let maxHolidays = 20

    /// Off: kept, but not used.
    public var isOn: Bool
    public var first: [SchoolPeriod]
    public var second: [SchoolPeriod]
    /// The Monday of a week whose shift is known.
    public var referenceWeek: CountdownDay
    public var referenceShift: SchoolShift
    /// Days without lessons, whatever the grids say.
    public var holidays: [SchoolHoliday]

    public init(
        isOn: Bool = true, first: [SchoolPeriod] = [], second: [SchoolPeriod] = [],
        referenceWeek: CountdownDay, referenceShift: SchoolShift = .first, holidays: [SchoolHoliday] = []
    ) {
        self.isOn = isOn
        self.first = first
        self.second = second
        self.referenceWeek = referenceWeek.monday
        self.referenceShift = referenceShift
        self.holidays = holidays
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try values.decode(Bool.self, forKey: .isOn)
        first = try values.decode([SchoolPeriod].self, forKey: .first)
        second = try values.decode([SchoolPeriod].self, forKey: .second)
        referenceWeek = try values.decode(CountdownDay.self, forKey: .referenceWeek)
        referenceShift = try values.decode(SchoolShift.self, forKey: .referenceShift)
        // Timetables saved before have none; damaged ones don't cost the lessons.
        let saved = (try? values.decodeIfPresent([SchoolHoliday].self, forKey: .holidays)) ?? []
        holidays = Self.areSound(saved) ? saved : []
    }

    public subscript(shift: SchoolShift) -> [SchoolPeriod] {
        get { shift == .first ? first : second }
        set {
            switch shift {
            case .first: first = newValue
            case .second: second = newValue
            }
        }
    }

    /// On but still blank, it has nothing to show.
    public var hasLessons: Bool { (first + second).contains(where: \.hasSubject) }

    // MARK: Dates

    /// The first day after `day` with lessons, past weekends, blank days and
    /// holidays, and into the other shift; nil when neither shift has any. Both
    /// shifts' weeks come round within two weeks, so the search ends after so
    /// many days in a row without a holiday.
    public func nextSchoolDay(after day: CountdownDay) -> SchoolDay? {
        var next = day.adding(days: 1), searched = 0
        while searched < 14 {
            if let holiday = holiday(on: next) {
                next = holiday.last.adding(days: 1)
                searched = 0
                continue
            }
            let school = schoolDay(next)
            if !school.lessons.isEmpty { return school }
            next = next.adding(days: 1)
            searched += 1
        }
        return nil
    }

    public func holiday(on day: CountdownDay) -> SchoolHoliday? { holidays.first { $0.contains(day) } }

    /// The shift of the week `day` is in; a weekend's is the week's before it.
    public func shift(on day: CountdownDay) -> SchoolShift {
        let weeks = referenceWeek.monday.days(to: day.monday) / 7
        return weeks.isMultiple(of: 2) ? referenceShift : referenceShift.other
    }

    public func schoolDay(_ day: CountdownDay) -> SchoolDay {
        let shift = shift(on: day)
        if let holiday = holiday(on: day) { return SchoolDay(day: day, shift: shift, lessons: [], holiday: holiday) }
        let weekday = day.weekday
        guard weekday < Self.weekdays else { return SchoolDay(day: day, shift: shift, lessons: []) }
        let lessons = self[shift].enumerated().compactMap { index, period -> SchoolLesson? in
            guard period.subjects.indices.contains(weekday) else { return nil }
            let subject = period.subjects[weekday].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !subject.isEmpty else { return nil }
            return SchoolLesson(
                id: period.id, number: index + 1, subject: subject, start: period.start, end: period.end
            )
        }
        return SchoolDay(day: day, shift: shift, lessons: lessons)
    }

    public func week(containing day: CountdownDay) -> SchoolWeek {
        let monday = day.monday
        return SchoolWeek(
            monday: monday, shift: shift(on: monday),
            days: (0..<Self.weekdays).map { schoolDay(monday.adding(days: $0)) }
        )
    }

    // MARK: Editing

    /// The week `day` is in has `shift`: the other weeks follow from it.
    public mutating func setReference(week day: CountdownDay, shift: SchoolShift) {
        referenceWeek = day.monday
        referenceShift = shift
    }

    /// Another week becomes the reference with the shift it already has, so
    /// looking for a known week changes nothing until its shift is corrected.
    public mutating func moveReference(to day: CountdownDay) {
        setReference(week: day, shift: shift(on: day))
    }

    /// A lesson after the shift's last one, as long as it, with no subjects.
    public mutating func addLesson(to shift: SchoolShift) {
        let periods = self[shift]
        guard periods.count < Self.maxLessons else { return }
        let start: Int, end: Int
        let lastMinute = 24 * 60 - 1
        if let last = periods.last {
            let length = last.end.minutesSinceMidnight - last.start.minutesSinceMidnight
            let next = last.end.minutesSinceMidnight + 10
            // No room for a break: straight on, to the end of the day.
            start = next < lastMinute ? next : min(last.end.minutesSinceMidnight, lastMinute)
            end = min(start + (length > 0 ? length : 45), lastMinute)
        } else {
            start = (shift == .first ? 9 : 13) * 60
            end = start + 45
        }
        self[shift].append(SchoolPeriod(
            start: TimeOfDay(hour: start / 60, minute: start % 60), end: TimeOfDay(hour: end / 60, minute: end % 60)
        ))
    }

    /// One day off, `day`, to be stretched.
    public mutating func addHoliday(on day: CountdownDay) {
        guard holidays.count < Self.maxHolidays else { return }
        holidays.append(SchoolHoliday(first: day, last: day))
    }

    // MARK: Validation

    private static func areSound(_ holidays: [SchoolHoliday]) -> Bool {
        holidays.count <= maxHolidays && Set(holidays.map(\.id)).count == holidays.count && holidays.allSatisfy {
            [$0.first, $0.last].allSatisfy { (1900...9999).contains($0.year) && $0.exists } && $0.first <= $0.last
        }
    }

    /// Why a timetable can't be kept. Lessons count from 1.
    public enum Problem: Equatable, Sendable {
        case noSubject(SchoolShift, lesson: Int)
        case endsTooEarly(SchoolShift, lesson: Int)
        /// Before the lesson above it ends.
        case startsTooEarly(SchoolShift, lesson: Int)
        /// What Settings can't produce: a time, day or grid that doesn't exist.
        case damaged
    }

    public var problems: [Problem] {
        let periods = first + second
        guard first.count <= Self.maxLessons, second.count <= Self.maxLessons,
              Set(periods.map(\.id)).count == periods.count,
              periods.allSatisfy({ $0.subjects.count == Self.weekdays && $0.start.isValid && $0.end.isValid }),
              (1900...9999).contains(referenceWeek.year), referenceWeek.exists,
              Self.areSound(holidays)
        else { return [.damaged] }

        var found: [Problem] = []
        for shift in SchoolShift.allCases {
            var previousEnd: Int?
            for (index, period) in self[shift].enumerated() {
                let start = period.start.minutesSinceMidnight, end = period.end.minutesSinceMidnight
                if !period.hasSubject { found.append(.noSubject(shift, lesson: index + 1)) }
                if end <= start { found.append(.endsTooEarly(shift, lesson: index + 1)) }
                if let previousEnd, start < previousEnd { found.append(.startsTooEarly(shift, lesson: index + 1)) }
                previousEnd = end
            }
        }
        return found
    }

    /// Fit to keep: names trimmed and capped, the reference a Monday, the
    /// holidays by date; nil when it has a problem.
    public func validated() -> SchoolTimetable? {
        guard problems.isEmpty else { return nil }
        var valid = self
        for shift in SchoolShift.allCases {
            valid[shift] = self[shift].map { period in
                var period = period
                period.subjects = period.subjects.map {
                    String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxSubjectLength))
                }
                return period
            }
        }
        valid.referenceWeek = referenceWeek.monday
        valid.holidays = holidays.map { holiday in
            var holiday = holiday
            holiday.name = String(
                holiday.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxSubjectLength)
            )
            return holiday
        }.sorted { $0.first < $1.first }
        return valid
    }
}

private extension TimeOfDay {
    var isValid: Bool { self == validated() }
}

/// Days counted on the calendar alone, whatever the panel's time zone.
extension CountdownDay {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    var exists: Bool { date(in: Self.utc) != nil }

    /// 0 for Monday to 6 for Sunday.
    public var weekday: Int {
        guard let date = date(in: Self.utc) else { return 0 }
        return (Self.utc.component(.weekday, from: date) + 5) % 7
    }

    /// The Monday of its week.
    public var monday: CountdownDay { adding(days: -weekday) }

    /// Both fall in the same Monday-to-Sunday week.
    public func isSameWeek(as other: CountdownDay) -> Bool { monday == other.monday }

    public func adding(days: Int) -> CountdownDay {
        guard let date = date(in: Self.utc) else { return self }
        return CountdownDay(date.addingTimeInterval(Double(days) * 86400), calendar: Self.utc)
    }

    /// Days from this one to `other`, negative when it is earlier.
    func days(to other: CountdownDay) -> Int {
        guard let from = date(in: Self.utc), let to = other.date(in: Self.utc) else { return 0 }
        return Int((to.timeIntervalSince(from) / 86400).rounded())
    }
}
