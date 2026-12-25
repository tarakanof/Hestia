import HestiaKit
import SwiftUI

/// Dates and times of a timetable as text.
enum SchoolText {
    /// Marks lessons apart from appointments.
    static let symbol = "book.fill"

    /// The subject's own, or the book.
    static func symbol(of subject: String) -> String { SchoolSubject(named: subject)?.symbol ?? symbol }

    /// Monday to Friday, with the year (two across New Year).
    static func dates(of monday: CountdownDay) -> String {
        let friday = monday.adding(days: SchoolTimetable.weekdays - 1)
        return (date(monday)..<date(friday)).formatted(
            Date.IntervalFormatStyle(locale: .app).day().month(.abbreviated).year()
        )
    }

    /// 0 for Monday.
    static func weekday(_ index: Int) -> String {
        let name = date(CountdownDay(year: 2024, month: 1, day: 1 + index)).formatted(.appDateTime.weekday(.wide))
        // Russian writes them small; these are titles.
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "Mon", for a narrow picker.
    static func shortWeekday(_ index: Int) -> String {
        let name = date(CountdownDay(year: 2024, month: 1, day: 1 + index)).formatted(.appDateTime.weekday(.abbreviated))
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "Monday, September 14": a day in full, for a card.
    static func heading(_ day: CountdownDay) -> String {
        let text = date(day).formatted(.appDateTime.weekday(.wide).day().month(.wide))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "Mon 14", over a column of the week.
    static func column(_ day: CountdownDay) -> String {
        let text = date(day).formatted(.appDateTime.weekday(.abbreviated).day())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static func range(_ lesson: SchoolLesson) -> String { "\(time(lesson.start))–\(time(lesson.end))" }

    static func time(_ time: TimeOfDay) -> String {
        ClockText.time(date(time), locale: .app, timeZone: Calendar.current.timeZone)
    }

    /// Noon of the day here.
    static func date(_ day: CountdownDay) -> Date {
        day.date(in: .autoupdatingCurrent) ?? .now
    }

    /// The time on a day no clock change touches, so every time exists.
    static func date(_ time: TimeOfDay) -> Date {
        let day = Date(timeIntervalSinceReferenceDate: 0)
        return Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) ?? day
    }
}

extension SchoolShift {
    var title: String {
        switch self {
        case .first: String(localized: "First shift", bundle: .app, locale: .app)
        case .second: String(localized: "Second shift", bundle: .app, locale: .app)
        }
    }
}

extension SchoolTimetable.Problem {
    /// The shift to show; nil when no lesson is to blame.
    var shift: SchoolShift? {
        switch self {
        case .noSubject(let shift, _), .endsTooEarly(let shift, _), .startsTooEarly(let shift, _): shift
        case .damaged: nil
        }
    }

    var message: String {
        switch self {
        case .noSubject(let shift, let lesson):
            String(localized: "\(shift.title): lesson \(lesson) has no subject on any day. Type one or remove the lesson.", bundle: .app, locale: .app)
        case .endsTooEarly(let shift, let lesson):
            String(localized: "\(shift.title): lesson \(lesson) must end after it starts.", bundle: .app, locale: .app)
        case .startsTooEarly(let shift, let lesson):
            String(localized: "\(shift.title): lesson \(lesson) can't start before lesson \(lesson - 1) ends.", bundle: .app, locale: .app)
        case .damaged:
            String(localized: "This timetable has a time or a date that doesn't exist.", bundle: .app, locale: .app)
        }
    }
}
