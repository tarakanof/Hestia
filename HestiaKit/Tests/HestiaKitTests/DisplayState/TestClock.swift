import Foundation

/// A fixed UTC calendar, so tests don't depend on the machine's time zone.
let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// A moment on 2026-12-08 (UTC); `day` 1 is the next day.
func at(_ hour: Int, _ minute: Int = 0, _ second: Int = 0, day: Int = 0) -> Date {
    utc.date(from: DateComponents(
        year: 2026, month: 12, day: 8 + day, hour: hour, minute: minute, second: second
    ))!
}
