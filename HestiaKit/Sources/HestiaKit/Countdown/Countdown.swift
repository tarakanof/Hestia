import Foundation

/// A day on the Gregorian calendar, with no time of day and no time zone:
/// "25 December 2026" is the same day wherever the panel is. The iPad's own
/// calendar (Hebrew, Buddhist…) only supplies the time zone, so a saved day
/// means the same thing whichever calendar the iPad is set to.
public struct CountdownDay: Equatable, Hashable, Sendable, Codable, Comparable {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar`'s time zone.
    public init(_ date: Date, calendar: Calendar) {
        let parts = Self.gregorian(like: calendar).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public static func < (a: CountdownDay, b: CountdownDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    static func gregorian(like calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }

    /// Noon of the day in `calendar`'s time zone (nil for a day that doesn't exist, like
    /// 31 February). Noon keeps clear of daylight-saving jumps at midnight.
    public func date(in calendar: Calendar) -> Date? {
        let calendar = Self.gregorian(like: calendar)
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              CountdownDay(date, calendar: calendar) == self
        else { return nil }
        return date
    }

    /// The day's first instant in `calendar`'s time zone (nil for a day that doesn't exist).
    func start(in calendar: Calendar) -> Date? {
        date(in: calendar).map(Self.gregorian(like: calendar).startOfDay)
    }
}

/// One thing the household counts down to (Settings › Calendar): a title,
/// a day and an optional emoji. Shown on Home until the day is past.
public struct Countdown: Equatable, Identifiable, Sendable, Codable {
    public static let maxTitleLength = 40
    public static let maxCount = 20

    public var id: UUID
    public var title: String
    public var day: CountdownDay
    /// One emoji, or nil for none.
    public var emoji: String?

    public init(id: UUID = UUID(), title: String, day: CountdownDay, emoji: String? = nil) {
        self.id = id
        self.title = title
        self.day = day
        self.emoji = emoji
    }

    /// Whole days from `now`'s day to this one: 0 on the day itself, negative
    /// once it is past. Nil for a day that doesn't exist.
    public func daysLeft(now: Date, calendar: Calendar) -> Int? {
        guard let target = day.date(in: calendar),
              let today = CountdownDay(now, calendar: calendar).date(in: calendar)
        else { return nil }
        return CountdownDay.gregorian(like: calendar).dateComponents([.day], from: today, to: target).day
    }
}

/// What the Countdown card shows.
public enum Countdowns {
    /// A countdown still to come, with its days left.
    public struct Upcoming: Equatable, Identifiable, Sendable {
        public var countdown: Countdown
        public var daysLeft: Int
        public var id: UUID { countdown.id }
    }

    /// The countdowns that are today or later, nearest first (ties keep their
    /// order in Settings). Past ones hide by themselves.
    public static func upcoming(_ countdowns: [Countdown], now: Date, calendar: Calendar) -> [Upcoming] {
        countdowns
            .enumerated()
            .compactMap { offset, countdown -> (Int, Upcoming)? in
                guard let left = countdown.daysLeft(now: now, calendar: calendar), left >= 0 else { return nil }
                return (offset, Upcoming(countdown: countdown, daysLeft: left))
            }
            .sorted { ($0.1.daysLeft, $0.0) < ($1.1.daysLeft, $1.0) }
            .map(\.1)
    }

    /// All of them by date, as Settings lists them (ties keep their order).
    public static func byDate(_ countdowns: [Countdown]) -> [Countdown] {
        countdowns.enumerated()
            .sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }
            .map(\.element)
    }

    /// Titles trimmed and cut, an emoji cut to one character, untitled and
    /// repeated entries dropped, at most `Countdown.maxCount`. A day that
    /// doesn't exist is dropped too.
    public static func validated(_ countdowns: [Countdown]) -> [Countdown] {
        var seen = Set<UUID>()
        var valid: [Countdown] = []
        for var countdown in countdowns where seen.insert(countdown.id).inserted {
            countdown.title = String(
                countdown.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Countdown.maxTitleLength)
            )
            guard !countdown.title.isEmpty, countdown.day.date(in: Self.checking) != nil else { continue }
            countdown.emoji = countdown.emoji
                .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).first }
                .map(String.init)
            valid.append(countdown)
            if valid.count == Countdown.maxCount { break }
        }
        return valid
    }

    private static let checking = Calendar(identifier: .gregorian)
}
