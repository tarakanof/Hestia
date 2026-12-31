import Foundation
import HestiaKit

/// A Gregorian calendar in `zone`, so tests don't depend on the machine's.
func zoned(_ zone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

let utc = zoned()

/// A moment on 2026-12-08 (UTC); `day` 1 is the next day.
func at(_ hour: Int, _ minute: Int = 0, _ second: Int = 0, day: Int = 0) -> Date {
    utc.date(from: DateComponents(
        year: 2026, month: 12, day: 8 + day, hour: hour, minute: minute, second: second
    ))!
}

func machine(at start: Date, _ settings: DisplaySettings = .init()) -> DisplayStateMachine {
    DisplayStateMachine(settings: settings, calendar: utc, now: start)
}
