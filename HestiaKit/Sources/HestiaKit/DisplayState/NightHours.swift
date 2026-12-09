import Foundation

/// A wall-clock time with minute precision.
public struct TimeOfDay: Equatable, Sendable, Codable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int = 0) {
        self.hour = hour
        self.minute = minute
    }

    var minutesSinceMidnight: Int { hour * 60 + minute }

    /// Hour within 0...23 and minute within 0...59.
    func validated() -> TimeOfDay {
        TimeOfDay(hour: min(max(hour, 0), 23), minute: min(max(minute, 0), 59))
    }
}

/// The daily time range for Night. `start` is inside the range, `end` is not.
/// A range whose end is before its start spans midnight; equal times mean no night.
public struct NightHours: Equatable, Sendable, Codable {
    public var start: TimeOfDay
    public var end: TimeOfDay

    public static let `default` = NightHours(start: .init(hour: 23), end: .init(hour: 7))

    public init(start: TimeOfDay, end: TimeOfDay) {
        self.start = start
        self.end = end
    }

    /// The first `end` after `date` (strictly after).
    public func nextEnd(after date: Date, calendar: Calendar) -> Date? {
        calendar.nextDate(
            after: date,
            matching: DateComponents(hour: end.hour, minute: end.minute, second: 0),
            matchingPolicy: .nextTime
        )
    }

    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let now = TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0).minutesSinceMidnight
        let first = start.minutesSinceMidnight
        let last = end.minutesSinceMidnight
        if first <= last {
            return now >= first && now < last
        }
        return now >= first || now < last
    }
}
